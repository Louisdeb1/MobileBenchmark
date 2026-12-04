import SwiftUI

@main
struct TraceApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct RootView: View {
    @StateObject private var progress = TraceProgress()
    @State private var audio = TraceAudio()
    @State private var playing: Int?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color(red: 0.15, green: 0.17, blue: 0.21).ignoresSafeArea()
            if let index = playing {
                GameScreen(index: index, audio: audio, progress: progress, playing: $playing)
                    .id(index)
                    .transition(.opacity)
            } else {
                LevelSelectView(progress: progress) { playing = $0 }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: playing)
        .onAppear {
            audio.enabled = progress.sound
            audio.start()
            if TraceVerify.isActive {
                TraceVerify.run(audio: audio, progress: progress)
            } else if ShotMode.isActive {
                ShotMode.reset()
                playing = ShotMode.sheet
                if ShotMode.sheet == nil { ShotMode.markReady(after: 1.5) }
            }
        }
        .onChange(of: progress.sound) { _, on in audio.enabled = on }
        .onChange(of: phase) { _, newPhase in
            switch newPhase {
            case .background: audio.pause()
            case .active: audio.resume()
            default: break
            }
        }
    }
}
