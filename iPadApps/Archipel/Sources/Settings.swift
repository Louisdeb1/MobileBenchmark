import Combine
import SwiftUI

/// Every player preference (persisted as JSON in UserDefaults).
struct GameSettings: Codable, Equatable {
    // Graphismes
    var preset = 2                 // 0 Économie, 1 Équilibrée, 2 Haute, 3 Ultra, 4 Personnalisée
    var renderScale = 0.85
    var fps = 60
    var shadows = true
    var viewDistance = 1.15
    var grassDensity = 0.8
    var godRays = 1.0
    var lensFlare = 0.7
    var bloom = 1.15
    var sharpen = 0.4
    var chromatic = true
    var grain = true
    var vignette = 0.32
    var fov = 62.0
    // Couleurs
    var colorStyle = 1             // 0 Naturel, 1 Éclatant, 2 Cinéma, 3 Pastel, 4 Personnalisé
    var saturation = 1.12
    var vibrance = 0.35
    var contrast = 1.07
    var exposure = 0.0
    var splitTone = 0.55
    // Son
    var master = 0.9
    var music = 0.8
    var ambience = 1.0
    var effects = 1.0
    var animalSounds = true
    // Commandes
    var sensitivity = 1.0
    var invertX = false
    var invertY = false
    var joystickSize = 1.0
    var autoCamera = true
    // Interface
    var showCompass = true
    var showRegionTitles = true
    var showPrompts = true
    var showFPS = false
    var hudScale = 1.0
    var dialogSize = 1.0
    // Jeu
    var dayLength = 24.0
    var autoWeather = true
    var faunaDensity = 1.0
    var infiniteStamina = false
    var bestiaryToasts = true

    static let key = "archipel.settings.v2"

    static func load() -> GameSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(GameSettings.self, from: data) else { return GameSettings() }
        return s
    }

    func store() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    static let presetNames = ["Économie", "Équilibrée", "Haute", "Ultra", "Personnalisée"]
    static let styleNames = ["Naturel", "Éclatant", "Cinéma", "Pastel", "Personnalisé"]

    mutating func applyPreset(_ p: Int) {
        preset = p
        switch p {
        case 0:
            renderScale = 0.6; fps = 30; shadows = true; viewDistance = 0.7; grassDensity = 0.35
            godRays = 0.6; lensFlare = 0.4; sharpen = 0.5
        case 1:
            renderScale = 0.75; fps = 60; shadows = true; viewDistance = 0.95; grassDensity = 0.6
            godRays = 0.9; lensFlare = 0.6; sharpen = 0.45
        case 2:
            renderScale = 0.85; fps = 60; shadows = true; viewDistance = 1.15; grassDensity = 0.8
            godRays = 1.0; lensFlare = 0.7; sharpen = 0.4
        case 3:
            renderScale = 1.0; fps = 60; shadows = true; viewDistance = 1.5; grassDensity = 1.0
            godRays = 1.2; lensFlare = 0.8; sharpen = 0.3
        default: break
        }
    }

    mutating func applyStyle(_ st: Int) {
        colorStyle = st
        switch st {
        case 0: saturation = 1.0; vibrance = 0.1; contrast = 1.02; splitTone = 0.2
        case 1: saturation = 1.12; vibrance = 0.35; contrast = 1.07; splitTone = 0.55
        case 2: saturation = 0.95; vibrance = 0.2; contrast = 1.16; splitTone = 0.95
        case 3: saturation = 0.9; vibrance = 0.45; contrast = 0.94; splitTone = 0.35
        default: break
        }
    }

    var graphics: GraphicsOptions {
        GraphicsOptions(godRays: Float(godRays), lensFlare: Float(lensFlare), bloom: Float(bloom), saturation: Float(saturation),
                        vibrance: Float(vibrance), contrast: Float(contrast), sharpen: Float(sharpen),
                        chromatic: chromatic ? 0.0012 : 0, vignette: Float(vignette), grain: grain ? 0.01 : 0,
                        splitTone: Float(splitTone))
    }
}

/// Observable holder shared by the game and the menus.
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    @Published var value = GameSettings.load() {
        didSet {
            guard value != oldValue else { return }
            value.store()
            onChange?(value)
        }
    }
    var onChange: ((GameSettings) -> Void)?
}

