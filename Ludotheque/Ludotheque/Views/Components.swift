import SwiftUI
import UIKit

enum PlatformStyle {
    static func color(_ platform: String) -> Color {
        switch platform {
        case "ios": return .blue
        case "ps1", "ps2": return Color(red: 0.12, green: 0.30, blue: 0.75)
        case "psp": return .indigo
        case "gamecube": return .purple
        case "wii", "switch": return .red
        case "3ds", "nds": return .teal
        case "gba", "gb", "gbc": return .green
        case "nes", "snes", "n64": return .orange
        case "megadrive", "dreamcast", "saturn": return .cyan
        case "archive": return .brown
        default: return .gray
        }
    }

    static func symbol(_ platform: String) -> String {
        switch platform {
        case "ios": return "apps.ipad"
        case "archive": return "archivebox.fill"
        default: return "gamecontroller.fill"
        }
    }

    static func shortName(_ platform: String) -> String {
        switch platform {
        case "ios": return "IPA"
        case "gamecube": return "GC"
        case "megadrive": return "MD"
        case "dreamcast": return "DC"
        case "saturn": return "SAT"
        case "disc": return "ISO"
        case "archive": return "ZIP"
        default: return platform.uppercased()
        }
    }
}

struct PlatformBadge: View {
    let platform: String

    var body: some View {
        let color = PlatformStyle.color(platform)
        Text(PlatformStyle.shortName(platform))
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Jaquette du jeu (image à côté du fichier sur le serveur) ou visuel généré.
struct CoverView: View {
    let game: Game
    let client: ServerClient?
    var cornerRadius: CGFloat = 14

    var body: some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let url = coverURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
            )
    }

    private var coverURL: URL? {
        guard let cover = game.cover, let client else { return nil }
        return client.fileURL(for: cover, tokenInQuery: true)
    }

    private var iconURL: URL? {
        guard let icon = game.icon, let client else { return nil }
        return client.iconURL(for: icon)
    }

    private var placeholder: some View {
        let color = PlatformStyle.color(game.platform)
        return ZStack {
            LinearGradient(
                colors: [color, color.opacity(0.55)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 10) {
                if let iconURL {
                    AsyncImage(url: iconURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            Image(systemName: PlatformStyle.symbol(game.platform))
                                .font(.system(size: 38, weight: .semibold))
                        }
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                } else {
                    Image(systemName: PlatformStyle.symbol(game.platform))
                        .font(.system(size: 38, weight: .semibold))
                }
                Text(game.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 10)
            }
            .foregroundStyle(Color.white)
        }
    }
}

struct StorageCard: View {
    let title: String
    let systemImage: String
    let free: Int64
    let total: Int64
    let tint: Color
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
            ProgressView(value: usedFraction)
                .tint(tint)
            Text("\(Format.bytes(free)) libres sur \(Format.bytes(total))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(total - free) / Double(total)))
    }
}

/// Espace libre sur le serveur et sur l'iPad.
struct StorageOverview: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var local: LocalStore

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
            if let info = library.serverInfo {
                StorageCard(
                    title: info.name,
                    systemImage: "server.rack",
                    free: info.storage.free,
                    total: info.storage.total,
                    tint: .purple,
                    detail: "\(info.gameCount) jeux sur le serveur"
                )
            }
            StorageCard(
                title: "iPad",
                systemImage: "ipad",
                free: local.deviceFree,
                total: local.deviceTotal,
                tint: .blue,
                detail: "Jeux copiés : \(Format.bytes(local.usedByGames))"
            )
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension View {
    func cardStyle() -> some View {
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
