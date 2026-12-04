import SwiftUI

/// Everything drawn over the 3D view.
struct GameHUD: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState

    var body: some View {
        ZStack {
            if !hud.loaded {
                LoadingView(text: hud.loadingText)
            } else {
                switch hud.overlay {
                case .title:
                    TitleView(game: game, hud: hud)
                case .map:
                    MapScreen(game: game, hud: hud)
                case .journal:
                    JournalView(game: game, hud: hud)
                case .pause:
                    PauseView(game: game, hud: hud)
                case .settings:
                    SettingsView(game: game, hud: hud)
                case .none:
                    if !ShotMode.isActive || ShotMode.index == 4 || ShotMode.index == 6 {
                        PlayHUD(game: game, hud: hud)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: hud.overlay)
    }
}

struct LoadingView: View {
    let text: String
    @State private var spin = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.12, blue: 0.2), Color(red: 0.1, green: 0.3, blue: 0.4)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "light.beacon.max")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(.yellow.opacity(0.9))
                    .rotationEffect(.degrees(spin ? 8 : -8))
                    .animation(.easeInOut(duration: 1.2).repeatForever(), value: spin)
                Text("Archipel")
                    .font(.system(size: 52, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.7))
                ProgressView().tint(.white)
            }
        }
        .onAppear { spin = true }
    }
}

struct TitleView: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer()
                Text("Archipel")
                    .font(.system(size: 96, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 12)
                Text("Rallume les sept phares de l'archipel")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 6)
                Spacer()
                VStack(spacing: 12) {
                    if hud.hasSave {
                        TitleButton(title: "Continuer", symbol: "play.fill") { game.continueGame() }
                        TitleButton(title: "Nouvelle partie", symbol: "sparkles", secondary: true) { game.newGame() }
                    } else {
                        TitleButton(title: "Commencer l'aventure", symbol: "play.fill") { game.newGame() }
                    }
                    TitleButton(title: "Paramètres", symbol: "gearshape.fill", secondary: true) {
                        hud.settingsReturn = .title
                        hud.overlay = .settings
                    }
                }
                .padding(.bottom, 70)
            }
        }
    }
}

struct TitleButton: View {
    var title: String
    var symbol: String
    var secondary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 300, height: 54)
        }
        .buttonStyle(.plain)
        .foregroundStyle(secondary ? .white : .black)
        .background(secondary ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.white.opacity(0.92)), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.4), lineWidth: 1))
    }
}

// MARK: - In-game HUD

struct PlayHUD: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState
    @ObservedObject var settings = SettingsStore.shared

    var body: some View {
        let cfg = settings.value
        ZStack {
            if !hud.hideHUD {
                // Touch controls.
                HStack(spacing: 0) {
                    VirtualJoystick(input: game.input, radius: CGFloat(66 * cfg.joystickSize))
                        .frame(maxWidth: .infinity)
                    LookPad(input: game.input)
                        .frame(maxWidth: .infinity)
                }
                .ignoresSafeArea()

                VStack {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            Counters(hud: hud)
                            if cfg.showFPS {
                                Text("\(hud.fps) i/s")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(.black.opacity(0.35), in: Capsule())
                                    .foregroundStyle(hud.fps >= 55 ? .green : (hud.fps >= 28 ? .yellow : .red))
                            }
                        }
                        Spacer()
                        if cfg.showCompass {
                            Compass(heading: hud.heading, markers: hud.markers)
                        }
                        Spacer()
                        TopButtons(hud: hud)
                    }
                    .scaleEffect(CGFloat(cfg.hudScale), anchor: .top)
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
                    if let toast = hud.toast {
                        ToastView(toast: toast)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .id(toast.id)
                    }
                    Spacer()
                    if let dialog = hud.dialog {
                        DialogView(line: dialog, scale: CGFloat(cfg.dialogSize))
                            .transition(.opacity)
                            .padding(.bottom, 8)
                    }
                    if let prompt = hud.prompt, cfg.showPrompts || hud.dialog == nil {
                        Button {
                            game.input.press("interact")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { game.input.release("interact") }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "hand.tap.fill")
                                Text(prompt)
                            }
                            .font(.headline)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .padding(.bottom, 26)
                    }
                }
                .animation(.spring(duration: 0.35), value: hud.toast)
                .animation(.easeInOut, value: hud.prompt)

                HStack {
                    Spacer()
                    StaminaWheel(value: hud.stamina, exhausted: hud.exhausted)
                        .opacity(hud.staminaVisible ? 1 : 0)
                        .animation(.easeInOut(duration: 0.4), value: hud.staminaVisible)
                        .offset(x: 70, y: -40)
                    Spacer()
                }

                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        Spacer()
                        ActionButtons(game: game, mode: hud.mode)
                    }
                    .padding(.trailing, 30)
                    .padding(.bottom, 34)
                }
            } else {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { hud.hideHUD = false }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Afficher l'interface")
                LookPad(input: game.input).ignoresSafeArea()
            }

            if let title = hud.regionTitle, cfg.showRegionTitles {
                VStack(spacing: 6) {
                    Rectangle().fill(.white.opacity(0.6)).frame(width: 220, height: 1)
                    Text(title)
                        .font(.system(size: 40, weight: .light, design: .serif))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 8)
                    Rectangle().fill(.white.opacity(0.6)).frame(width: 220, height: 1)
                }
                .offset(y: -120)
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: hud.regionTitle)
    }
}

