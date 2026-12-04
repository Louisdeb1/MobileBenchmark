import SwiftUI

private let neonCyan = Color(red: 0.3, green: 0.9, blue: 1)
private let neonPink = Color(red: 1, green: 0.3, blue: 0.75)
private let neonAmber = Color(red: 1, green: 0.62, blue: 0.25)

struct TitleView: View {
    let game: PrismeGame
    @ObservedObject var hud: PrismeHUDState
    @State private var panel: Panel?

    enum Panel { case bestiary, settings }

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.5), .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 26) {
                Spacer()
                Text("PRISME")
                    .font(.system(size: 110, weight: .ultraLight, design: .rounded))
                    .tracking(26)
                    .foregroundStyle(LinearGradient(colors: [neonCyan, neonPink, neonAmber], startPoint: .leading, endPoint: .trailing))
                    .shadow(color: neonPink.opacity(0.7), radius: 18)
                Text("Bougez à gauche, visez à droite. Les éclats verts font monter le multiplicateur.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                HStack(spacing: 22) {
                    ModeCard(title: "Classique",
                             detail: "Trois vaisseaux et trois bombes. Un vaisseau de plus tous les 75 000 points, une bombe tous les 100 000.",
                             best: hud.bestClassic, tint: neonCyan) { game.start(.classic) }
                    ModeCard(title: "Trois minutes",
                             detail: "Pas de bombe, pas de vie à perdre : chaque collision retire quinze secondes au chrono.",
                             best: hud.bestTimed, tint: neonAmber) { game.start(.timed) }
                }
                HStack(spacing: 14) {
                    SmallButton(title: "Bestiaire", symbol: "square.grid.3x3.fill") { panel = .bestiary }
                    SmallButton(title: "Réglages", symbol: "slider.horizontal.3") { panel = .settings }
                }
                Spacer()
                Text("Clavier : ZQSD (ou WASD) pour bouger, IJKL pour tirer, espace pour la bombe. Manette : deux sticks, une gâchette pour la bombe.".frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 40)
            if let panel {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture { self.panel = nil }
                Group {
                    switch panel {
                    case .bestiary: BestiaryView { self.panel = nil }
                    case .settings: SettingsPanel(title: "Réglages") { self.panel = nil }
                    }
                }
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: panel)
    }
}

struct ModeCard: View {
    var title: String
    var detail: String
    var best: Int
    var tint: Color
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title)
                        .font(.title.weight(.semibold))
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.title2)
                }
                .foregroundStyle(tint)
                Text(detail.frenchSpacing)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(best > 0 ? "Record : \(groupedNumber(best))".frenchSpacing : "Pas encore de record")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(22)
            .frame(width: 320, height: 190, alignment: .topLeading)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).stroke(tint.opacity(0.6), lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
    }
}

struct SmallButton: View {
    var title: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .padding(.horizontal, 20)
                .frame(height: 46)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

// MARK: - Bestiary

struct BestiaryView: View {
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Bestiaire")
                    .font(.largeTitle.weight(.light))
                Spacer()
                Button("Fermer", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                    ForEach(EnemyKind.allCases, id: \.self) { kind in
                        EnemyCard(kind: kind)
                    }
                }
            }
        }
        .padding(28)
        .frame(maxWidth: 900, maxHeight: 640)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
        .padding(30)
    }
}

