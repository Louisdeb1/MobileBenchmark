import SwiftUI

/// Everything drawn over the 3D view.
struct AstralRootHUD: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState

    var body: some View {
        ZStack {
            switch hud.overlay {
            case .loading:
                LoadingView(text: hud.loadingText)
            case .title:
                TitleView(game: game, hud: hud)
            case .none:
                // The battle and race screenshots (presets 4 and 7) keep the HUD.
                if !ShotMode.isActive || ShotMode.index == 4 || ShotMode.index == 7 {
                    FlightHUD(game: game, hud: hud)
                }
            case .station:
                StationView(game: game, hud: hud)
            case .map:
                MapView(game: game, hud: hud)
            case .pause:
                PauseView(game: game, hud: hud)
            case .dead:
                DeathView(game: game, hud: hud)
            case .jump:
                JumpView(target: hud.jumpTarget)
            case .ending:
                EndingView(game: game, hud: hud)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: hud.overlay)
    }
}

// MARK: - Flight HUD

struct FlightHUD: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @ObservedObject private var settings = AstralSettings.shared

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                VirtualJoystick(input: game.input, radius: 70)
                    .frame(maxWidth: .infinity)
                LookPad(input: game.input)
                    .frame(maxWidth: .infinity)
            }
            .ignoresSafeArea()

            effects
            MarkerLayer(markers: hud.markers)
            Reticle(cruise: hud.cruise == 2, hit: hud.hitMarker, kill: hud.killMarker)
                .allowsHitTesting(false)
            if let callout = hud.callout {
                CalloutView(callout: callout)
                    .id(callout.id)
                    .transition(.scale(scale: 1.5).combined(with: .opacity))
                    .offset(y: -120)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        ShipStatusPanel(hud: hud)
                        if hud.missileWarning {
                            MissileWarningView()
                                .transition(.opacity)
                        }
                    }
                    Spacer(minLength: 10)
                    VStack(spacing: 8) {
                        NavPanel(hud: hud)
                        if let toast = hud.toast {
                            ToastView(toast: toast)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: 460)
                    Spacer(minLength: 10)
                    topButtons
                }
                if let boss = hud.boss {
                    BossBar(boss: boss)
                        .transition(.opacity)
                }
                if let race = hud.race {
                    RaceBanner(race: race)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                HStack(alignment: .bottom, spacing: 16) {
                    Spacer()
                    VStack(spacing: 10) {
                        if let prompt = hud.prompt {
                            PromptView(prompt: prompt)
                                .transition(.opacity)
                        }
                        SpeedReadout(hud: hud)
                        RadarView(dots: hud.radar)
                    }
                    .frame(width: 300)
                    Spacer()
                    controls
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .animation(.easeOut(duration: 0.2), value: hud.toast)
        .animation(.easeOut(duration: 0.2), value: hud.prompt)
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: hud.callout)
        .animation(.easeOut(duration: 0.3), value: hud.boss != nil)
        .animation(.easeOut(duration: 0.3), value: hud.race != nil)
        .animation(.easeOut(duration: 0.2), value: hud.missileWarning)
    }

    private var effects: some View {
        ZStack {
            RadialGradient(colors: [.clear, .red.opacity(0.6)], center: .center, startRadius: 280, endRadius: 780)
                .opacity(hud.hurt)
            RadialGradient(colors: [.clear, Color(red: 0.3, green: 0.6, blue: 1).opacity(0.35)], center: .center,
                           startRadius: 320, endRadius: 820)
                .opacity(hud.cruise == 2 ? 1 : hud.cruiseCharge * 0.6)
            if hud.hull < 0.25 {
                RoundedRectangle(cornerRadius: 0)
                    .stroke(.red.opacity(0.5), lineWidth: 6)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var topButtons: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 10) {
                HUDIconButton(symbol: "map.fill", label: "Carte") { game.openMap() }
                HUDIconButton(symbol: "pause.fill", label: "Pause") { hud.overlay = .pause }
            }
            if settings.showFPS {
                Text("\(hud.fps) i/s")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var controls: some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(spacing: 12) {
                ActionButton(input: game.input, action: "autopilot", symbol: "location.north.line.fill", label: "Pilote",
                             size: 58, tint: hud.autopilot ? .green : .white)
                ActionButton(input: game.input, action: "cruise", symbol: "forward.fill", label: "Croisière",
                             size: 58, tint: hud.cruise > 0 ? .cyan : .white)
                ActionButton(input: game.input, action: "boost", symbol: "hare.fill", label: "Boost",
                             size: 58, tint: hud.boost ? .orange : .white)
            }
            VStack(spacing: 12) {
                if let prompt = hud.prompt {
                    ActionButton(input: game.input, action: "interact", symbol: prompt.symbol, label: "Action",
                                 size: 70, tint: .yellow)
                }
                ActionButton(input: game.input, action: "missile", symbol: "paperplane.fill", label: "Missile · \(hud.missiles)",
                             size: 62, tint: missileTint)
                ActionButton(input: game.input, action: "fire", symbol: "scope", label: "Tir", size: 96, tint: .cyan)
            }
            ThrottleSlider(value: hud.throttle) { game.throttleSet = $0 }
        }
    }

    /// White when ready, yellow while a lock builds, red once locked, grey when the rack is empty.
    private var missileTint: Color {
        if hud.missiles == 0 { return .gray }
        switch hud.lockState {
        case 2: return .red
        case 1: return .yellow
        default: return .white
        }
    }
}

