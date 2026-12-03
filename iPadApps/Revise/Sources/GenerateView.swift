import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

enum SourceKind: String, CaseIterable, Identifiable {
    case pdf, photos, scan, text

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pdf: return "PDF"
        case .photos: return "Photos"
        case .scan: return "Scanner"
        case .text: return "Texte"
        }
    }

    var symbol: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .photos: return "photo.on.rectangle"
        case .scan: return "doc.viewfinder"
        case .text: return "text.alignleft"
        }
    }
}

struct GenerateView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Deck.createdAt) private var decks: [Deck]

    let preselectedDeck: Deck?
    var onSaved: (Deck) -> Void

    @State private var source: SourceKind = .pdf
    @State private var text = ""
    @State private var sourceNote = ""
    @State private var suggestedName = ""

    @State private var pdfURL: URL?
    @State private var pdfName = ""
    @State private var pdfPageCount = 0
    @State private var pageFrom = 1
    @State private var pageTo = 1
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var extracting = false
    @State private var extractDone = 0
    @State private var extractTotal = 0

    @State private var style: CardStyle = .questions
    @State private var density: Density = .normal
    @State private var job = GenerationJob()
    @State private var aiStatus = AIStatus.current

    @State private var targetDeckID: PersistentIdentifier?
    @State private var newDeckName = ""

    var body: some View {
        NavigationStack {
            Form {
                AIBanner(status: aiStatus)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                sourceSection
                if !text.isEmpty || source == .text {
                    textSection
                }
                optionsSection
                generationSection
                if !job.drafts.isEmpty {
                    draftsSection
                    saveSection
                }
            }
            .navigationTitle("Créer des cartes avec l'IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") {
                        job.stop()
                        dismiss()
                    }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf]) { result in
                if case let .success(url) = result { loadPDF(url) }
            }
            .fullScreenCover(isPresented: $showScanner) {
                DocumentScanner { images in
                    showScanner = false
                    Task { await recognize(images, note: "Scan de \(images.count) page(s)") }
                } onCancel: {
                    showScanner = false
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItems) { _, items in
                Task { await loadPhotos(items) }
            }
            .onAppear {
                aiStatus = AIStatus.current
                targetDeckID = preselectedDeck?.persistentModelID
            }
        }
        .interactiveDismissDisabled(job.isRunning)
    }

    // MARK: Sections

    private var sourceSection: some View {
        Section {
            Picker("Source", selection: $source) {
                ForEach(SourceKind.allCases) { kind in
                    Label(kind.label, systemImage: kind.symbol).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch source {
            case .pdf:
                Button {
                    showImporter = true
                } label: {
                    Label(pdfURL == nil ? "Choisir un PDF…" : "Choisir un autre PDF…", systemImage: "folder")
                }
                if pdfURL != nil {
                    LabeledContent("Fichier", value: pdfName)
                    LabeledContent("Pages", value: "\(pdfPageCount)")
                    Stepper("De la page \(pageFrom)", value: $pageFrom, in: 1...max(1, pageTo))
                    Stepper("À la page \(pageTo)", value: $pageTo, in: pageFrom...max(pageFrom, pdfPageCount))
                    Button {
                        Task { await extractPDF() }
                    } label: {
                        Label("Lire les pages \(pageFrom) à \(pageTo)", systemImage: "text.viewfinder")
                    }
                    .disabled(extracting)
                }
            case .photos:
                PhotosPicker(selection: $photoItems, maxSelectionCount: 30, matching: .images) {
                    Label("Choisir des photos de notes ou de pages…", systemImage: "photo.on.rectangle.angled")
                }
            case .scan:
                Button {
                    showScanner = true
                } label: {
                    Label("Scanner des pages avec l'appareil photo", systemImage: "doc.viewfinder")
                }
                .disabled(!VNDocumentCameraViewController.isSupported)
            case .text:
                EmptyView()
            }

            if extracting {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(extractTotal > 0 ? "Lecture… \(extractDone)/\(extractTotal)" : "Lecture…")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("1. Source")
        } footer: {
            Text("Les PDF scannés et les photos sont lus par reconnaissance de texte, directement sur l'iPad.")
        }
    }

    private var textSection: some View {
        Section {
            TextEditor(text: $text)
                .frame(minHeight: source == .text ? 220 : 140)
                .font(.callout)
        } header: {
            Text(source == .text ? "Collez ou tapez votre texte" : "Texte lu (modifiable)")
        } footer: {
            Text("\(text.count) caractères")
        }
    }

    private var optionsSection: some View {
        Section("2. Réglages") {
            Picker("Type de cartes", selection: $style) {
                ForEach(CardStyle.allCases) { Text($0.label).tag($0) }
            }
            Picker("Quantité", selection: $density) {
                ForEach(Density.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if !text.isEmpty {
                let estimate = GenerationJob.estimate(for: text, density: density)
                LabeledContent("Estimation", value: "\(estimate.chunks) passage(s) · environ \(estimate.cards) cartes")
            }
        }
    }

    private var generationSection: some View {
        Section("3. Générer") {
            switch job.phase {
            case .running:
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: job.progress) {
                        Text("Passage \(min(job.currentChunk + 1, job.totalChunks)) sur \(job.totalChunks)")
                    } currentValueLabel: {
                        Text("\(job.drafts.count) cartes créées")
                    }
                    Button("Arrêter", role: .destructive) { job.stop() }
                }
            default:
                Button {
                    job.start(text: text, density: density, style: style)
                    if newDeckName.isEmpty { newDeckName = suggestedName }
                } label: {
                    Label(job.drafts.isEmpty ? "Générer les cartes" : "Recommencer la génération", systemImage: "sparkles")
                        .font(.headline)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 40 || !aiStatus.isAvailable || extracting)

                if case let .failed(message) = job.phase {
                    Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                if job.failedChunks > 0, job.phase != .running {
                    Text("\(job.failedChunks) passage(s) ignoré(s) : \(job.lastError ?? "erreur inconnue")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var draftsSection: some View {
        Section {
            ForEach($job.drafts) { $draft in
                HStack(alignment: .top, spacing: 12) {
                    Toggle("", isOn: $draft.keep)
                        .labelsHidden()
                        .toggleStyle(CheckToggleStyle())
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Question", text: $draft.question, axis: .vertical)
                            .font(.body.weight(.medium))
                        TextField("Réponse", text: $draft.answer, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .opacity(draft.keep ? 1 : 0.4)
                }
                .padding(.vertical, 4)
            }
        } header: {
            HStack {
                Text("Cartes proposées (\(job.keptCount)/\(job.drafts.count))")
                Spacer()
                Button("Tout cocher") { setAll(true) }.font(.caption)
                Button("Tout décocher") { setAll(false) }.font(.caption)
            }
        } footer: {
            Text("Touchez une carte pour la corriger. Décochez celles que vous ne voulez pas garder.")
        }
    }

    private var saveSection: some View {
        Section("4. Enregistrer") {
            Picker("Paquet", selection: $targetDeckID) {
                Text("Nouveau paquet").tag(PersistentIdentifier?.none)
                ForEach(decks) { deck in
                    Text(deck.name).tag(Optional(deck.persistentModelID))
                }
            }
            if targetDeckID == nil {
                TextField("Nom du nouveau paquet", text: $newDeckName)
            }
            Button {
                save()
            } label: {
                Label("Ajouter \(job.keptCount) cartes", systemImage: "tray.and.arrow.down.fill")
                    .font(.headline)
            }
            .disabled(job.keptCount == 0 || job.isRunning)
        }
    }

    // MARK: Actions

    private func setAll(_ keep: Bool) {
        for index in job.drafts.indices { job.drafts[index].keep = keep }
    }

    private func loadPDF(_ picked: URL) {
        guard let copy = PDFTextExtractor.importCopy(of: picked) else { return }
        pdfURL = copy
        pdfName = picked.lastPathComponent
        pdfPageCount = PDFTextExtractor.pageCount(of: copy)
        pageFrom = 1
        pageTo = max(1, min(pdfPageCount, 30))
        suggestedName = picked.deletingPathExtension().lastPathComponent
        text = ""
        Task { await extractPDF() }
    }

    private func extractPDF() async {
        guard let url = pdfURL, pdfPageCount > 0 else { return }
        extracting = true
        extractDone = 0
        extractTotal = pageTo - pageFrom + 1
        let result = await PDFTextExtractor.text(of: url, pages: pageFrom...pageTo) { done in
            Task { @MainActor in extractDone = done }
        }
        text = TextChunker.clean(result)
        sourceNote = "PDF : \(pdfName), pages \(pageFrom)–\(pageTo)"
        extracting = false
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        extracting = true
        extractDone = 0
        extractTotal = items.count
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                images.append(image)
            }
        }
        extracting = false
        if suggestedName.isEmpty { suggestedName = "Notes du \(Date.now.formatted(date: .abbreviated, time: .omitted))" }
        await recognize(images, note: "\(images.count) photo(s)")
    }

    private func recognize(_ images: [UIImage], note: String) async {
        guard !images.isEmpty else { return }
        extracting = true
        extractDone = 0
        extractTotal = images.count
        let result = await TextRecognizer.recognize(images) { done in
            Task { @MainActor in extractDone = done }
        }
        text = TextChunker.clean(result)
        sourceNote = note
        if suggestedName.isEmpty { suggestedName = "Scan du \(Date.now.formatted(date: .abbreviated, time: .omitted))" }
        extracting = false
    }

    private func save() {
        let deck: Deck
        if let id = targetDeckID, let existing = decks.first(where: { $0.persistentModelID == id }) {
            deck = existing
        } else {
            let name = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
            deck = Deck(name: name.isEmpty ? (suggestedName.isEmpty ? "Nouveau paquet" : suggestedName) : name,
                        colorIndex: decks.count,
                        sourceNote: sourceNote)
            context.insert(deck)
        }
        for draft in job.drafts where draft.keep {
            let card = Card(question: draft.question, answer: draft.answer)
            context.insert(card)
            card.deck = deck
        }
        try? context.save()
        onSaved(deck)
        dismiss()
    }
}

struct CheckToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
    }
}

/// VisionKit's document camera (edge detection, perspective correction).
struct DocumentScanner: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner

        init(parent: DocumentScanner) {
            self.parent = parent
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let images = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            parent.onFinish(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onCancel()
        }
    }
}
