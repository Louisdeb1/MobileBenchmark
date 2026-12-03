import LocalAuthentication
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currency") private var currency = "EUR"
    @AppStorage("faceIDLock") private var lockEnabled = false
    @AppStorage("onboarded") private var onboarded = true

    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @Query private var transactions: [MoneyTransaction]
    @Query private var categories: [BudgetCategory]
    @Query private var rules: [RecurringRule]
    @Query private var goals: [Goal]
    @Query private var journal: [JournalEntry]
    @Query private var reviews: [WeeklyReview]

    @State private var shared: SharedFile?
    @State private var message: String?
    @State private var importing = false
    @State private var pendingBackup: CapBackup?
    @State private var confirmRestore = false
    @State private var confirmErase = false
    @State private var confirmDemo = false

    private var archivedHabits: [Habit] { habits.filter(\.isArchived) }

    var body: some View {
        Form {
            Section("Général") {
                Picker("Devise", selection: $currency) {
                    Text("Euro (€)").tag("EUR")
                    Text("Franc suisse (CHF)").tag("CHF")
                    Text("Dollar canadien ($)").tag("CAD")
                    Text("Dollar US ($)").tag("USD")
                    Text("Livre (£)").tag("GBP")
                }
                LabeledContent("Exemple", value: Money.format(1234.5))
            }

            Section {
                Toggle(isOn: Binding(get: { lockEnabled }, set: setLock)) {
                    Label("Verrouiller avec \(biometryName)", systemImage: biometrySymbol)
                }
            } header: {
                Text("Confidentialité")
            } footer: {
                Text("Toutes vos données restent sur cet iPad. Les bilans sont calculés par Apple Intelligence directement sur l'appareil, sans serveur.")
            }

            if !archivedHabits.isEmpty {
                Section("Habitudes archivées") {
                    ForEach(archivedHabits) { habit in
                        HStack {
                            IconBadge(symbol: habit.icon, color: habit.color, size: 28)
                            Text(habit.name)
                            Spacer()
                            Button("Restaurer") {
                                habit.isArchived = false
                                try? context.save()
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    exportJSON()
                } label: {
                    Label("Sauvegarde complète (JSON)", systemImage: "externaldrive.fill")
                }
                Button {
                    exportCSV(name: "Cap transactions", text: BackupService.transactionsCSV(context: context))
                } label: {
                    Label("Transactions (CSV)", systemImage: "tablecells")
                }
                Button {
                    exportCSV(name: "Cap journal", text: BackupService.journalCSV(context: context))
                } label: {
                    Label("Journal d'humeur (CSV)", systemImage: "tablecells")
                }
                Button {
                    exportCSV(name: "Cap habitudes", text: BackupService.habitsCSV(context: context))
                } label: {
                    Label("Historique des habitudes (CSV)", systemImage: "tablecells")
                }
                Button {
                    importing = true
                } label: {
                    Label("Restaurer une sauvegarde…", systemImage: "arrow.down.doc.fill")
                }
            } header: {
                Text("Sauvegarde et export")
            } footer: {
                Text("Les fichiers CSV s'ouvrent dans Numbers ou Excel. La sauvegarde JSON permet de tout restaurer, par exemple sur un autre iPad.")
            }

            Section("Vos données") {
                LabeledContent("Transactions", value: "\(transactions.count)")
                LabeledContent("Catégories", value: "\(categories.count)")
                LabeledContent("Opérations récurrentes", value: "\(rules.count)")
                LabeledContent("Habitudes", value: "\(habits.count)")
                LabeledContent("Objectifs", value: "\(goals.count)")
                LabeledContent("Entrées de journal", value: "\(journal.count)")
                LabeledContent("Bilans IA", value: "\(reviews.count)")
            }

            Section {
                Button("Ajouter les données de démonstration") { confirmDemo = true }
                Button("Tout effacer et recommencer", role: .destructive) { confirmErase = true }
            } footer: {
                Text("Les données de démonstration s'ajoutent aux vôtres : pratique pour explorer, mais effacez-les avant de commencer pour de vrai.")
            }

            Section("À propos") {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Apple Intelligence") {
                    Text(AIStatus.current == .available ? "Disponible" : "Indisponible")
                        .foregroundStyle(AIStatus.current == .available ? Color.green : Color.orange)
                }
                if AIStatus.current != .available {
                    Text(AIStatus.current.message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Réglages")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shared) { file in
            ShareSheet(items: [file.url])
                .ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                loadBackup(from: url)
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .confirmationDialog("Remplacer toutes vos données ?", isPresented: $confirmRestore, titleVisibility: .visible, presenting: pendingBackup) { backup in
            Button("Restaurer", role: .destructive) {
                BackupService.restore(backup, into: context)
                currency = backup.currency
                pendingBackup = nil
                message = "Sauvegarde restaurée."
            }
            Button("Annuler", role: .cancel) { pendingBackup = nil }
        } message: { backup in
            Text("Sauvegarde du \(backup.exportedAt.formatted(date: .long, time: .shortened)) : \(backup.transactions.count) transactions, \(backup.habits.count) habitudes, \(backup.goals.count) objectifs, \(backup.journal.count) entrées de journal. Les données actuelles seront effacées.")
        }
        .confirmationDialog("Ajouter les données de démonstration ?", isPresented: $confirmDemo, titleVisibility: .visible) {
            Button("Ajouter") {
                DemoData.load(into: context)
                message = "Données de démonstration ajoutées."
            }
        }
        .confirmationDialog("Tout effacer ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Effacer toutes les données", role: .destructive) {
                DemoData.eraseAll(in: context)
                onboarded = false // RootView then shows the onboarding again.
            }
        } message: {
            Text("Transactions, habitudes, objectifs, journal et bilans seront supprimés définitivement. Pensez à faire une sauvegarde avant.")
        }
        .alert("Cap", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: Lock

    private var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    private var biometryName: String {
        switch biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "le code"
        }
    }

    private var biometrySymbol: String {
        switch biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.fill"
        }
    }

    private func setLock(_ enabled: Bool) {
        guard enabled else {
            lockEnabled = false
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            message = "Configurez d'abord un code ou \(biometryName) dans les Réglages de l'iPad."
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Activer le verrouillage de Cap") { success, _ in
            DispatchQueue.main.async {
                if success { lockEnabled = true }
            }
        }
    }

    // MARK: Export / import

    private func exportJSON() {
        do {
            let data = try BackupService.jsonData(context: context)
            shared = SharedFile(url: try BackupService.temporaryFile(named: "Cap sauvegarde", ext: "json", data: data))
        } catch {
            message = "Export impossible : \(error.localizedDescription)"
        }
    }

    private func exportCSV(name: String, text: String) {
        do {
            shared = SharedFile(url: try BackupService.temporaryFile(named: name, ext: "csv", data: BackupService.csvData(text)))
        } catch {
            message = "Export impossible : \(error.localizedDescription)"
        }
    }

    private func loadBackup(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            pendingBackup = try BackupService.decode(data)
            confirmRestore = true
        } catch let error as BackupError {
            message = error.localizedDescription
        } catch {
            message = "Ce fichier ne peut pas être lu comme une sauvegarde Cap."
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}
