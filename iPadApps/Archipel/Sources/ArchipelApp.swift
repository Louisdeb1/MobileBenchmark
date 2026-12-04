import MetalKit
import SwiftUI

@main
struct ArchipelApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @State private var game = ArchipelGame()
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            GameView(game: game, renderScale: settings.value.renderScale, fps: settings.value.fps)
                .ignoresSafeArea()
            GameHUD(game: game, hud: game.hud)
        }
        .background(Color.black)
        .onAppear {
            configureInput()
            game.load()
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background || newPhase == .inactive {
                game.storeSave()
                if game.hud.overlay == .none && !ShotMode.isActive { game.hud.overlay = .pause }
            }
        }
    }

    private func configureInput() {
        game.input.keyBindings = [
            "jump": [.spacebar],
            "run": [.leftShift, .rightShift],
            "interact": [.keyE, .returnOrEnter],
            "map": [.keyM, .tab],
            "journal": [.keyJ],
            "pause": [.escape, .keyP],
        ]
        game.input.padBindings = [
            "jump": ["a"],
            "run": ["rb", "rt", "b"],
            "interact": ["x"],
            "map": ["y"],
            "journal": ["lb"],
            "pause": ["menu"],
        ]
    }
}

/// Metal view driving the game loop.
struct GameView: UIViewRepresentable {
    let game: ArchipelGame
    let renderScale: Double
    let fps: Int

    final class Coordinator: NSObject, MTKViewDelegate {
        let game: ArchipelGame
        init(game: ArchipelGame) { self.game = game }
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

    /// Native iPad scale is 2; the render scale setting lowers it for speed.
    private var scale: CGFloat { CGFloat(2.0 * min(max(renderScale, 0.5), 1.0)) }
}
