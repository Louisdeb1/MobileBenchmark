import MetalKit
import SwiftUI

@main
struct PrismeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @State private var game = PrismeGame()
    @ObservedObject private var settings = PrismeSettings.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            GameView(game: game, renderScale: settings.renderScale, fps: settings.fps)
                .ignoresSafeArea()
            PrismeRootHUD(game: game, hud: game.hud)
        }
        .background(Color.black)
        .onAppear {
            configureInput()
            game.audio.musicVolume = Float(settings.music)
            game.audio.effectsVolume = Float(settings.effects)
            game.audio.start()
        }
        .onChange(of: phase) { _, newPhase in
            switch newPhase {
            case .background, .inactive:
                game.pause()
                game.audio.pause()
            case .active:
                game.audio.resume()
            @unknown default:
                break
            }
        }
    }

    private func configureInput() {
        game.input.keyBindings = [
            "aimUp": [.keyI],
            "aimDown": [.keyK],
            "aimLeft": [.keyJ],
            "aimRight": [.keyL],
            "bomb": [.spacebar],
            "pause": [.escape, .keyP],
        ]
        game.input.padBindings = [
            "bomb": ["lb", "lt", "rb", "rt"],
            "pause": ["menu"],
        ]
    }
}

/// Metal view driving the game loop.
struct GameView: UIViewRepresentable {
    let game: PrismeGame
    let renderScale: Double
    let fps: Int

    final class Coordinator: NSObject, MTKViewDelegate {
        let game: PrismeGame
        init(game: PrismeGame) { self.game = game }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) { game.frame(view: view) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(game: game) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.depthStencilPixelFormat = .invalid
        view.framebufferOnly = true
        view.preferredFramesPerSecond = fps
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.contentScaleFactor = scale
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        if abs(view.contentScaleFactor - scale) > 0.01 { view.contentScaleFactor = scale }
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
    }

    /// Native iPad scale is 2; the resolution setting lowers it for speed.
    private var scale: CGFloat { CGFloat(2.0 * min(max(renderScale, 0.5), 1.0)) }
}