// MARK: Combat overlays

/// Kills, streaks, shield down: a big word that pops in the middle of the screen.
struct CalloutView: View {
    let callout: AstralCallout

    var body: some View {
        VStack(spacing: 4) {
            Text(callout.title)
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(color)
            if let detail = callout.detail {
                Text(detail)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .shadow(color: color.opacity(0.7), radius: 12)
        .shadow(color: .black.opacity(0.8), radius: 3)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch callout.tone {
        case .neutral: return .white
        case .gold: return Color(red: 1, green: 0.82, blue: 0.35)
        case .danger: return Color(red: 1, green: 0.35, blue: 0.3)
        case .cool: return Color(red: 0.45, green: 0.85, blue: 1)
        }
    }
}

/// The capital ship's name, hull and shield.
struct BossBar: View {
    let boss: BossInfo
    private let width: CGFloat = 440

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: boss.shielded ? "shield.lefthalf.filled" : "flame.fill")
                    .foregroundStyle(boss.shielded ? Color.cyan : Color.orange)
                Text(boss.name.uppercased())
                    .font(.system(.subheadline, design: .serif).weight(.bold))
                    .tracking(5)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.55, green: 0.06, blue: 0.05), Color(red: 1, green: 0.3, blue: 0.2)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: width * CGFloat(max(0, min(1, boss.hull))))
                Capsule()
                    .fill(Color(red: 0.45, green: 0.8, blue: 1).opacity(0.9))
                    .frame(width: width * CGFloat(max(0, min(1, boss.shield))), height: 3)
                    .offset(y: -7)
            }
            .frame(width: width, height: 10)
            Text(status)
                .font(.caption.weight(.semibold))
                .foregroundStyle(boss.shielded ? Color.cyan : Color.orange)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityValue("Coque \(Int(boss.hull * 100)) %")
    }

    private var status: String {
        if boss.shielded {
            return "Bouclier impénétrable · tourelles \(boss.turrets)/\(boss.turretsMax)"
        }
        return "Bouclier effondré : visez la coque !".frenchSpacing
    }
}

/// Blinking alert while a pirate missile closes in.
struct MissileWarningView: View {
    @State private var on = false

    var body: some View {
        Label("MISSILE EN APPROCHE", systemImage: "exclamationmark.triangle.fill")
            .font(.headline.weight(.heavy))
            .tracking(2)
            .foregroundStyle(.red)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay { Capsule().stroke(.red.opacity(0.7), lineWidth: 1.5) }
            .opacity(on ? 1 : 0.4)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.3).repeatForever(autoreverses: true)) { on = true }
            }
            .allowsHitTesting(false)
    }
}

/// The missile lock around a hostile marker: a dashed square closing in, solid red once locked.
struct LockDiamond: View {
    let progress: Double

    var body: some View {
        let locked = progress >= 1
        let size: CGFloat = locked ? 46 : CGFloat(74 - 28 * progress)
        Rectangle()
            .stroke(locked ? Color.red : Color.yellow,
                    style: StrokeStyle(lineWidth: locked ? 2.4 : 1.6, dash: locked ? [] : [7, 5]))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(locked ? 45 : 45 + progress * 120))
    }
}

