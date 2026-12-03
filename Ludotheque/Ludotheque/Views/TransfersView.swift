import SwiftUI
import UniformTypeIdentifiers

/// Copies en cours, et envoi de fichiers de l'iPad vers le serveur.
struct TransfersView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var transfers: TransferManager

    @State private var showImporter = false
    @State private var folders: [String] = []
    @State private var destination = ""
    @State private var overwrite = false
    @State private var errorMessage: String?

    private var uploadsAllowed: Bool {
        settings.client != nil && library.serverInfo?.uploadsEnabled != false
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Dossier sur le serveur", selection: $destination) {
                        Text("Racine").tag("")
                        ForEach(folders, id: \.self) { folder in
                            Text(folder).tag(folder)
                        }
                    }
                    Toggle("Remplacer un fichier du même nom", isOn: $overwrite)
                    Button {
                        showImporter = true
                    } label: {
                        Label("Choisir des fichiers à envoyer…", systemImage: "square.and.arrow.up.on.square")
                    }
                    .disabled(!uploadsAllowed)
                } header: {
                    Text("Envoyer vers le serveur")
                } footer: {
                    if library.serverInfo?.uploadsEnabled == false {
                        Text("L'envoi est désactivé sur ce serveur (option --read-only).")
                    } else {
                        Text("Pour ranger un IPA, une ROM ou une sauvegarde sur le serveur, puis libérer l'iPad.")
                    }
                }

                Section("Transferts") {
                    if transfers.transfers.isEmpty {
                        Text("Aucun transfert pour l'instant.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(transfers.transfers) { transfer in
                        TransferRow(transfer: transfer)
                    }
                }
            }
            .navigationTitle("Transferts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Effacer les terminés") {
                        transfers.clearFinished()
                    }
                    .disabled(!transfers.transfers.contains { !$0.isActive })
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    guard let client = settings.client else { return }
                    for url in urls {
                        transfers.upload(url, toFolder: destination, using: client, overwrite: overwrite)
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Envoi impossible", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .task { await loadFolders() }
            .refreshable { await loadFolders() }
        }
    }

    @MainActor
    private func loadFolders() async {
        guard let client = settings.client else { return }
        if let list = try? await client.folders() {
            folders = list
            if !destination.isEmpty && !list.contains(destination) {
                destination = ""
            }
        }
    }
}

struct TransferRow: View {
    let transfer: Transfer

    @EnvironmentObject private var transfers: TransferManager
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: transfer.direction == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .font(.title3)
                    .foregroundStyle(transfer.direction == .download ? Color.blue : Color.purple)
                VStack(alignment: .leading, spacing: 2) {
                    Text(transfer.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(transfer.direction == .download ? "Serveur → iPad" : "iPad → serveur : \(transfer.relativePath)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                status
            }
            if transfer.isActive {
                ProgressView(value: transfer.fraction)
                HStack {
                    Text("\(Format.bytes(transfer.bytesDone)) / \(Format.bytes(transfer.bytesTotal))")
                    Spacer()
                    if transfer.bytesPerSecond > 0 {
                        Text(Format.speed(transfer.bytesPerSecond))
                    }
                    if let remaining = transfer.remainingSeconds {
                        Text("· \(Format.duration(remaining))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            if case .failed(let message) = transfer.status {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
        .swipeActions {
            Button(role: .destructive) {
                transfers.cancel(transfer.id)
            } label: {
                Label(transfer.isActive ? "Annuler" : "Retirer", systemImage: "xmark")
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch transfer.status {
        case .waiting:
            Text("En attente")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .running:
            Button {
                transfers.cancel(transfer.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Annuler")
        case .finished:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)
        case .failed:
            if transfer.direction == .download {
                Button(transfer.canResume ? "Reprendre" : "Réessayer") {
                    transfers.retry(transfer.id, using: settings.client)
                }
                .buttonStyle(.bordered)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
            }
        }
    }
}
