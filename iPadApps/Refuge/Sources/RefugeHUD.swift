import SwiftUI

/// Everything drawn over the 3D view.
struct RefugeRootHUD: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        ZStack {
            if !hud.loaded {
                LoadingView(text: hud.loadingText)
            } else {
                switch hud.overlay {
                case .title:
                    TitleView(game: game, hud: hud)
                case .bag:
                    BagView(game: game, hud: hud)
                case .pause:
                    PauseView(game: game, hud: hud)
                case .dead:
                    DeathView(game: game, hud: hud)
                case .rescued:
                    RescueView(game: game, hud: hud)
                case .none:
                    if !ShotMode.isActive {
                        PlayHUD(game: game, hud: hud)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: hud.overlay)
    }
}

// MARK: - In-game HUD

struct PlayHUD: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState
    @ObservedObject var settings = RefugeSettings.shared

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                VirtualJoystick(input: game.input, radius: 66)
                    .frame(maxWidth: .infinity)
                LookPad(input: game.input)
                    .frame(maxWidth: .infinity)
            }
            .ignoresSafeArea()

            // Red edge when hurt.
            RadialGradient(colors: [.clear, .red.opacity(0.55)], center: .center, startRadius: 260, endRadius: 760)
                .opacity(hud.hurt)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    VitalsPanel(hud: hud, showFPS: settings.showFPS)
                    Spacer()
                    Compass(heading: hud.heading, markers: hud.markers)
                    Spacer()
                    TopButtons(game: game, hud: hud)
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                if let toast = hud.toast {
                    ToastView(toast: toast)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .id(toast.id)
                }
                Spacer()
                if let pickup = hud.pickup {
                    Text(pickup)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.45), in: Capsule())
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
                if hud.building {
                    BuildBar(game: game, hud: hud)
                } else {
                    if let prompt = hud.prompt {
                        PromptButton(game: game, title: prompt, hint: hud.hint)
                    }
                    Hotbar(game: game, hud: hud)
                }
            }
            .padding(.bottom, 18)
            .animation(.spring(duration: 0.35), value: hud.toast)
            .animation(.easeInOut(duration: 0.2), value: hud.prompt)
            .animation(.easeInOut(duration: 0.2), value: hud.pickup)

            HStack {
                Spacer()
                StaminaWheel(value: hud.stamina)
                    .opacity(hud.staminaVisible ? 1 : 0)
                    .animation(.easeInOut(duration: 0.4), value: hud.staminaVisible)
                    .offset(x: 70, y: -40)
                Spacer()
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    ActionCluster(game: game, hud: hud)
                }
                .padding(.trailing, 30)
                .padding(.bottom, 34)
            }

            if hud.sleeping {
                VStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Tu dors")
                        .font(.system(size: 34, weight: .light, design: .serif))
                        .foregroundStyle(.white)
                    Text(hud.clock)
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                }
                .accessibilityElement(children: .combine)
                .allowsHitTesting(false)
            }
        }
    }
}

struct VitalsPanel: View {
    @ObservedObject var hud: RefugeHUDState
    var showFPS: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            VitalBar(symbol: "heart.fill", label: "Santé", value: hud.health, color: .red)
            VitalBar(symbol: "fork.knife", label: "Faim", value: hud.food, color: .orange)
            VitalBar(symbol: "flame.fill", label: "Chaleur", value: hud.warmth, color: hud.warmth < 0.3 ? .cyan : .yellow)
            HStack(spacing: 8) {
                Image(systemName: "thermometer.medium")
                    .foregroundStyle(hud.temperature <= 0 ? .cyan : .white)
                    .frame(width: 18)
                Text("\(hud.temperature)\u{00A0}°C")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                if hud.sheltered { status("house.fill", "À l'abri") }
                if hud.nearFire { status("flame", "Près du feu") }
                if hud.wet { status("drop.fill", "Mouillé") }
                if hud.hostile { status("pawprint.fill", "Bête en chasse").foregroundStyle(.red) }
            }
            HStack(spacing: 8) {
                Image(systemName: "sun.horizon.fill").frame(width: 18)
                Text("Jour \(hud.day) · \(hud.clock)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            HStack(spacing: 8) {
                Image(systemName: "flame.fill").foregroundStyle(.orange).frame(width: 18)
                Text("Signaux \(hud.towersLit)/\(hud.towersTotal)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            if showFPS {
                Text("\(hud.fps) i/s")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(hud.fps >= 55 ? .green : (hud.fps >= 28 ? .yellow : .red))
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: 230, alignment: .leading)
        .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
        .allowsHitTesting(false)
    }

    private func status(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.caption)
            .accessibilityLabel(label)
    }
}

struct VitalBar: View {
    var symbol: String
    var label: String
    var value: Float
    var color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 18)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: geo.size.width * CGFloat(max(0, min(1, value))))
                }
            }
            .frame(height: 9)
        }
        .opacity(value < 0.2 ? 0.75 + 0.25 * Double(value * 5) : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Double(value).formatted(.percent.precision(.fractionLength(0))))
    }
}

