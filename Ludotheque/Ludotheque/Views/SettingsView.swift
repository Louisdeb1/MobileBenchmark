import SwiftUI

struct SettingsView: View {
    private enum TestResult {
        case success(ServerInfo)
        case failure(String)
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore

    @State private var address = ""
    @State private var token = ""
    @State private var testing = false
    @State private var result: TestResult?

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.20:8765", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe du serveur", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Adresse du serveur")
                } footer: {
                    Text("Le serveur Ludothèque affiche l'adresse à saisir quand il démarre. Sans « http:// », le port 8765 est ajouté automatiquement. Le mot de passe est celui passé avec --token (laisse vide s'il n'y en a pas).")
                }

                Section {
                    Button {
                        Task { await saveAndTest() }
                    } label: {
                        HStack {
                            Text("Enregistrer et tester la connexion")
                            Spacer()
                            if testing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(testing || AppSettings.normalizedURL(from: address) == nil)

                    if let result {
                        switch result {
                        case .success(let info):
                            Label("Connecté à « \(info.name) » : \(info.gameCount) jeux", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        case .failure(let message):
                            Label(message, systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                        }
                    }
                }

                if let info = library.serverInfo {
                    Section("Serveur connecté") {
                        LabeledContent("Nom", value: info.name)
                        LabeledContent("Jeux", value: "\(info.gameCount)")
                        LabeledContent("Espace libre", value: "\(Format.bytes(info.storage.free)) sur \(Format.bytes(info.storage.total))")
                        LabeledContent("Envoi depuis l'iPad", value: info.uploadsEnabled ? "Autorisé" : "Désactivé")
                        LabeledContent("Version du serveur", value: info.version)
                    }
                }

                Section("Comment ça marche") {
                    Text("iPadOS n'autorise aucune app à se lancer directement depuis un disque réseau : un jeu doit être sur l'iPad pour tourner. Ludothèque garde donc toute ta collection sur le serveur et ne copie sur l'iPad que le jeu auquel tu veux jouer, puis le supprime quand tu as fini.")
                    Text("Jeux iOS (IPA) : copie-les puis installe-les avec SideStore, AltStore, LiveContainer ou TrollStore.")
                    Text("Jeux d'émulateur (ISO, ROM…) : copie-les puis ouvre-les dans ton émulateur (PPSSPP, RetroArch, Delta…).")
                    Text("Jeux PC : si ton serveur a une carte graphique, joue en streaming avec Sunshine (sur le serveur) et Moonlight (sur l'iPad). Aucune place n'est utilisée sur l'iPad.")
                }
                .font(.callout)

                Section {
                    LabeledContent("Version de l'app", value: appVersion)
                }
            }
            .navigationTitle("Serveur")
            .onAppear {
                address = settings.serverAddress
                token = settings.token
            }
        }
    }

    @MainActor
    private func saveAndTest() async {
        testing = true
        defer { testing = false }
        settings.serverAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.token = token
        guard let client = settings.client else {
            result = .failure("Adresse invalide.")
            return
        }
        do {
            let info = try await client.info()
            result = .success(info)
            await library.refresh(using: client)
        } catch {
            result = .failure(ServerClient.describe(error))
        }
    }
}
