import MetalKit
import SwiftUI

@main
struct AstralApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @State private var game = AstralGame()
    @ObservedObject private var settings = AstralSettings.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            GameView(game: game, renderScale: settings.renderScale, fps: settings.fps)
                .ignoresSafeArea()
            AstralRootHUD(game: game, hud: game.hud)
        }
        .background(Color.black)
        .onAppear {
            configureInput()
            game.load()
        }
        .onChange(of: phase) { _, newPhase in
            switch newPhase {
            case .background, .inactive:
                game.storeSave()
                game.audio.pause()
                if game.hud.overlay == .none && !ShotMode.isActive && game.dockingStation == nil { game.hud.overlay = .pause }
            case .active:
                game.audio.resume()
            @unknown default:
                break
            }
        }
    }

    private func configureInput() {
        game.input.keyBindings = [
            "fire": [.spacebar],
            "boost": [.leftShift, .rightShift],
            "throttleUp": [.keyR],
            "throttleDown": [.keyF],
            "rollLeft": [.keyQ],
            "rollRight": [.keyE],
            "cruise": [.keyC],
            "interact": [.returnOrEnter, .keyG],
            "autopilot": [.keyT],
            "map": [.keyM, .tab],
            "pause": [.escape, .keyP],
            "missile": [.keyX],
        ]
        game.input.padBindings = [
            "fire": ["rt"],
            "boost": ["lt"],
            "throttleUp": ["rb"],
            "throttleDown": ["lb"],
            "rollLeft": ["left"],
            "rollRight": ["right"],
            "cruise": ["y"],
            "interact": ["a"],
            "autopilot": ["x"],
            "map": ["b"],
            "pause": ["menu"],
            "missile": ["r3"],
        ]
    }
}

/// Metal view driving the game loop.
struct GameView: UIViewRepresentable {
    let game: AstralGame
    let renderScale: Double
    let fps: Int

    final class Coordinator: NSObject, MTKViewDelegate {
        let game: AstralGame
        init(game: AstralGame) { self.game = game }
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