struct HUDIconButton: View {
    var symbol: String
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 50, height: 50)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(label)
    }
}

// MARK: Panels

struct ShipStatusPanel: View {
    @ObservedObject var hud: AstralHUDState

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(hud.systemName)
                .font(.headline)
            GaugeRow(symbol: "shield.lefthalf.filled", value: hud.shield, color: Color(red: 0.35, green: 0.7, blue: 1))
            GaugeRow(symbol: "hexagon.fill", value: hud.hull, color: hud.hull < 0.3 ? .red : Color(red: 0.95, green: 0.75, blue: 0.35))
            GaugeRow(symbol: "hare.fill", value: hud.boostLevel, color: .orange)
            HStack(spacing: 14) {
                Label(formatCredits(hud.credits), systemImage: "creditcard.fill")
                Label("\(hud.cargoUsed)/\(hud.cargoMax)", systemImage: "shippingbox.fill")
                    .foregroundStyle(hud.cargoUsed >= hud.cargoMax ? .orange : .white)
                Label("\(hud.fragments)/5", systemImage: "sparkle")
                    .foregroundStyle(Color(red: 0.45, green: 1, blue: 0.9))
            }
            .font(.footnote.monospacedDigit().weight(.semibold))
            .labelStyle(CompactLabelStyle())
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: 280, alignment: .leading)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

struct GaugeRow: View {
    var symbol: String
    var value: Double
    var color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.caption)
                .frame(width: 16)
                .foregroundStyle(color)
            ZStack {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(color)
                    .scaleEffect(x: max(0.001, min(1, value)), anchor: .leading)
            }
            .frame(height: 7)
        }
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) %")
    }
}

struct NavPanel: View {
    @ObservedObject var hud: AstralHUDState

    var body: some View {
        if let nav = hud.nav {
            HStack(spacing: 12) {
                Image(systemName: nav.symbol)
                    .font(.title3)
                    .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(nav.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(nav.detail)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(nav.distance)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                    Text(nav.eta)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                if hud.autopilot {
                    Image(systemName: "location.north.line.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("Pilote automatique actif")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.black.opacity(0.35), in: Capsule())
        }
    }
}

struct ToastView: View {
    let toast: AstralToast

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: toast.symbol)
                .font(.title3)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(toast.title)
                    .font(toast.tone == .lore ? .system(.headline, design: .serif) : .headline)
                if let subtitle = toast.subtitle {
                    Text(subtitle)
                        .font(toast.tone == .lore ? .system(.subheadline, design: .serif) : .subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(tint.opacity(0.5), lineWidth: 1) }
        .environment(\.colorScheme, .dark)
    }

    private var tint: Color {
        switch toast.tone {
        case .info: return .white
        case .good: return .green
        case .warning: return .orange
        case .lore: return Color(red: 0.45, green: 1, blue: 0.9)
        }
    }
}

struct PromptView: View {
    let prompt: PromptInfo

    var body: some View {
        VStack(spacing: 6) {
            Text(prompt.title)
                .font(.headline)
            HStack(spacing: 8) {
                Image(systemName: prompt.symbol)
                Text(prompt.action)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.yellow)
            if let p = prompt.progress {
                ProgressView(value: p)
                    .tint(Color(red: 0.45, green: 1, blue: 0.9))
                    .frame(width: 200)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct SpeedReadout: View {
    @ObservedObject var hud: AstralHUDState

    var body: some View {
        VStack(spacing: 2) {
            Text(formatSpeed(hud.speed))
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
            if hud.cruise == 2 {
                Text("CROISIÈRE")
                    .font(.caption2.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(.cyan)
            } else if hud.cruise == 1 {
                ProgressView(value: hud.cruiseCharge)
                    .tint(.cyan)
                    .frame(width: 120)
            } else if let block = hud.cruiseBlock, hud.hostiles > 0 || hud.speed > 0 {
                Text(block)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 4)
    }
}

/// Vertical throttle: drag anywhere on it to set the engine power.
struct ThrottleSlider: View {
    var value: Float
    var setValue: (Float) -> Void

    private let height: CGFloat = 250

    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(.black.opacity(0.35))
            Capsule()
                .fill(LinearGradient(colors: [.cyan.opacity(0.5), .cyan], startPoint: .bottom, endPoint: .top))
                .frame(height: max(24, height * CGFloat(value)))
            Image(systemName: "flame.fill")
                .font(.caption)
                .foregroundStyle(.white)
                .padding(.bottom, 6)
        }
        .frame(width: 52, height: height)
        .overlay { Capsule().stroke(.white.opacity(0.35), lineWidth: 1) }
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            let v = 1 - g.location.y / height
            setValue(Float(min(max(v, 0), 1)))
        })
        .accessibilityElement()
        .accessibilityLabel("Poussée")
        .accessibilityValue("\(Int(value * 100)) %")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: setValue(min(1, value + 0.1))
            case .decrement: setValue(max(0, value - 0.1))
            @unknown default: break
            }
        }
    }
}

struct Reticle: View {
    var cruise: Bool
    var hit: Double = 0
    var kill: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.55), lineWidth: 1.5)
                .frame(width: 26, height: 26)
            Circle()
                .fill(.white.opacity(0.8))
                .frame(width: 3, height: 3)
            if cruise {
                Circle()
                    .stroke(.cyan.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                    .frame(width: 70, height: 70)
            }
            // Hit marks: four ticks that flash on a hit, red and wider on a kill.
            ForEach(0..<4, id: \.self) { k in
                Capsule()
                    .fill(kill > 0.05 ? Color.red : Color.white)
                    .frame(width: 2.5, height: 10)
                    .offset(y: -19 - 7 * kill)
                    .rotationEffect(.degrees(45 + Double(k) * 90))
            }
            .opacity(max(hit, kill))
        }
    }
}

