import MetalKit
import SwiftUI

enum EditorLayout: String, CaseIterable, Identifiable {
    case split, code, preview

    var id: String { rawValue }

    var label: String {
        switch self {
        case .split: return "Code et aperçu"
        case .code: return "Code seul"
        case .preview: return "Aperçu plein écran"
        }
    }

    var symbol: String {
        switch self {
        case .split: return "rectangle.split.2x1"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .preview: return "play.rectangle"
        }
    }
}

struct EditorScreen: View {
    let store: ShaderStore
    let session: ShaderSession
    let documentID: ShaderDocument.ID
    @Binding var layout: EditorLayout

    @AppStorage("editorFontSize") private var fontSize: Double = 16
    @State private var jumpToLine: Int?
    @State private var showHelp = false
    @State private var renaming = false
    @State private var newName = ""

    private var source: String {
        store.document(documentID)?.source ?? ""
    }

    private var sourceBinding: Binding<String> {
        Binding(
            get: { store.document(documentID)?.source ?? "" },
            set: { newValue in
                store.updateSource(documentID, newValue)
                session.sourceChanged(newValue)
            }
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            Group {
                switch layout {
                case .code:
                    editorColumn
                case .preview:
                    previewPane
                case .split:
                    if wide {
                        HStack(spacing: 0) {
                            editorColumn
                            Divider()
                            previewPane
                        }
                    } else {
                        VStack(spacing: 0) {
                            previewPane.frame(height: geometry.size.height * 0.42)
                            Divider()
                            editorColumn
                        }
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: layout == .preview ? .all : [])
        .navigationTitle(store.document(documentID)?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .sheet(isPresented: $showHelp) { HelpView() }
        .alert("Renommer le shader", isPresented: $renaming) {
            TextField("Nom", text: $newName)
            Button("Renommer") { store.rename(documentID, to: newName) }
            Button("Annuler", role: .cancel) {}
        }
    }

    // MARK: Panes

    private var editorColumn: some View {
        VStack(spacing: 0) {
            CodeEditor(text: sourceBinding,
                       errorLines: session.errorLines,
                       fontSize: CGFloat(fontSize),
                       jumpToLine: $jumpToLine)
            StatusBar(session: session) { line in jumpToLine = line }
        }
        .background(Color(EditorTheme.background))
    }

    private var previewPane: some View {
        ZStack(alignment: .topTrailing) {
            PreviewView(renderer: session.renderer)
            if !session.hasPipeline {
                VStack(spacing: 10) {
                    if session.status == .compiling || session.status == .idle {
                        ProgressView()
                        Text("Compilation…")
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle)
                        Text("Corrigez les erreurs pour voir le rendu")
                    }
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }
            HStack(spacing: 8) {
                Text("\(Int(session.fps.rounded())) fps")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                Button {
                    session.paused.toggle()
                } label: {
                    Image(systemName: session.paused ? "play.fill" : "pause.fill")
                        .frame(width: 32, height: 32)
                }
                .background(.ultraThinMaterial, in: Circle())
                Button {
                    session.restartClock()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .frame(width: 32, height: 32)
                }
                .background(.ultraThinMaterial, in: Circle())
                if layout == .preview {
                    Button {
                        withAnimation { layout = .split }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .frame(width: 32, height: 32)
                    }
                    .background(.ultraThinMaterial, in: Circle())
                }
            }
            .buttonStyle(.plain)
            .padding(12)
        }
        .background(Color.black)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Picker("Disposition", selection: $layout) {
                ForEach(EditorLayout.allCases) { item in
                    Image(systemName: item.symbol).tag(item)
                        .accessibilityLabel(item.label)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 170)

            Button {
                session.compile(source)
            } label: {
                Label("Compiler", systemImage: "hammer.fill")
            }
            .keyboardShortcut("r", modifiers: .command)

            Menu {
                Toggle(isOn: Binding(get: { session.autoCompile }, set: { session.autoCompile = $0 })) {
                    Label("Compiler en tapant", systemImage: "bolt.fill")
                }
                Section("Texte") {
                    Button {
                        fontSize = min(fontSize + 2, 30)
                    } label: {
                        Label("Agrandir", systemImage: "textformat.size.larger")
                    }
                    .keyboardShortcut("+", modifiers: .command)
                    Button {
                        fontSize = max(fontSize - 2, 10)
                    } label: {
                        Label("Réduire", systemImage: "textformat.size.smaller")
                    }
                    .keyboardShortcut("-", modifiers: .command)
                }
                Section {
                    Button {
                        newName = store.document(documentID)?.name ?? ""
                        renaming = true
                    } label: {
                        Label("Renommer", systemImage: "pencil")
                    }
                    Button {
                        UIPasteboard.general.string = source
                    } label: {
                        Label("Copier le code", systemImage: "doc.on.doc")
                    }
                    ShareLink(item: source) {
                        Label("Partager le code", systemImage: "square.and.arrow.up")
                    }
                }
                Button {
                    showHelp = true
                } label: {
                    Label("Aide-mémoire", systemImage: "questionmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}

struct StatusBar: View {
    let session: ShaderSession
    var onSelectLine: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                statusIcon
                Text(statusText)
                    .font(.footnote.weight(.medium))
                Spacer()
                if !session.autoCompile {
                    Text("⌘R pour compiler").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if !session.diagnostics.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(session.diagnostics) { diagnostic in
                            Button {
                                if let line = diagnostic.line { onSelectLine(line) }
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(diagnostic.line.map { "L\($0)" } ?? "—")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(.red)
                                        .frame(width: 38, alignment: .leading)
                                    Text(diagnostic.message)
                                        .font(.caption.monospaced())
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }
                .frame(maxHeight: 150)
            }
        }
        .background(.bar)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch session.status {
        case .idle:
            Image(systemName: "circle.dashed").foregroundStyle(.secondary)
        case .compiling:
            ProgressView().controlSize(.small)
        case .compiled:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    private var statusText: String {
        switch session.status {
        case .idle:
            return "Prêt"
        case .compiling:
            return "Compilation…"
        case let .compiled(milliseconds):
            return "Compilé en \(Int(milliseconds.rounded())) ms"
        case let .failed(count):
            return count > 1 ? "\(count) erreurs" : "1 erreur"
        }
    }
}

struct PreviewView: UIViewRepresentable {
    let renderer: PreviewRenderer

    func makeUIView(context: Context) -> PreviewMTKView {
        let view = PreviewMTKView(frame: .zero, device: renderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        view.framebufferOnly = true
        view.renderer = renderer
        view.delegate = renderer
        return view
    }

    func updateUIView(_ uiView: PreviewMTKView, context: Context) {
        uiView.renderer = renderer
        uiView.delegate = renderer
    }
}
