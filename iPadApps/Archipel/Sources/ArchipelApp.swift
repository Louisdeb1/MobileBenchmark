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
    @AppStorage("quality") private var quality = 1
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            GameView(game: game, quality: quality)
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
        .onChange(of: quality) { _, q in game.applyQuality(q) }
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
    let quality: Int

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
        view.preferredFramesPerSecond = 60
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.contentScaleFactor = Self.scale(for: quality)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let s = Self.scale(for: quality)
        if abs(view.contentScaleFactor - s) > 0.01 { view.contentScaleFactor = s }
    }

    static func scale(for quality: Int) -> CGFloat {
        switch quality {
        case 0: return 1.2
        case 2: return 2.0
        default: return 1.6
        }
    }
}

extension ArchipelGame {
    func applyQuality(_ q: Int) {
        guard let r = renderer else { return }
        switch q {
        case 0:
            r.grass.bladesPerSide = 120
            r.props.distanceScale = 0.7
            r.shadowsEnabled = true
        case 2:
            r.grass.bladesPerSide = 220
            r.props.distanceScale = 1.25
        default:
            r.grass.bladesPerSide = 190
            r.props.distanceScale = 1
        }
    }
}