// MARK: Radar

struct RadarView: View {
    let dots: [RadarDot]

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(disc, with: .color(.black.opacity(0.4)))
            ctx.stroke(disc, with: .color(.white.opacity(0.3)), lineWidth: 1)
            for k: CGFloat in [0.33, 0.66] {
                let rr = r * k
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
            var cone = Path()
            cone.move(to: c)
            cone.addLine(to: CGPoint(x: c.x - r * 0.5, y: c.y - r * 0.87))
            cone.addLine(to: CGPoint(x: c.x + r * 0.5, y: c.y - r * 0.87))
            cone.closeSubpath()
            ctx.fill(cone, with: .color(.white.opacity(0.05)))
            for d in dots {
                let p = CGPoint(x: c.x + d.x * r * 0.95, y: c.y - d.y * r * 0.95)
                let (color, dotSize) = style(d.kind)
                let rect = CGRect(x: p.x - dotSize / 2, y: p.y - dotSize / 2, width: dotSize, height: dotSize)
                if d.kind == .target {
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: p.x, y: p.y - 5))
                    diamond.addLine(to: CGPoint(x: p.x + 5, y: p.y))
                    diamond.addLine(to: CGPoint(x: p.x, y: p.y + 5))
                    diamond.addLine(to: CGPoint(x: p.x - 5, y: p.y))
                    diamond.closeSubpath()
                    ctx.stroke(diamond, with: .color(color), lineWidth: 1.5)
                } else if d.above {
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                } else {
                    ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 1.2)
                }
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(.white))
        }
        .frame(width: 150, height: 150)
        .accessibilityLabel("Radar")
    }

    private func style(_ kind: RadarDot.Kind) -> (Color, CGFloat) {
        switch kind {
        case .hostile: return (.red, 7)
        case .friend: return (.green, 6)
        case .station: return (.white, 8)
        case .loot: return (.yellow, 4)
        case .target: return (Color(red: 1, green: 0.85, blue: 0.4), 10)
        case .rock: return (.gray.opacity(0.7), 4)
        case .creature: return (Color(red: 0.4, green: 0.95, blue: 0.85), 6)
        case .ring: return (Color(red: 1, green: 0.78, blue: 0.3), 8)
        }
    }
}

// MARK: Markers

struct MarkerLayer: View {
    let markers: [HUDMarker]

