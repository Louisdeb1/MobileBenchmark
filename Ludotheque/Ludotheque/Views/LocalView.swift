import SwiftUI

/// Les jeux copiés sur l'iPad, pour libérer la place en un geste.
struct LocalView: View {
    @EnvironmentObject private var local: LocalStore

    @State private var confirmDeleteAll = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if local.items.isEmpty {
                    ContentUnavailableView {
                        Label("Rien sur l'iPad", systemImage: "ipad")
                    } description: {
                        Text("Les jeux que tu copies depuis le serveur apparaissent ici. Supprime-les quand tu as fini pour récupérer la place : ils restent sur le serveur.")
                    }
                } else {
                    List {
                        Section {
                            StorageCard(
                                title: "iPad",
                                systemImage: "ipad",
                                free: local.deviceFree,
                                total: local.deviceTotal,
                                tint: .blue,
                                detail: "\(local.items.count) fichier(s) copiés · \(Format.bytes(local.usedByGames))"
                            )
                            .listRowInsets(EdgeInsets())
                        }
                        Section {
                            ForEach(local.items) { item in
                                LocalRow(item: item)
                            }
                            .onDelete(perform: delete)
                        } header: {
                            Text("Copiés depuis le serveur")
                        } footer: {
                            Text("Glisse vers la gauche pour supprimer. Ces fichiers sont aussi dans l'app Fichiers › Sur mon iPad › Ludothèque › Jeux.")
                        }
                    }
                }
            }
            .navigationTitle("Sur l'iPad")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tout supprimer", role: .destructive) {
                        confirmDeleteAll = true
                    }
                    .disabled(local.items.isEmpty)
                }
            }
            .confirmationDialog(
                "Supprimer tous les jeux copiés sur l'iPad ?",
                isPresented: $confirmDeleteAll,
                titleVisibility: .visible
            ) {
                Button("Tout supprimer (\(Format.bytes(local.usedByGames)))", role: .destructive) {
                    do {
                        try local.deleteAll()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            } message: {
                Text("Les jeux restent sur le serveur.")
            }
            .alert("Suppression impossible", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear { local.refresh() }
            .refreshable { local.refresh() }
        }
    }

    private func delete(at offsets: IndexSet) {
        let targets = offsets.map { local.items[$0] }
        for item in targets {
            do {
                try local.delete(item)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct LocalRow: View {
    let item: LocalItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.isIPA ? "apps.ipad" : "gamecontroller.fill")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(item.id)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(Format.bytes(item.size))
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            ShareLink(item: item.url, preview: SharePreview(item.name)) {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
        }
    }
}
