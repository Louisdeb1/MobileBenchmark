import SwiftUI
import UIKit

struct GameDetailView: View {
    let game: Game

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var local: LocalStore
    @EnvironmentObject private var transfers: TransferManager
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var confirmDelete = false
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""

    /// Marge gardée libre sur l'iPad pour ne pas le remplir complètement.
    private let safetyMargin: Int64 = 500_000_000

    private var isOnDevice: Bool { local.contains(game) }
    private var transfer: Transfer? { transfers.download(forPath: game.path) }
    private var localURL: URL { local.localURL(for: game) }
    private var hasEnoughSpace: Bool { local.deviceFree == 0 || local.deviceFree > game.size + safetyMargin }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                actionsCard
                if game.isIPA {
                    installersCard
                }
                tipsCard
            }
            .padding()
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(game.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { local.refreshDeviceSpace() }
        .confirmationDialog(
            "Supprimer « \(game.name) » de l'iPad ?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Supprimer la copie (\(Format.bytes(game.size)))", role: .destructive) {
                deleteLocalCopy()
            }
        } message: {
            Text("Le jeu reste sur le serveur. Les sauvegardes faites dans l'émulateur ou dans le jeu installé ne sont pas touchées.")
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    // MARK: - En-tête

    @ViewBuilder
    private var header: some View {
        if sizeClass == .compact {
            VStack(spacing: 16) {
                cover(width: 170)
                info
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .top, spacing: 28) {
                cover(width: 240)
                info
            }
        }
    }

    private func cover(width: CGFloat) -> some View {
        CoverView(game: game, client: settings.client, cornerRadius: 18)
            .frame(width: width)
            .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(game.name)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                PlatformBadge(platform: game.platform)
                Text(game.platformName)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                InfoRow(label: "Taille", value: Format.bytes(game.size))
                InfoRow(label: "Fichier", value: game.file)
                if let folder = game.folder, !folder.isEmpty {
                    InfoRow(label: "Dossier", value: folder)
                }
                if let date = game.modifiedDate {
                    InfoRow(label: "Ajouté le", value: Format.date(date))
                }
                if let ipa = game.ipa {
                    if let version = ipa.version {
                        InfoRow(label: "Version", value: ipa.build.map { "\(version) (\($0))" } ?? version)
                    }
                    if let bundleId = ipa.bundleId {
                        InfoRow(label: "Identifiant", value: bundleId)
                    }
                    if let minOS = ipa.minOS {
                        InfoRow(label: "iPadOS minimum", value: minOS)
                    }
                }
            }
            .font(.callout)
        }
    }

    // MARK: - Actions

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let transfer, transfer.isActive {
                downloadingSection(transfer)
            } else if isOnDevice {
                onDeviceSection
            } else {
                notOnDeviceSection
            }
        }
        .cardStyle()
    }

    @ViewBuilder
    private func downloadingSection(_ transfer: Transfer) -> some View {
        Label(transfer.status == .waiting ? "En attente du serveur…" : "Copie vers l'iPad en cours",
              systemImage: "arrow.down.circle")
            .font(.headline)
        ProgressView(value: transfer.fraction)
        HStack {
            Text("\(Format.bytes(transfer.bytesDone)) sur \(Format.bytes(transfer.bytesTotal))")
            Spacer()
            if transfer.bytesPerSecond > 0 {
                Text(Format.speed(transfer.bytesPerSecond))
            }
            if let remaining = transfer.remainingSeconds {
                Text("· reste \(Format.duration(remaining))")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        Button(role: .destructive) {
            transfers.cancel(transfer.id)
        } label: {
            Label("Annuler", systemImage: "xmark")
        }
        .buttonStyle(.bordered)
        Text("Tu peux changer d'app : la copie continue en arrière-plan.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var onDeviceSection: some View {
        Label("Copié sur l'iPad", systemImage: "checkmark.circle.fill")
            .font(.headline)
            .foregroundStyle(.green)
        ShareLink(item: localURL, preview: SharePreview(game.name)) {
            Label(
                game.isIPA ? "Installer avec…" : "Ouvrir dans un émulateur…",
                systemImage: game.isIPA ? "square.and.arrow.down.on.square" : "play.fill"
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        Text(game.isIPA
             ? "FlareStore : dans l'app FlareStore, touche « + Import », choisis Sur mon iPad › Ludothèque › Jeux › \(game.file), puis Library › Sign › Install. SideStore, AltStore, LiveContainer, TrollStore : choisis-les dans la feuille de partage. Une fois le jeu installé, tu peux supprimer cette copie."
             : "Choisis ton émulateur dans la feuille de partage. Le fichier est aussi visible dans l'app Fichiers › Sur mon iPad › Ludothèque › Jeux.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button(role: .destructive) {
            confirmDelete = true
        } label: {
            Label("Supprimer de l'iPad (\(Format.bytes(game.size)))", systemImage: "trash")
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private var notOnDeviceSection: some View {
        if let transfer, case .failed(let message) = transfer.status {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Button {
                transfers.retry(transfer.id, using: settings.client)
            } label: {
                Label(transfer.canResume ? "Reprendre la copie" : "Réessayer", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
        }
        Button {
            startDownload()
        } label: {
            Label("Copier sur l'iPad (\(Format.bytes(game.size)))", systemImage: "arrow.down.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!hasEnoughSpace || settings.client == nil)
        if !hasEnoughSpace {
            Label(
                "Pas assez de place : \(Format.bytes(local.deviceFree)) libres sur l'iPad. Supprime d'autres jeux dans l'onglet « Sur l'iPad ».",
                systemImage: "externaldrive.badge.exclamationmark"
            )
            .font(.callout)
            .foregroundStyle(.orange)
        } else {
            Text("Le jeu reste sur le serveur : supprime la copie quand tu as fini pour récupérer la place.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var installersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Installer avec FlareStore", systemImage: "flame")
                .font(.headline)
            Text("Ajoute une seule fois la source Ludothèque dans FlareStore : tous les IPA de ton serveur y apparaissent et s'installent depuis FlareStore, sans copie dans Ludothèque.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button {
                    copySourceLink()
                } label: {
                    Label("Copier le lien de la source", systemImage: "link")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    copyIPALink()
                } label: {
                    Label("Copier le lien de l'IPA", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
            }
            Divider()
                .padding(.vertical, 4)
            Label("Autres installateurs", systemImage: "bolt.horizontal.circle")
                .font(.headline)
            Text("L'installateur télécharge l'IPA lui-même depuis le serveur, sans copie dans Ludothèque.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(IPAInstaller.allCases) { installer in
                    Button(installer.name) {
                        open(installer)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Text("Si un installateur refuse le lien (http, réseau local), utilise « Copier sur l'iPad » puis importe le fichier. Pour TrollStore, active d'abord le schéma d'URL dans ses réglages.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Astuce pour garder de la place", systemImage: "lightbulb")
                .font(.headline)
            if game.isIPA {
                Text("Quand tu ne joues plus à ce jeu : Réglages › Général › Stockage iPad › le jeu › « Décharger l'app ». L'app est retirée mais ses données restent. Pour rejouer, réinstalle l'IPA depuis Ludothèque avec le même installateur : tu retrouves en général ta progression.")
            } else {
                Text("Beaucoup d'émulateurs copient le jeu dans leur propre stockage. Une fois le jeu importé, supprime la copie de Ludothèque pour ne pas occuper la place deux fois. Tes sauvegardes restent dans l'émulateur.")
            }
        }
        .font(.callout)
        .cardStyle()
    }

    // MARK: - Logique

    private func startDownload() {
        guard let client = settings.client else { return }
        local.refreshDeviceSpace()
        guard hasEnoughSpace else { return }
        transfers.download(game, using: client)
    }

    private func deleteLocalCopy() {
        do {
            try local.delete(path: game.path)
        } catch {
            present("Suppression impossible", error.localizedDescription)
        }
    }

    private func open(_ installer: IPAInstaller) {
        guard let client = settings.client,
              let url = installer.installURL(for: client.fileURL(for: game.path, tokenInQuery: true)) else { return }
        openURL(url) { accepted in
            if !accepted {
                present(
                    "\(installer.name) introuvable",
                    "\(installer.name) ne semble pas installé sur cet iPad. Utilise « Copier sur l'iPad » puis « Installer avec… »."
                )
            }
        }
    }

    private func copySourceLink() {
        guard let client = settings.client else { return }
        UIPasteboard.general.string = client.sourceURL.absoluteString
        present(
            "Lien de la source copié",
            "Dans FlareStore, ajoute une source (Repository) et colle ce lien. Les IPA de ton serveur apparaissent alors dans FlareStore. L'iPad doit être sur le même réseau que le serveur pour les télécharger."
        )
    }

    private func copyIPALink() {
        guard let client = settings.client else { return }
        UIPasteboard.general.string = client.fileURL(for: game.path, tokenInQuery: true).absoluteString
        present(
            "Lien de l'IPA copié",
            "Colle-le dans l'installateur de ton choix. S'il ne parvient pas à le télécharger, utilise « Copier sur l'iPad » puis « + Import » dans FlareStore."
        )
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
