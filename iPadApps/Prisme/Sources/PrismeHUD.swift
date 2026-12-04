import SwiftUI

struct PrismeRootHUD: View {
    let game: PrismeGame
    @ObservedObject var hud: PrismeHUDState

    var body: some View {
        ZStack {
            switch hud.overlay {
            case .title:
                TitleView(game: game, hud: hud)
            case .playing:
                PlayHUD(game: game, hud: hud)
            case .paused:
                PlayHUD(game: game, hud: hud)
                    .allowsHitTesting(false)
                PauseView(game: game, hud: hud)
            case .gameOver:
                GameOverView(game: game, hud: hud)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Score, lives, toasts and the touch controls.
struct PlayHUD: View {
    let game: PrismeGame
    @ObservedObject var hud: PrismeHUDState
    @ObservedObject private var settings = PrismeSettings.shared

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                VirtualJoystick(input: game.input, radius: 70)
                AimStick(aim: game.aim, radius: 70)
            }
            VStack {
                topBar
                if let toast = hud.toast {
                    ToastView(toast: toast)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .id(toast.id)
                }
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .animation(.easeOut(duration: 0.25), value: hud.toast)
            if hud.mode == .classic && hud.bombs > 0 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        ActionButton(input: game.input, action: "bomb", symbol: "circle.hexagongrid.fill",
                                     label: "Bombe", size: 66, tint: Color(red: 1, green: 0.75, blue: 0.4))
                    }
                }
                .padding(.trailing, 34)
                .padding(.bottom, 250)
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(groupedNumber(hud.score))
                    .font(.system(size: 40, weight: .light, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text("× \(hud.multiplier)")
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(red: 0.6, green: 1, blue: 0.4))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Score \(hud.score), multiplicateur \(hud.multiplier)")
            Spacer()
            if hud.mode == .timed {
                Text(clock(hud.timeLeft))
                    .font(.system(size: 44, weight: .ultraLight, design: .rounded).monospacedDigit())
                    .foregroundStyle(hud.timeLeft <= 20 ? Color(red: 1, green: 0.45, blue: 0.35) : Color.white)
                    .accessibilityLabel("Temps restant \(hud.timeLeft) secondes")
                Spacer()
            }
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 14) {
                    if hud.mode == .classic {
                        counter(symbol: "location.north.fill", count: hud.lives, label: "vaisseaux",
                                color: Color(red: 1, green: 0.95, blue: 0.85))
                        counter(symbol: "circle.hexagongrid.fill", count: hud.bombs, label: "bombes",
                                color: Color(red: 1, green: 0.75, blue: 0.4))
                    }
                    Button("Pause", systemImage: "pause.fill") { game.pause() }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .frame(width: 50, height: 50)
                        .background(.ultraThinMaterial, in: Circle())
                }
                if settings.showFPS {
                    Text("\(hud.fps) i/s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 6)
    }

    private func counter(symbol: String, count: Int, label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text("\(count)")
                .monospacedDigit()
        }
        .font(.title3.weight(.semibold))
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) \(label)")
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct ToastView: View {
    let toast: PrismeToast

    var body: some View {
        VStack(spacing: 4) {
            Text(toast.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(toast.color)
            Text(toast.text)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(toast.color.opacity(0.5), lineWidth: 1) }
        .allowsHitTesting(false)
    }
}

/// Right-thumb stick: the direction sets the aim and holding it fires.
struct AimStick: View {
    let aim: AimInput
    var radius: CGFloat = 64
    @State private var origin: CGPoint?
    @State private var knob: CGPoint = .zero

    private let tint = Color(red: 1, green: 0.62, blue: 0.3)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear.contentShape(Rectangle())
                let center = origin ?? CGPoint(x: geo.size.width - radius - 40, y: geo.size.height - radius - 50)
                Circle()
                    .fill(tint.opacity(origin == nil ? 0.06 : 0.12))
                    .stroke(tint.opacity(0.45), lineWidth: 2)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)
                Circle()
                    .fill(tint.opacity(origin == nil ? 0.25 : 0.6))
                    .frame(width: radius * 0.9, height: radius * 0.9)
                    .position(x: center.x + knob.x, y: center.y + knob.y)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if origin == nil { origin = value.startLocation }
                        guard let o = origin else { return }
                        var d = CGPoint(x: value.location.x - o.x, y: value.location.y - o.y)
                        let len = sqrt(d.x * d.x + d.y * d.y)
                        if len > radius { d = CGPoint(x: d.x / len * radius, y: d.y / len * radius) }
                        knob = d
                        if len > radius * 0.2 {
                            aim.vector = float2(Float(d.x / max(len, 1)), Float(-d.y / max(len, 1)))
                        }
                    }
                    .onEnded { _ in
                        origin = nil
                        knob = .zero
                        aim.vector = .zero
                    }
            )
        }
        .accessibilityLabel("Viser et tirer")
    }
}
