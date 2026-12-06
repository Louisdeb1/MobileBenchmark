import SwiftUI

struct LoadingView: View {
    let text: String
    @State private var spin = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.02, blue: 0.06), Color(red: 0.1, green: 0.07, blue: 0.2)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "sparkle")
                    .font(.system(size: 50, weight: .light))
                    .foregroundStyle(Color(red: 0.45, green: 1, blue: 0.9))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 6).repeatForever(autoreverses: false), value: spin)
                Text("Astral")
                    .font(.system(size: 52, weight: .ultraLight, design: .serif))
                    .tracking(6)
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
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @State private var confirmNew = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer()
                Text("Astral")
                    .font(.system(size: 104, weight: .ultraLight, design: .serif))
                    .tracking(14)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 12)
                Text("Six systèmes, cinq épaves, une porte scellée. Et au bout, l'Œil.".frenchSpacing)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 6)
                Spacer()
                VStack(spacing: 12) {
                    if hud.hasSave {
                        TitleButton(title: "Reprendre le vol", symbol: "play.fill") { game.continueGame() }
                        TitleButton(title: "Nouvelle partie", symbol: "sparkles", secondary: true) { confirmNew = true }
                    } else {
                        TitleButton(title: "Décoller", symbol: "play.fill") { game.newGame() }
                    }
                }
                .padding(.bottom, 70)
            }
        }
        .confirmationDialog("Recommencer depuis Port-Aube ?", isPresented: $confirmNew, titleVisibility: .visible) {
            Button("Nouvelle partie", role: .destructive) { game.newGame() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("La partie en cours sera remplacée.")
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
        .overlay { Capsule().stroke(.white.opacity(0.4), lineWidth: 1) }
    }
}

/// Pause menu: settings and a reminder of the controls.
struct PauseView: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @ObservedObject private var settings = AstralSettings.shared
    @State private var confirmErase = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Pause")
                        .font(.system(size: 44, weight: .light, design: .serif))
                    TitleButton(title: "Reprendre", symbol: "play.fill") { hud.overlay = .none }
                    TitleButton(title: "Retour au titre", symbol: "house.fill", secondary: true) { game.returnToTitle() }
                    TitleButton(title: "Effacer la partie", symbol: "trash", secondary: true) { confirmErase = true }
                    Spacer()
                    guide
                }
                .frame(width: 330)
                Form {
                    Section("Pilotage") {
                        Toggle("Inverser le tangage", isOn: $settings.invertPitch)
                        Toggle("Aide à la visée", isOn: $settings.aimAssist)
                        LabeledContent("Sensibilité de la caméra") {
                            Slider(value: $settings.lookSensitivity, in: 0.4...2.2)
                                .frame(width: 200)
                        }
                    }
                    Section("Image") {
                        Picker("Résolution", selection: $settings.renderScale) {
                            Text("Économie").tag(0.7)
                            Text("Équilibre").tag(0.85)
                            Text("Netteté").tag(1.0)
                        }
                        Picker("Images par seconde", selection: $settings.fps) {
                            Text("30").tag(30)
                            Text("60").tag(60)
                            Text("120").tag(120)
                        }
                        LabeledContent("Halo lumineux") {
                            Slider(value: $settings.bloom, in: 0...1.5)
                                .frame(width: 200)
                        }
                        Toggle("Reflets d'objectif", isOn: $settings.lensFlare)
                        Toggle("Poussière spatiale", isOn: $settings.spaceDust)
                        Toggle("Afficher les images par seconde", isOn: $settings.showFPS)
                    }
                    Section("Son") {
                        LabeledContent("Musique") {
                            Slider(value: $settings.music, in: 0...1)
                                .frame(width: 200)
                        }
                        LabeledContent("Effets") {
                            Slider(value: $settings.effects, in: 0...1)
                                .frame(width: 200)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 520)
            }
            .padding(30)
            .frame(maxWidth: 940, maxHeight: 680)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Effacer la partie ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { game.eraseSave() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Crédits, fret, améliorations et fragments seront perdus.")
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Commandes")
                .font(.headline)
            ForEach(Self.tips, id: \.self) { tip in
                Text("· \(tip.frenchSpacing)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static let tips = [
        "Écran : joystick à gauche pour diriger, glisser à droite pour regarder autour.",
        "Clavier : ZQSD ou flèches, R/F poussée, A/E roulis, espace tir, Maj boost.",
        "C : croisière. T : pilote automatique. Entrée : amarrage et scan. M : carte.",
        "Manette : stick gauche, gâchettes pour tirer et booster, Y croisière, A action.",
        "La croisière ne s'enclenche pas près d'une planète, d'une station ou de pirates.",
    ]
}

struct DeathView: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @State private var ready = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 18) {
                Text("\(hud.shipName) détruit")
                    .font(.system(size: 54, weight: .light, design: .serif))
                Text(hud.deathText)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: 620)
                TitleButton(title: "Reprendre à la station", symbol: "arrow.uturn.backward") { game.respawn() }
                    .opacity(ready ? 1 : 0)
                    .disabled(!ready)
            }
            .foregroundStyle(.white)
        }
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { ready = true }
        }
    }
}

struct JumpView: View {
    let target: String
    @State private var shown = false

    var body: some View {
        VStack(spacing: 8) {
            Text("SAUT EN COURS")
                .font(.caption.weight(.bold))
                .tracking(4)
            Text(target)
                .font(.system(size: 48, weight: .ultraLight, design: .serif))
                .tracking(6)
        }
        .foregroundStyle(.white)
        .shadow(color: Color(red: 0.3, green: 0.6, blue: 1), radius: 14)
        .opacity(shown ? 1 : 0)
        .scaleEffect(shown ? 1 : 0.9)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { shown = true }
        }
    }
}

struct EndingView: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                Text("La Vigie")
                    .font(.system(size: 64, weight: .ultraLight, design: .serif))
                    .tracking(8)
                Text(Galaxy.endingText.frenchSpacing)
                    .font(.system(.title3, design: .serif))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 660)
                    .foregroundStyle(.white.opacity(0.9))
                Text(hud.summary)
                    .font(.callout.monospacedDigit())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 14) {
                    TitleButton(title: "Continuer à explorer", symbol: "sparkles") { game.undock() }
                    TitleButton(title: "Menu principal", symbol: "house.fill", secondary: true) { game.returnToTitle() }
                }
            }
            .foregroundStyle(.white)
            .padding(30)
        }
    }
}
