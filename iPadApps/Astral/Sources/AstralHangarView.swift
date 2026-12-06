import SwiftUI

/// Station hangar: the four hulls on blueprints, and the paint shop.
struct HangarPanel: View {
    let game: AstralGame
    let info: StationInfo
    let credits: Int

    private var livery: Livery {
        let i = info.liveries.first(where: { $0.current })?.id ?? 0
        return Livery.all.indices.contains(i) ? Livery.all[i] : Livery.all[0]
    }

    private let shipColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let paintColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Vaisseaux")
                .font(.headline)
            LazyVGrid(columns: shipColumns, spacing: 12) {
                ForEach(info.hulls) { row in
                    HullCard(row: row, livery: livery, affordable: row.price <= credits) { game.buyHull(row.model) }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Atelier de peinture")
                    .font(.headline)
                Spacer()
                Text("La livrée s'applique au vaisseau que vous pilotez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)
            LazyVGrid(columns: paintColumns, spacing: 10) {
                ForEach(info.liveries) { l in
                    LiverySwatch(row: l, affordable: l.price <= credits) { game.applyLivery(l.id) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HullCard: View {
    let row: HullRow
    let livery: Livery
    let affordable: Bool
    var action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HullBlueprint(model: row.model, livery: livery)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(colors: [Color(red: 0.05, green: 0.1, blue: 0.18), Color(red: 0.02, green: 0.04, blue: 0.09)],
                                   startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if row.current || row.owned {
                        Text(row.current ? "EN SERVICE" : "AU HANGAR")
                            .font(.caption2.weight(.bold))
                            .tracking(1.2)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(row.current ? Color.cyan.opacity(0.85) : Color.white.opacity(0.2), in: Capsule())
                            .foregroundStyle(row.current ? .black : .white)
                            .padding(8)
                    }
                }
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.model.name)
                    .font(.system(size: 26, weight: .light, design: .serif))
                Text(row.model.kind)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(row.model.blurb.frenchSpacing)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(row.stats) { s in
                    GridRow {
                        Text(s.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ProgressView(value: min(max(s.fraction, 0), 1))
                            .tint(.cyan)
                            .accessibilityHidden(true)
                        Text(s.value)
                            .font(.caption.monospacedDigit())
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            button
        }
        .padding(14)
        .background(.white.opacity(row.current ? 0.1 : 0.06), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(row.current ? Color.cyan.opacity(0.7) : Color.clear, lineWidth: 1.5))
    }

    @ViewBuilder private var button: some View {
        if row.current {
            Label("Vous le pilotez", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.cyan)
                .frame(maxWidth: .infinity, minHeight: 36)
        } else if row.owned {
            Button(action: action) {
                Label("Piloter \(row.model.withArticle)", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 26)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
        } else {
            Button(action: action) {
                Text("Acheter · \(formatCredits(row.price))")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 26)
            }
            .buttonStyle(.borderedProminent)
            .tint(affordable ? .orange : .gray)
        }
    }
}

/// Top view of a hull in the current livery, on a blueprint grid, engines lit.
struct HullBlueprint: View {
    let model: HullModel
    let livery: Livery

    var body: some View {
        Canvas { ctx, size in
            let half = model.outline.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
            let outline = half + half.reversed().map { CGPoint(x: -$0.x, y: $0.y) }
            let xs = outline.map(\.x), ys = outline.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let scale = min((size.width - 28) / max(maxX - minX, 1), (size.height - 22) / max(maxY - minY, 1))
            let ox = size.width / 2 - (minX + maxX) / 2 * scale
            let oy = size.height / 2 - (minY + maxY) / 2 * scale
            func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: ox + p.x * scale, y: oy + p.y * scale) }

            // Blueprint grid, one line every 2 m.
            var grid = Path()
            let step = 2 * scale
            if step > 4 {
                var x = ox.truncatingRemainder(dividingBy: step)
                while x < size.width {
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                    x += step
                }
                var y = oy.truncatingRemainder(dividingBy: step)
                while y < size.height {
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
            }
            ctx.stroke(grid, with: .color(.cyan.opacity(0.07)), lineWidth: 0.5)

            // Engine glow behind the hull.
            let flame = Color(red: Double(livery.flame.x), green: Double(livery.flame.y), blue: Double(livery.flame.z))
            for e in model.engines {
                let c = toView(CGPoint(x: CGFloat(e.x), y: CGFloat(e.z) + 0.6))
                let r = max(scale * 1.5, 3)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.4, width: r * 2, height: r * 2.6)),
                         with: .radialGradient(Gradient(colors: [.white, flame, flame.opacity(0)]), center: c, startRadius: 0, endRadius: r * 1.4))
            }

            var hull = Path()
            hull.addLines(outline.map(toView))
            hull.closeSubpath()
            ctx.fill(hull, with: .linearGradient(Gradient(colors: [uiColor(livery.main), uiColor(livery.main).opacity(0.78)]),
                                                 startPoint: CGPoint(x: size.width / 2, y: 0), endPoint: CGPoint(x: size.width / 2, y: size.height)))
            ctx.stroke(hull, with: .color(uiColor(livery.accent)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))

            var spine = Path()
            spine.move(to: toView(CGPoint(x: 0, y: minY + 1.5)))
            spine.addLine(to: toView(CGPoint(x: 0, y: maxY - 1)))
            ctx.stroke(spine, with: .color(uiColor(livery.accent).opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            let cp = toView(CGPoint(x: CGFloat(model.cockpit.x), y: CGFloat(model.cockpit.y)))
            ctx.fill(Path(ellipseIn: CGRect(x: cp.x - 0.75 * scale, y: cp.y - 1.8 * scale, width: 1.5 * scale, height: 3.6 * scale)),
                     with: .color(Color(red: 0.55, green: 0.85, blue: 1.0)))

            // Scale bar: ten metres.
            let bar = 10 * scale
            var ruler = Path()
            ruler.move(to: CGPoint(x: size.width - 14 - bar, y: size.height - 10))
            ruler.addLine(to: CGPoint(x: size.width - 14, y: size.height - 10))
            ctx.stroke(ruler, with: .color(.white.opacity(0.45)), lineWidth: 1)
            ctx.draw(Text("10 m").font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.55)),
                     at: CGPoint(x: size.width - 14 - bar / 2, y: size.height - 18))
        }
    }
}

struct LiverySwatch: View {
    let row: LiveryRow
    let affordable: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    uiColor(row.main)
                    SwatchStripe()
                        .fill(uiColor(row.accent))
                    if row.current {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white, .black.opacity(0.55))
                    } else if !row.owned && row.trophy {
                        Image(systemName: "lock.fill")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(radius: 3)
                    }
                }
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(row.current ? Color.white : Color.white.opacity(0.15), lineWidth: row.current ? 2 : 1))
                Text(row.name)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
                Text(status)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(statusColor)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(row.current ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Livrée \(row.name), \(status)")
    }

    private var status: String {
        if row.current { return "Appliquée" }
        if row.trophy { return row.owned ? "Trophée gagné" : "Trophée" }
        if row.owned { return "Possédée" }
        return formatCredits(row.price)
    }

    private var statusColor: Color {
        if row.current { return .cyan }
        if row.trophy { return Color(red: 1, green: 0.78, blue: 0.4) }
        if row.owned { return .secondary }
        return affordable ? .white : .orange
    }
}

/// A diagonal racing stripe across the swatch.
struct SwatchStripe: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.62))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.5, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.74, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.06, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