struct EnemyCard: View {
    let kind: EnemyKind

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            EnemyGlyph(kind: kind)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(kind.name)
                        .font(.headline)
                        .foregroundStyle(kind.uiColor)
                    Spacer()
                    Text("\(kind.score) pts")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(kind.hint.frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// The enemy's outline, drawn from the same segments as in the arena.
struct EnemyGlyph: View {
    let kind: EnemyKind

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) * 0.4
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var path = Path()
            if kind == .well {
                path.addEllipse(in: CGRect(x: c.x - s, y: c.y - s, width: s * 2, height: s * 2))
                path.addEllipse(in: CGRect(x: c.x - s * 0.55, y: c.y - s * 0.55, width: s * 1.1, height: s * 1.1))
            } else {
                var segs = Shapes.of(kind)
                if kind == .prism { segs += Shapes.prismCore }
                let angle: CGFloat = kind == .shard || kind == .spindle ? 0 : -.pi / 2
                for seg in segs {
                    path.move(to: point(seg.a, c, s, angle))
                    path.addLine(to: point(seg.b, c, s, angle))
                }
            }
            ctx.addFilter(.shadow(color: kind.uiColor, radius: 5))
            ctx.stroke(path, with: .color(kind.uiColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    private func point(_ p: float2, _ c: CGPoint, _ s: CGFloat, _ angle: CGFloat) -> CGPoint {
        let x = CGFloat(p.x), y = CGFloat(p.y)
        let rx = x * cos(angle) - y * sin(angle)
        let ry = x * sin(angle) + y * cos(angle)
        return CGPoint(x: c.x + rx * s, y: c.y - ry * s)
    }
}

// MARK: - Settings

struct SettingsPanel: View {
    var title: String
    var close: (() -> Void)?
    @ObservedObject private var settings = PrismeSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.largeTitle.weight(.light))
                Spacer()
                if let close {
                    Button("Fermer", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .padding(.horizontal, 20)
            Form {
                Section("Jeu") {
                    Toggle(isOn: $settings.autoAim) {
                        Text("Visée automatique")
                        Text("Sans viser, le vaisseau tire sur l'ennemi le plus proche.")
                    }
                    Toggle("Secousses de l'écran", isOn: $settings.shake)
                }
                Section("Son") {
                    LabeledContent("Musique") {
                        Slider(value: $settings.music, in: 0...1)
                            .frame(width: 220)
                    }
                    LabeledContent("Effets") {
                        Slider(value: $settings.effects, in: 0...1)
                            .frame(width: 220)
                    }
                }
                Section("Image") {
                    LabeledContent("Halo lumineux") {
                        Slider(value: $settings.bloom, in: 0...1.6)
                            .frame(width: 220)
                    }
                    Picker("Résolution", selection: $settings.renderScale) {
                        Text("Économie").tag(0.7)
                        Text("Équilibre").tag(0.85)
                        Text("Netteté").tag(1.0)
                    }
                    Picker("Images par seconde", selection: $settings.fps) {
                        Text("60").tag(60)
                        Text("120").tag(120)
                    }
                    Toggle("Afficher les images par seconde", isOn: $settings.showFPS)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .padding(.vertical, 24)
        .frame(maxWidth: 620, maxHeight: 640)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
        .padding(30)
    }
}

// MARK: - Pause and game over

struct PauseView: View {
    let game: PrismeGame
    @ObservedObject var hud: PrismeHUDState
    @State private var confirmQuit = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Pause")
                        .font(.system(size: 48, weight: .ultraLight, design: .rounded))
                    Text("Score : \(groupedNumber(hud.score))".frenchSpacing)
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                    MenuButton(title: "Reprendre", symbol: "play.fill", primary: true) { game.resume() }
                    MenuButton(title: "Abandonner", symbol: "xmark") { confirmQuit = true }
                }
                .frame(width: 280)
                .padding(.top, 24)
                SettingsPanel(title: "Réglages")
            }
        }
        .confirmationDialog("Abandonner la partie ?", isPresented: $confirmQuit, titleVisibility: .visible) {
            Button("Abandonner", role: .destructive) { game.quitToTitle() }
            Button("Continuer", role: .cancel) {}
        } message: {
            Text("Le score de cette partie ne sera pas enregistré.")
        }
    }
}

struct GameOverView: View {
    let game: PrismeGame
    @ObservedObject var hud: PrismeHUDState

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            if let r = hud.result {
                VStack(spacing: 18) {
                    Text(r.mode == .timed ? "Temps écoulé" : "Plus de vaisseau")
                        .font(.system(size: 30, weight: .light, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                    Text(groupedNumber(r.score))
                        .font(.system(size: 92, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(LinearGradient(colors: [neonCyan, neonPink], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: neonPink.opacity(0.6), radius: 14)
                    if r.record {
                        Label("Nouveau record", systemImage: "star.fill")
                            .font(.headline)
                            .foregroundStyle(neonAmber)
                    } else {
                        Text("Record : \(groupedNumber(r.best))".frenchSpacing)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    HStack(spacing: 34) {
                        stat("Ennemis détruits", "\(r.kills)")
                        stat("Temps tenu", String(format: "%d:%02d", r.seconds / 60, r.seconds % 60))
                        stat("Multiplicateur final", "× \(r.multiplier)")
                    }
                    .padding(.vertical, 8)
                    HStack(spacing: 14) {
                        MenuButton(title: "Rejouer", symbol: "arrow.clockwise", primary: true) { game.start(r.mode) }
                        MenuButton(title: "Menu", symbol: "house.fill") { game.quitToTitle() }
                    }
                }
                .padding(40)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30))
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MenuButton: View {
    var title: String
    var symbol: String
    var primary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 240, height: 52)
        }
        .buttonStyle(.plain)
        .foregroundStyle(primary ? Color.black : Color.white)
        .background(primary ? AnyShapeStyle(Color.white.opacity(0.92)) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
    }
}
