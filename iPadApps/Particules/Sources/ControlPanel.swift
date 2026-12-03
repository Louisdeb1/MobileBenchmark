import SwiftUI

struct ControlPanel: View {
    @Bindable var settings: SimulationSettings
    var onHide: () -> Void

    private let twoColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.4)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    toolSection
                    shapeSection
                    paletteSection
                    simulationSection
                    displaySection
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
            Divider().opacity(0.4)
            footer
        }
        .frame(width: 320)
        .frame(maxHeight: 760)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.08))
        )
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Particules").font(.title2.bold())
                Text("Bac à sable GPU").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onHide) {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
    }

    private var toolSection: some View {
        section("Outil du doigt") {
            LazyVGrid(columns: twoColumns, spacing: 8) {
                ForEach(Tool.allCases) { tool in
                    choiceButton(title: tool.label, symbol: tool.symbol, selected: settings.tool == tool) {
                        settings.tool = tool
                    }
                }
            }
            labeledSlider("Force", value: $settings.strength, range: 0.1...3, format: "%.1f×")
        }
    }

    private var shapeSection: some View {
        section("Forme de départ") {
            LazyVGrid(columns: twoColumns, spacing: 8) {
                ForEach(StartShape.allCases) { shape in
                    choiceButton(title: shape.label, symbol: shape.symbol, selected: settings.shape == shape) {
                        settings.shape = shape
                        settings.restart()
                    }
                }
            }
            Picker("Nombre", selection: $settings.particleCount) {
                ForEach(SimulationSettings.countOptions, id: \.self) { count in
                    Text(SimulationSettings.countLabel(count)).tag(count)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var paletteSection: some View {
        section("Couleurs") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                ForEach(Palette.allCases) { palette in
                    Button {
                        settings.palette = palette
                    } label: {
                        VStack(spacing: 6) {
                            Capsule()
                                .fill(gradient(for: palette))
                                .frame(height: 18)
                            Text(palette.label).font(.caption)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(settings.palette == palette ? Color.white.opacity(0.18) : Color.white.opacity(0.05))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var simulationSection: some View {
        section("Physique") {
            Toggle(isOn: $settings.gravityEnabled) {
                Label("Gravité (inclinez l'iPad)", systemImage: "iphone.gen3.radiowaves.left.and.right")
            }
            labeledSlider("Friction", value: $settings.damping, range: 0...3, format: "%.2f")
            Picker("Bords", selection: $settings.edgeMode) {
                ForEach(EdgeMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var displaySection: some View {
        section("Rendu") {
            Toggle(isOn: $settings.trails) {
                Label("Traînées lumineuses", systemImage: "wand.and.rays")
            }
            if settings.trails {
                labeledSlider("Longueur des traînées", value: $settings.trailLength, range: 0...1, format: "%.2f")
            }
            labeledSlider("Taille des points", value: $settings.pointSize, range: 1...4, format: "%.1f px")
            labeledSlider("Luminosité", value: $settings.brightness, range: 0.2...3, format: "%.1f×")
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                settings.paused.toggle()
            } label: {
                Label(settings.paused ? "Reprendre" : "Pause",
                      systemImage: settings.paused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                settings.restart()
            } label: {
                Label("Recommencer", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .padding(14)
    }

    // MARK: Building blocks

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func choiceButton(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 20)
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.07))
            )
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Slider(value: value, in: range)
        }
    }

    private func gradient(for palette: Palette) -> LinearGradient {
        if palette.isRainbow {
            return LinearGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple],
                                  startPoint: .leading, endPoint: .trailing)
        }
        let c = palette.colors
        return LinearGradient(colors: [color(c.0), color(c.1), color(c.2)], startPoint: .leading, endPoint: .trailing)
    }

    private func color(_ v: SIMD4<Float>) -> Color {
        Color(.sRGBLinear, red: Double(v.x), green: Double(v.y), blue: Double(v.z), opacity: 1)
    }
}