struct Counters: View {
    @ObservedObject var hud: HUDState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            counter("light.beacon.max.fill", "\(hud.lit)/7", .yellow)
            counter("star.fill", "\(hud.shards)", .cyan)
            counter("sparkle", "\(hud.shrines)/12", .mint)
            counter("clock", hud.clock, .white)
        }
        .padding(12)
        .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))
        .frame(width: 130, alignment: .leading)
    }

    private func counter(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 20)
            Text(text).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
        }
    }
}

struct TopButtons: View {
    @ObservedObject var hud: HUDState

    var body: some View {
        HStack(spacing: 12) {
            round("map.fill") { hud.overlay = .map; hud.mapVersion += 1 }
            round("book.closed.fill") { hud.overlay = .journal }
            round("pause.fill") { hud.overlay = .pause }
        }
    }

    private func round(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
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
    private let width: CGFloat = 520

    /// Distance in kilometres with the player's decimal separator ("1,5 km" in French).
    static func kilometres(_ metres: Float) -> String {
        Double(metres / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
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
                    if m.distance < 3000 {
                        Text(m.distance < 1000 ? "\(Int(m.distance)) m" : Self.kilometres(m.distance))
                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .offset(x: CGFloat(m.angle) * (width - 30) / 2.8, y: 34)
            }
            Rectangle().fill(.white).frame(width: 2, height: 16).offset(y: -14)
        }
        .frame(width: width, height: 70, alignment: .top)
        .allowsHitTesting(false)
    }
}

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: toast.symbol)
                .font(.system(size: 26))
                .foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(.headline).foregroundStyle(.white)
                if let s = toast.subtitle {
                    Text(s.frenchSpacing).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}

struct DialogView: View {
    let line: DialogLine
    var scale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(line.speaker).font(.system(size: 15 * scale, weight: .bold)).foregroundStyle(.orange)
            Text(line.text.frenchSpacing).font(.system(size: 17 * scale)).foregroundStyle(.white)
        }
        .padding(18)
        .frame(maxWidth: 620 * scale, alignment: .leading)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.2), lineWidth: 1))
        .allowsHitTesting(false)
    }
}

struct StaminaWheel: View {
    var value: Float
    var exhausted: Bool

    var body: some View {
        ZStack {
            Circle().stroke(.black.opacity(0.35), lineWidth: 8)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, value))))
                .stroke(exhausted ? Color.red : (value < 0.25 ? Color.orange : Color.green),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 46, height: 46)
        .allowsHitTesting(false)
    }
}

