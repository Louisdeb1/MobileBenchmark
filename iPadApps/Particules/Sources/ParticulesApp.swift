import MetalKit
import SwiftUI

@main
struct ParticulesApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @State private var settings = SimulationSettings()
    @State private var showPanel = true
    @State private var showHint = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ParticleCanvas(settings: settings)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    if showPanel {
                        ControlPanel(settings: settings) {
                            withAnimation(.spring(duration: 0.35)) { showPanel = false }
                        }
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    } else {
                        Button {
                            withAnimation(.spring(duration: 0.35)) { showPanel = true }
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.title2)
                                .frame(width: 52, height: 52)
                        }
                        .buttonStyle(.plain)
                        .background(.ultraThinMaterial, in: Circle())
                    }
                    Spacer(minLength: 0)
                    HUDView(settings: settings)
                }
                Spacer(minLength: 0)
                if showHint {
                    Text("Posez un ou plusieurs doigts sur l'écran. Avec l'Apple Pencil, la pression compte.")
                        .font(.callout)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.opacity)
                }
            }
            .padding(20)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            try? await Task.sleep(for: .seconds(7))
            withAnimation(.easeOut(duration: 0.8)) { showHint = false }
        }
    }
}

struct ParticleCanvas: UIViewRepresentable {
    let settings: SimulationSettings

    final class Coordinator {
        var renderer: ParticleRenderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ParticleMTKView {
        let view = ParticleMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.backgroundColor = .black
        if let renderer = ParticleRenderer(view: view, settings: settings) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateUIView(_ uiView: ParticleMTKView, context: Context) {}
}

struct HUDView: View {
    let settings: SimulationSettings

    var body: some View {
        HStack(spacing: 10) {
            Text("\(Int(settings.fps.rounded())) fps")
                .foregroundStyle(fpsColor)
            Text("·").foregroundStyle(.secondary)
            Text("\(SimulationSettings.countLabel(settings.particleCount)) particules")
        }
        .font(.callout.monospacedDigit().weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var fpsColor: Color {
        if settings.fps >= 100 { return .green }
        if settings.fps >= 55 { return .yellow }
        return .orange
    }
}
