import MetalKit
import SwiftUI

@main
struct RefugeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @State private var game = RefugeGame()
    @ObservedObject private var settings = RefugeSettings.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            GameView(game: game, renderScale: settings.renderScale, fps: settings.fps)
                .ignoresSafeArea()
            RefugeRootHUD(game: game, hud: game.hud)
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
            "use": [.keyF],
            "bag": [.keyI, .tab],
            "build": [.keyB],
            "rotate": [.keyR],
            "demolish": [.keyX],
            "next": [.keyQ],
            "pause": [.escape, .keyP],
        ]
        game.input.padBindings = [
            "jump": ["a"],
            "interact": ["x"],
            "use": ["rt", "rb"],
            "run": ["lt", "b"],
            "bag": ["y"],
            "build": ["lb"],
            "rotate": ["up"],
            "demolish": ["down"],
            "next": ["right"],
            "pause": ["menu"],
        ]
    }
}

/// Metal view driving the game loop.
struct GameView: UIViewRepresentable {
    let game: RefugeGame
    let renderScale: Double
    let fps: Int

    final class Coordinator: NSObject, MTKViewDelegate {
        let game: RefugeGame
        init(game: RefugeGame) { self.game = game }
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