struct ActionButtons: View {
    let game: ArchipelGame
    var mode: MoveMode

    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            ActionButton(input: game.input, action: "run", symbol: mode == .boat ? "wind" : "hare.fill",
                         label: mode == .boat ? "Voile" : (mode == .swim ? "Crawl" : "Course"), size: 66)
            VStack(spacing: 14) {
                ActionButton(input: game.input, action: "jump", symbol: jumpSymbol, label: jumpLabel, size: 84, tint: .yellow)
            }
        }
    }

    private var jumpSymbol: String {
        switch mode {
        case .air: return "paperplane.fill"
        case .glide: return "arrow.down.to.line"
        case .climb: return "arrow.up.to.line"
        default: return "arrow.up"
        }
    }

    private var jumpLabel: String {
        switch mode {
        case .air: return "Planer"
        case .glide: return "Lâcher"
        case .climb: return "Bond"
        default: return "Saut"
        }
    }
}

// MARK: - Menus

struct PauseView: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState
    @State private var timeOfDay: Double = 0.3
    @State private var weather = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Pause").font(.system(size: 44, weight: .light, design: .serif))
                    menuButton("Reprendre", "play.fill") { hud.overlay = .none }
                    menuButton("Carte", "map.fill") { hud.overlay = .map; hud.mapVersion += 1 }
                    menuButton("Journal et bestiaire", "book.closed.fill") { hud.overlay = .journal }
                    menuButton("Paramètres", "gearshape.fill") { hud.settingsReturn = .pause; hud.overlay = .settings }
                    menuButton("Mode photo", "camera.fill") { hud.hideHUD = true; hud.overlay = .none }
                    menuButton("Écran titre", "house.fill") {
                        game.storeSave()
                        hud.hasSave = true
                        hud.overlay = .title
                    }
                }
                .frame(width: 300)
                Form {
                    Section {
                        VStack(alignment: .leading) {
                            Text("Heure : \(String(format: "%02dh", Int(timeOfDay * 24)))")
                            Slider(value: $timeOfDay, in: 0...0.999)
                                .onChange(of: timeOfDay) { _, v in game.renderer?.env.timeOfDay = Float(v) }
                        }
                        Picker("Météo", selection: $weather) {
                            Text("Auto").tag(0)
                            Text("Clair").tag(1)
                            Text("Nuageux").tag(2)
                            Text("Pluie").tag(3)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: weather) { _, w in game.setWeather(w) }
                    } header: {
                        Text("Monde (mode photo)")
                    } footer: {
                        Text("Choisis l'heure et le temps, puis passe en mode photo. Touche deux fois l'écran pour revenir.")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                .frame(width: 460, height: 330)
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        }
        .onAppear {
            timeOfDay = Double(game.renderer?.env.timeOfDay ?? 0.3)
            weather = game.autoWeather ? 0 : weather
        }
    }

    private func menuButton(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .frame(height: 50)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

extension ArchipelGame {
    func setWeather(_ w: Int) {
        guard let r = renderer else { return }
        autoWeather = w == 0
        switch w {
        case 1: r.env.cloudCover = 0.15; r.env.rain = 0
        case 2: r.env.cloudCover = 0.75; r.env.rain = 0
        case 3: r.env.cloudCover = 0.88; r.env.rain = 0.9
        default: break
        }
    }
}

struct JournalView: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState
    @State private var tab = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Text("Journal d'exploration").font(.system(size: 34, weight: .light, design: .serif))
                    Spacer()
                    Button("Fermer le journal", systemImage: "xmark") { hud.overlay = .none }
                        .labelStyle(.iconOnly)
                        .font(.title2.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .buttonStyle(.plain)
                }
                Picker("Rubrique du journal", selection: $tab) {
                    Text("Objectifs").tag(0)
                    Text("Carnet").tag(1)
                    Text("Bestiaire").tag(4)
                    Text("Planeur").tag(2)
                    Text("Statistiques").tag(3)
                }
                .pickerStyle(.segmented)
                ScrollView {
                    switch tab {
                    case 0: objectives
                    case 1: notebook
                    case 2: gliders
                    case 4: bestiary
                    default: stats
                    }
                }
            }
            .padding(28)
            .frame(width: 760, height: 620)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        }
    }

    private var objectives: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rallumer les sept phares").font(.title3.weight(.semibold))
            if let lm = game.landmarks {
                ForEach(lm.lighthouses, id: \.id) { lh in
                    let lit = game.save.lit.contains(lh.id)
                    HStack {
                        Image(systemName: lit ? "light.beacon.max.fill" : "light.beacon.min")
                            .foregroundStyle(lit ? .yellow : .gray)
                        Text(lh.name)
                        Spacer()
                        Text(lit ? "Allumé" : "Éteint").foregroundStyle(lit ? .yellow : .secondary)
                    }
                }
                Divider().padding(.vertical, 6)
                row("star.fill", "Éclats d'étoile", "\(game.save.shards.count) / \(lm.shards.count)", .cyan)
                row("sparkle", "Sanctuaires éveillés", "\(game.save.shrines.count) / \(lm.shrines.count)", .mint)
                row("shippingbox.fill", "Coffres ouverts", "\(game.save.chests.count) / \(lm.ruins.count)", .orange)
                row("house.fill", "Villages découverts", "\(game.save.discoveredVillages.count) / \(lm.villages.count)", .orange)
                Text("Astuce : chaque groupe de 5 éclats et chaque sanctuaire augmentent ton endurance.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bestiary: some View {
        let seen = Set(game.save.bestiary ?? [])
        let found = Bestiary.entries.filter { seen.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Espèces observées").font(.title3.weight(.semibold))
                Spacer()
                Text("\(found) / \(Bestiary.entries.count)").font(.title3.monospacedDigit()).foregroundStyle(.mint)
            }
            ProgressView(value: Double(found), total: Double(max(Bestiary.entries.count, 1))).tint(.mint)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(Bestiary.entries) { e in
                    let known = seen.contains(e.id)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: known ? e.symbol : "questionmark")
                                .font(.title3)
                                .foregroundStyle(known ? .mint : .secondary)
                                .frame(width: 30)
                            Text(known ? e.name : "Espèce inconnue")
                                .font(.headline)
                                .foregroundStyle(known ? .white : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Text(e.hint).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
                    .accessibilityElement(children: .combine)
                    .background(Color.white.opacity(known ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            Text("Approche-toi d'un animal pour l'ajouter au bestiaire. Les indices disent où chercher.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notebook: some View {
        VStack(alignment: .leading, spacing: 18) {
            if game.save.lore.isEmpty {
                Text("Aucune page trouvée. Les coffres des ruines cachent les pages du carnet du dernier gardien.")
                    .foregroundStyle(.secondary)
            }
            ForEach(game.save.lore.sorted(), id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    Text(Lore.pages[i].title).font(.headline).foregroundStyle(.orange)
                    Text(Lore.pages[i].text.frenchSpacing).font(.body)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var gliders: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Toiles de planeur").font(.title3.weight(.semibold))
            ForEach(Array(Lore.gliderColors.enumerated()), id: \.offset) { i, g in
                let owned = game.save.gliderColors.contains(i)
                Button {
                    game.selectGlider(i)
                    hud.mapVersion += 1
                } label: {
                    HStack {
                        Circle().fill(Color(hex: g.color)).frame(width: 26, height: 26)
                        Text(owned ? g.name : "???")
                        Spacer()
                        if game.save.gliderColor == i { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                    .padding(12)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(!owned)
                .opacity(owned ? 1 : 0.5)
            }
        }
        .id(hud.mapVersion)
    }

    private var stats: some View {
        let s = game.save
        let p = game.playerStats
        return VStack(alignment: .leading, spacing: 10) {
            row("figure.walk", "Distance à pied", km(p.walked), .white)
            row("paperplane.fill", "Distance en planeur", km(p.glided), .white)
            row("figure.pool.swim", "Distance à la nage", km(p.swum), .white)
            row("sailboat.fill", "Distance en barque", km(s.distanceSailed), .white)
            row("clock.fill", "Temps de jeu", String(format: "%dh%02d", Int(s.playTime) / 3600, Int(s.playTime) / 60 % 60), .white)
            row("map.fill", "Archipel exploré", String(format: "%.0f %%", game.fog.exploredFraction * 100), .white)
        }
    }

    private func km(_ m: Float) -> String {
        m < 1000 ? "\(Int(m)) m" : Double(m / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }

    private func row(_ symbol: String, _ title: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 26)
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

extension ArchipelGame {
    var playerStats: (walked: Float, glided: Float, swum: Float) {
        guard let p = player else { return (0, 0, 0) }
        return (p.distanceWalked, p.distanceGlided, p.distanceSwum)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