    var body: some View {
        ZStack {
            ForEach(markers) { m in
                MarkerView(marker: m)
                    .position(x: m.x, y: m.y)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct MarkerView: View {
    let marker: HUDMarker

    var body: some View {
        if marker.onScreen {
            onScreen
        } else {
            VStack(spacing: 2) {
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 16))
                    .rotationEffect(.radians(marker.angle))
                    .foregroundStyle(color)
                if !marker.label.isEmpty {
                    Text(marker.label)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                Text(marker.distance)
                    .font(.caption2.monospacedDigit())
            }
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 3)
        }
    }

    @ViewBuilder private var onScreen: some View {
        switch marker.kind {
        case .loot:
            Circle().fill(.yellow.opacity(0.8)).frame(width: 5, height: 5)
        case .body:
            VStack(spacing: 1) {
                Text(marker.label).font(.caption.weight(.medium))
                Text(marker.distance).font(.caption2.monospacedDigit()).opacity(0.7)
            }
            .foregroundStyle(.white.opacity(0.75))
            .shadow(color: .black, radius: 3)
        case .hostile:
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 3)
                    .stroke(.red, lineWidth: 1.6)
                    .frame(width: 30, height: 30)
                    .overlay {
                        if marker.lock >= 0 { LockDiamond(progress: marker.lock) }
                    }
                if marker.health >= 0 {
                    Capsule().fill(.white.opacity(0.2)).frame(width: 34, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule().fill(.red).frame(width: 34 * max(0, min(1, marker.health)), height: 4)
                        }
                }
                if !marker.label.isEmpty {
                    Text(marker.label).font(.caption2.weight(.bold)).foregroundStyle(.red)
                }
                if marker.lock >= 1 {
                    Text("VERROUILLÉ").font(.caption2.weight(.heavy)).foregroundStyle(.red)
                }
                if !marker.distance.isEmpty {
                    Text(marker.distance).font(.caption2.monospacedDigit())
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 2)
            .offset(y: 14)
        default:
            VStack(spacing: 2) {
                icon
                Text(marker.label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(marker.distance)
                    .font(.caption2.monospacedDigit())
                    .opacity(0.75)
            }
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 3)
            .offset(y: 18)
        }
    }

    @ViewBuilder private var icon: some View {
        switch marker.kind {
        case .target:
            Image(systemName: "diamond")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(color)
        case .gate:
            Image(systemName: "circle.circle").foregroundStyle(color)
        case .relic:
            Image(systemName: "sparkle").foregroundStyle(color)
        case .mission:
            Image(systemName: "scope").foregroundStyle(color)
        case .whales:
            Image(systemName: "water.waves").foregroundStyle(color)
        case .ring:
            Image(systemName: "flag.checkered").foregroundStyle(color)
        case .distress:
            Image(systemName: "sos").font(.system(size: 18, weight: .bold)).foregroundStyle(color)
        case .battle:
            Image(systemName: "burst.fill").foregroundStyle(color)
        default:
            Image(systemName: "square.dashed").foregroundStyle(color)
        }
    }

    private var color: Color {
        switch marker.kind {
        case .target: return Color(red: 1, green: 0.85, blue: 0.4)
        case .hostile: return .red
        case .station: return .white
        case .gate: return .cyan
        case .relic: return Color(red: 0.45, green: 1, blue: 0.9)
        case .loot: return .yellow
        case .mission: return .orange
        case .body: return .white
        case .whales: return Color(red: 0.4, green: 0.95, blue: 0.85)
        case .ring: return Color(red: 1, green: 0.78, blue: 0.3)
        case .distress: return Color(red: 1, green: 0.62, blue: 0.2)
        case .battle: return Color(red: 1, green: 0.42, blue: 0.3)
        }
    }
}

/// The race clock under the top bar: course, time, next ring and the medal still in reach.
struct RaceBanner: View {
    let race: RaceInfo

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "flag.checkered")
                .font(.title3)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0) {
                Text(race.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text(race.clock)
                    .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
            }
            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(width: 1, height: 38)
            VStack(alignment: .leading, spacing: 5) {
                Text(race.gate)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                ProgressView(value: min(max(race.progress, 0), 1))
                    .tint(tint)
                    .frame(width: 120)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(race.target)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(tint)
                if let best = race.best {
                    Text(best)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.black.opacity(0.45), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 1))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }

    private var tint: Color {
        switch race.tier {
        case 3: return Color(red: 1, green: 0.82, blue: 0.3)
        case 2: return Color(red: 0.82, green: 0.87, blue: 0.95)
        case 1: return Color(red: 0.9, green: 0.58, blue: 0.32)
        default: return Color(red: 1, green: 0.4, blue: 0.35)
        }
    }
}