extension ArchipelGame {
    /// Pushes the settings into the renderer, audio, input and simulation.
    func apply(settings s: GameSettings) {
        lookSensitivity = Float(s.sensitivity)
        invertX = s.invertX
        invertY = s.invertY
        faunaDensity = Float(s.faunaDensity)
        timeScale = Float(24 / max(s.dayLength, 1))
        autoWeather = s.autoWeather
        infiniteStamina = s.infiniteStamina
        fieldOfView = Float(s.fov) * .pi / 180
        sound.master = Float(s.master)
        sound.musicVolume = Float(s.music)
        sound.musicEnabled = s.music > 0.01
        sound.ambienceVolume = Float(s.ambience)
        sound.effectsVolume = Float(s.effects)
        sound.effectsEnabled = s.effects > 0.01
        sound.animalsEnabled = s.animalSounds
        guard let r = renderer else { return }
        r.graphics = s.graphics
        r.exposureBias = pow(2, Float(s.exposure))
        r.shadowsEnabled = s.shadows
        r.props.distanceScale = Float(s.viewDistance)
        r.grass.bladesPerSide = s.grassDensity < 0.05 ? 0 : Int(70 + 170 * s.grassDensity)
    }
}

// MARK: - Settings screen

struct SettingsView: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState
    @ObservedObject var store = SettingsStore.shared
    @State private var tab = 0
    @State private var confirmReset = false
    @State private var confirmErase = false

    private let tabs: [(String, String)] = [
        ("Graphismes", "sparkles.tv"), ("Couleurs", "paintpalette.fill"), ("Son", "speaker.wave.2.fill"),
        ("Commandes", "gamecontroller.fill"), ("Interface", "rectangle.3.group"), ("Jeu", "globe.europe.africa.fill"),
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Paramètres")
                        .font(.system(.largeTitle, design: .serif, weight: .light))
                        .padding(.bottom, 14)
                    ForEach(tabs.indices, id: \.self) { i in
                        Button {
                            tab = i
                        } label: {
                            Label(tabs[i].0, systemImage: tabs[i].1)
                                .font(.title3.weight(tab == i ? .semibold : .regular))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .frame(height: 50)
                                .background(tab == i ? Color.white.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        hud.overlay = hud.settingsReturn
                    } label: {
                        Label("Retour", systemImage: "chevron.backward")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(.white.opacity(0.92), in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 270)
                .padding(28)
                Form { content }
                    .scrollContentBackground(.hidden)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    .padding(.vertical, 28)
                    .padding(.trailing, 28)
            }
            .frame(maxWidth: 1100, maxHeight: 760)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        }
        .confirmationDialog("Rétablir tous les paramètres par défaut ?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Rétablir", role: .destructive) { store.value = GameSettings() }
        }
        .confirmationDialog("Effacer définitivement la partie en cours ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Effacer la sauvegarde", role: .destructive) { game.eraseSave() }
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case 0: graphicsTab
        case 1: colorsTab
        case 2: soundTab
        case 3: controlsTab
        case 4: interfaceTab
        default: gameTab
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, format: @escaping (Double) -> String,
                        custom: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value.wrappedValue }, set: { v in
                value.wrappedValue = v
                if custom { markCustomGraphics() }
            }), in: range)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

    private func markCustomGraphics() {
        if store.value.preset != 4 { store.value.preset = 4 }
    }

    private var graphicsTab: some View {
        Group {
            Section {
                Picker("Préréglage", selection: Binding(get: { store.value.preset }, set: { store.value.applyPreset($0) })) {
                    ForEach(0..<5) { Text(GameSettings.presetNames[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Qualité")
            } footer: {
                Text("« Ultra » affiche l'archipel dans toute sa splendeur. « Économie » préserve la batterie.")
            }
            Section("Image") {
                slider("Résolution de rendu", $store.value.renderScale, 0.5...1.0, format: percent)
                Picker("Images par seconde", selection: $store.value.fps) {
                    Text("30").tag(30)
                    Text("60").tag(60)
                    Text("120 (ProMotion)").tag(120)
                }
                .pickerStyle(.segmented)
                slider("Champ de vision", $store.value.fov, 50...85, format: { "\(Int($0))°" }, custom: false)
            }
            Section("Monde") {
                Toggle("Ombres", isOn: Binding(get: { store.value.shadows }, set: { store.value.shadows = $0; markCustomGraphics() }))
                slider("Distance d'affichage", $store.value.viewDistance, 0.5...1.6, format: percent)
                slider("Densité de l'herbe", $store.value.grassDensity, 0...1, format: { $0 < 0.05 ? "Désactivée" : percent($0) })
            }
            Section("Effets de lumière") {
                slider("Rayons de soleil", $store.value.godRays, 0...1.5, format: { $0 < 0.02 ? "Désactivés" : percent($0) })
                slider("Reflets d'objectif", $store.value.lensFlare, 0...1, format: { $0 < 0.02 ? "Désactivés" : percent($0) })
                slider("Halo lumineux (bloom)", $store.value.bloom, 0...2, format: percent)
                slider("Netteté", $store.value.sharpen, 0...1, format: percent)
                Toggle("Aberration chromatique", isOn: $store.value.chromatic)
                Toggle("Grain de pellicule", isOn: $store.value.grain)
                slider("Vignettage", $store.value.vignette, 0...1, format: percent, custom: false)
            }
        }
    }

    private var colorsTab: some View {
        Group {
            Section {
                Picker("Style", selection: Binding(get: { store.value.colorStyle }, set: { store.value.applyStyle($0) })) {
                    ForEach(0..<5) { Text(GameSettings.styleNames[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Ambiance")
            } footer: {
                Text("« Éclatant » renforce les couleurs du ciel, de la mer et de la végétation.")
            }
            Section("Réglages fins") {
                colorSlider("Saturation", $store.value.saturation, 0.6...1.6)
                colorSlider("Vibrance", $store.value.vibrance, 0...1)
                colorSlider("Contraste", $store.value.contrast, 0.85...1.35)
                colorSlider("Tons chauds / froids", $store.value.splitTone, 0...1.2)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Luminosité")
                        Spacer()
                        Text("\(store.value.exposure > 0.05 ? "+" : "")\(store.value.exposure.formatted(.number.precision(.fractionLength(1)))) IL").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: $store.value.exposure, in: -1.5...1.5)
                }
            }
        }
    }

    private func colorSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value.wrappedValue }, set: { v in
                value.wrappedValue = v
                if store.value.colorStyle != 4 { store.value.colorStyle = 4 }
            }), in: range)
        }
    }

    private var soundTab: some View {
        Group {
            Section("Volumes") {
                slider("Volume général", $store.value.master, 0...1, format: percent, custom: false)
                slider("Musique", $store.value.music, 0...1, format: percent, custom: false)
                slider("Ambiance (vent, vagues, oiseaux)", $store.value.ambience, 0...1, format: percent, custom: false)
                slider("Bruitages", $store.value.effects, 0...1, format: percent, custom: false)
            }
            Section("Faune") {
                Toggle("Cris des animaux", isOn: $store.value.animalSounds)
            }
        }
    }

    private var controlsTab: some View {
        Group {
            Section("Caméra") {
                slider("Sensibilité", $store.value.sensitivity, 0.3...2.5, format: { "×" + $0.formatted(.number.precision(.fractionLength(1))) }, custom: false)
                Toggle("Inverser l'axe horizontal", isOn: $store.value.invertX)
                Toggle("Inverser l'axe vertical", isOn: $store.value.invertY)
                Toggle("Recentrage automatique", isOn: $store.value.autoCamera)
            }
            Section {
                slider("Taille du joystick", $store.value.joystickSize, 0.7...1.4, format: percent, custom: false)
            } header: {
                Text("Tactile")
            } footer: {
                Text("Clavier : ZQSD / flèches, Espace pour sauter, Maj pour courir, E pour interagir, M pour la carte. Les manettes sont reconnues automatiquement.")
            }
        }
    }

    private var interfaceTab: some View {
        Group {
            Section("Affichage") {
                Toggle("Boussole", isOn: $store.value.showCompass)
                Toggle("Noms des régions", isOn: $store.value.showRegionTitles)
                Toggle("Indications d'action", isOn: $store.value.showPrompts)
                Toggle("Compteur d'images par seconde", isOn: $store.value.showFPS)
            }
            Section("Taille") {
                slider("Taille de l'interface", $store.value.hudScale, 0.8...1.3, format: percent, custom: false)
                slider("Taille des dialogues", $store.value.dialogSize, 0.8...1.5, format: percent, custom: false)
            }
        }
    }

    private var gameTab: some View {
        Group {
            Section("Monde") {
                Picker("Durée d'une journée", selection: $store.value.dayLength) {
                    Text("12 min").tag(12.0)
                    Text("24 min").tag(24.0)
                    Text("48 min").tag(48.0)
                    Text("96 min").tag(96.0)
                }
                .pickerStyle(.segmented)
                Toggle("Météo dynamique", isOn: $store.value.autoWeather)
                slider("Densité de la faune", $store.value.faunaDensity, 0.5...1.5, format: percent, custom: false)
                Toggle("Annoncer les nouvelles espèces", isOn: $store.value.bestiaryToasts)
            }
            Section {
                Toggle("Endurance illimitée", isOn: $store.value.infiniteStamina)
            } header: {
                Text("Accessibilité")
            } footer: {
                Text("Grimpe, nage et plane sans jamais t'épuiser.")
            }
            Section("Données") {
                Button("Rétablir les paramètres par défaut") { confirmReset = true }
                Button("Effacer la sauvegarde", role: .destructive) { confirmErase = true }
            }
        }
    }
}
