import SwiftUI

struct LoadingView: View {
    let text: String
    @State private var glow = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.12), Color(red: 0.2, green: 0.24, blue: 0.28)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(.orange)
                    .opacity(glow ? 1 : 0.55)
                    .animation(.easeInOut(duration: 1.1).repeatForever(), value: glow)
                Text("Refuge")
                    .font(.system(size: 52, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.7))
                ProgressView().tint(.white)
            }
        }
        .onAppear { glow = true }
    }
}

struct TitleView: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState
    @State private var confirmNew = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer()
                Text("Refuge")
                    .font(.system(size: 96, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 12)
                Text("Échoué sur une côte sauvage. Trois tours de signal attendent leur feu.")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 6)
                Spacer()
                VStack(spacing: 12) {
                    if hud.hasSave {
                        TitleButton(title: "Continuer", symbol: "play.fill") { game.continueGame() }
                        TitleButton(title: "Nouvelle partie", symbol: "sparkles", secondary: true) { confirmNew = true }
                    } else {
                        TitleButton(title: "Débarquer", symbol: "play.fill") { game.newGame() }
                    }
                }
                .padding(.bottom, 70)
            }
        }
        .confirmationDialog("Recommencer depuis l'épave ?", isPresented: $confirmNew, titleVisibility: .visible) {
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
        .overlay(Capsule().stroke(.white.opacity(0.4), lineWidth: 1))
    }
}

/// Pause menu with the survival guide and the settings.
struct PauseView: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState
    @ObservedObject var settings = RefugeSettings.shared
    @State private var confirmErase = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Pause")
                        .font(.system(size: 44, weight: .light, design: .serif))
                    TitleButton(title: "Reprendre", symbol: "play.fill") { game.closeOverlay() }
                    TitleButton(title: "Retour au titre", symbol: "house.fill", secondary: true) {
                        game.storeSave()
                        hud.overlay = .title
                    }
                    TitleButton(title: "Effacer la partie", symbol: "trash", secondary: true) { confirmErase = true }
                    Spacer()
                    guide
                }
                .frame(width: 330)
                Form {
                    Section("Commandes") {
                        LabeledContent("Sensibilité") {
                            Slider(value: $settings.sensitivity, in: 0.4...2.2)
                                .frame(width: 220)
                        }
                        Toggle("Inverser l'axe vertical", isOn: $settings.invertY)
                        Toggle("Caméra qui suit le marcheur", isOn: $settings.autoCamera)
                    }
                    Section("Affichage") {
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
                        Toggle("Afficher les images par seconde", isOn: $settings.showFPS)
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
                }
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 520)
            }
            .padding(30)
            .frame(maxWidth: 940, maxHeight: 660)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Effacer la partie ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { game.eraseSave() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes constructions, ton sac et tes signaux seront perdus.")
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pour tenir")
                .font(.headline)
            ForEach(Self.tips, id: \.self) { tip in
                Text("· " + tip.frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static let tips = [
        "Fibres : fougères et herbes hautes. Corde : 3 fibres.",
        "Hache de pierre : 3 bois, 2 pierres, 1 corde.",
        "Un feu de camp chauffe, cuit la viande et tient les loups à distance.",
        "Sous un toit, le froid mord moins. Un lit fixe ton point de réveil.",
        "Chaque tour de signal demande une torche et 5 bois.",
    ]
}

struct DeathView: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 18) {
                Text(hud.deathCause)
                    .font(.system(size: 54, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                Text("Jour \(hud.day)")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
                TitleButton(title: "Se relever", symbol: "arrow.counterclockwise") { game.respawn() }
                    .padding(.top, 20)
            }
        }
    }
}

struct RescueView: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "sailboat.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(.white)
                Text("Secouru")
                    .font(.system(size: 80, weight: .light, design: .serif))
                    .foregroundStyle(.white)
                Text("La chaloupe t'emmène vers le navire. Derrière toi, trois feux fument encore sur les crêtes.".frenchSpacing)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 640)
                Text(hud.summary)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.orange)
                VStack(spacing: 12) {
                    TitleButton(title: "Rester explorer la côte", symbol: "map.fill") { game.keepExploring() }
                    TitleButton(title: "Nouvelle partie", symbol: "sparkles", secondary: true) { game.newGame() }
                }
                .padding(.top, 24)
            }
        }
    }
}