struct TopButtons: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        HStack(spacing: 12) {
            round("backpack.fill", "Sac et artisanat") { game.openBag(chest: nil) }
            round(hud.building ? "xmark" : "hammer.fill", hud.building ? "Quitter la construction" : "Construire") { game.toggleBuild() }
            round("pause.fill", "Pause") { hud.overlay = .pause }
        }
    }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 50, height: 50)
                .background(.black.opacity(0.3), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

struct Compass: View {
    var heading: Float
    var markers: [CompassMarker]
    private let width: CGFloat = 460

    static func distanceText(_ metres: Float) -> String {
        if metres < 1000 { return "\(Int(metres)) m" }
        return Double(metres / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }

    var body: some View {
        ZStack {
            Capsule().fill(.black.opacity(0.28)).frame(width: width, height: 44)
            Canvas { ctx, size in
                let mid = size.width / 2
                let pxPerRad = size.width / 2.8
                for k in 0..<72 {
                    let a = Float(k) / 72 * 2 * .pi
                    let rel = angleDelta(heading, a)
                    guard abs(rel) < 1.35 else { continue }
                    let x = mid + CGFloat(rel) * pxPerRad
                    let major = k % 9 == 0
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height - (major ? 14 : 8)))
                    path.addLine(to: CGPoint(x: x, y: size.height - 3))
                    ctx.stroke(path, with: .color(.white.opacity(major ? 0.8 : 0.35)), lineWidth: major ? 2 : 1)
                    if major {
                        let names = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
                        let label = Text(names[k / 9]).font(.system(size: 13, weight: k == 0 ? .heavy : .semibold))
                            .foregroundStyle(k == 0 ? Color.red : Color.white)
                        ctx.draw(label, at: CGPoint(x: x, y: 12))
                    }
                }
            }
            .frame(width: width - 30, height: 44)
            ForEach(markers) { m in
                VStack(spacing: 0) {
                    Image(systemName: m.symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(m.color)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                    Text(Self.distanceText(m.distance))
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }
                .offset(x: CGFloat(m.angle) * (width - 30) / 2.8, y: 34)
            }
            Rectangle().fill(.white).frame(width: 2, height: 16).offset(y: -14)
        }
        .frame(width: width, height: 70, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ToastView: View {
    let toast: RefugeToast

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: toast.symbol)
                .font(.system(size: 26))
                .foregroundStyle(toast.warning ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(.headline).foregroundStyle(.white)
                if let s = toast.subtitle {
                    Text(s.frenchSpacing).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 620)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}

struct PromptButton: View {
    let game: RefugeGame
    var title: String
    var hint: String?

    var body: some View {
        Button {
            // A press stays queued until the next frame consumes it, so it can be released at once.
            game.input.press("interact")
            game.input.release("interact")
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    Image(systemName: "hand.tap.fill")
                    Text(title)
                }
                .font(.headline)
                if let hint {
                    Text(hint)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// Tools within reach of the thumb: bare hands and every tool carried.
struct Hotbar: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        HStack(spacing: 8) {
            slot(nil)
            ForEach(hud.tools) { tool in slot(tool) }
        }
        .padding(6)
        .background(.black.opacity(0.3), in: Capsule())
    }

    private func slot(_ item: Item?) -> some View {
        let selected = hud.equipped == item
        return Button {
            game.equip(item)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Label(item?.name ?? "Mains nues", systemImage: item?.symbol ?? "hand.raised.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .background(selected ? Color.orange.opacity(0.85) : Color.white.opacity(0.12), in: Circle())
                if item == .bow {
                    Text("\(hud.arrows)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(3)
                        .background(.black.opacity(0.7), in: Capsule())
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Piece palette, rotation and demolition while building.
struct BuildBar: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        VStack(spacing: 8) {
            if let reason = hud.buildReason, !hud.buildValid {
                Text(reason)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.5), in: Capsule())
            }
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PieceKind.allCases) { kind in
                            pieceButton(kind)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .frame(maxWidth: 640)
                Button("Tourner", systemImage: "rotate.right") { game.rotatePiece() }
                    .buttonStyle(.bordered)
                Button("Démonter", systemImage: "hammer") { game.demolish() }
                    .buttonStyle(.bordered)
                    .tint(.red)
            }
            .padding(8)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 18))
        }
        .environment(\.colorScheme, .dark)
    }

    private func pieceButton(_ kind: PieceKind) -> some View {
        let selected = hud.buildKind == kind
        let affordable = kind.cost.allSatisfy { cost in hud.stacks.first { $0.item == cost.0 }.map { $0.count >= cost.1 } ?? false }
        return Button {
            game.selectPiece(kind)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 18))
                Text(kind.name)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                Text(kind.cost.map { "\($0.1) \($0.0.name.lowercased())" }.joined(separator: " · "))
                    .font(.system(size: 9))
                    .foregroundStyle(affordable ? Color.white.opacity(0.7) : Color.red.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(width: 96, height: 64)
            .background(selected ? Color.orange.opacity(0.8) : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct StaminaWheel: View {
    var value: Float

    var body: some View {
        ZStack {
            Circle().stroke(.black.opacity(0.35), lineWidth: 8)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, value))))
                .stroke(value < 0.25 ? Color.orange : Color.green, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 46, height: 46)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Main action (strike, shoot or place), jump and run.
struct ActionCluster: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            ActionButton(input: game.input, action: "run", symbol: "hare.fill", label: hud.mode == .swim ? "Crawl" : "Course", size: 62)
            VStack(spacing: 14) {
                ActionButton(input: game.input, action: "jump", symbol: hud.mode == .climb ? "arrow.up.to.line" : "arrow.up",
                             label: "Saut", size: 66)
                ActionButton(input: game.input, action: "use", symbol: useSymbol, label: useLabel, size: 86, tint: .orange)
            }
        }
    }

    private var useSymbol: String {
        if hud.building { return "plus.square.fill" }
        if hud.equipped == .bow { return "scope" }
        return hud.equipped?.symbol ?? "hand.raised.fill"
    }

    private var useLabel: String {
        if hud.building { return "Poser" }
        if hud.equipped == .bow { return "Tirer" }
        return "Frapper"
    }
}
