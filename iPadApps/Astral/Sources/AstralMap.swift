import SwiftUI

/// System map (top view of the orbital plane), galaxy chart and contract list.
struct MapView: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @State private var selected: String?

    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()
            if let map = hud.map {
                HStack(spacing: 18) {
                    SystemMapCanvas(map: map, selected: $selected, navID: game.navItemID)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    sidebar(map)
                        .frame(width: 340)
                }
                .padding(22)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear { selected = game.navItemID }
    }

    private func sidebar(_ map: MapInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(map.systemName)
                        .font(.system(size: 34, weight: .light, design: .serif))
                    Spacer()
                    Button {
                        game.closeMap(engage: false)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .frame(width: 40, height: 40)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fermer la carte")
                }
                Text(map.blurb)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let id = selected, let item = map.items.first(where: { $0.id == id }) {
                    selectionCard(item, map: map)
                }

                Button {
                    game.closeMap(engage: true)
                } label: {
                    Label("Engager le pilote automatique", systemImage: "location.north.line.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.black)
                .background(Color.white.opacity(game.navItemID == nil ? 0.3 : 0.92), in: Capsule())
                .disabled(game.navItemID == nil)

                VStack(alignment: .leading, spacing: 8) {
                    Text("La galaxie")
                        .font(.headline)
                    GalaxyMapView(map: map) { game.plotRoute(to: $0) }
                    Text("Touchez un système pour tracer la route jusqu'à sa porte.".frenchSpacing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                missions
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
    }

    private func selectionCard(_ item: MapItem, map: MapInfo) -> some View {
        let dx = item.x - map.playerX
        let dz = item.z - map.playerZ
        let isNav = game.navItemID == item.id
        return VStack(alignment: .leading, spacing: 8) {
            Text(item.name)
                .font(.headline)
            Text(item.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("À \(formatDistance((dx * dx + dz * dz).squareRoot()))".frenchSpacing)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            if item.navKind >= 0 {
                Button {
                    game.chooseNav(kind: item.navKind, index: item.navIndex)
                } label: {
                    Label(isNav ? "Destination actuelle" : "Définir comme destination",
                          systemImage: isNav ? "checkmark.circle.fill" : "scope")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.plain)
                .background(.white.opacity(isNav ? 0.08 : 0.16), in: Capsule())
                .disabled(isNav)
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    private var missions: some View {
        let list = game.save.missions
        return VStack(alignment: .leading, spacing: 8) {
            Text("Contrats en cours")
                .font(.headline)
            if list.isEmpty {
                Text("Aucun. Les tableaux des stations en proposent.".frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(list.enumerated(), id: \.element.id) { k, m in
                HStack(spacing: 10) {
                    Image(systemName: m.kind.symbol)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title.frenchSpacing)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(2)
                        Text("\(Galaxy.systems[m.system].name) · \(formatCredits(m.reward))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    let following = game.navItemID == "m\(k)"
                    Button(following ? "Suivi" : "Suivre") { game.chooseNav(kind: 4, index: k) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .disabled(following)
                }
            }
        }
    }
}

// MARK: System map

struct SystemMapCanvas: View {
    let map: MapInfo
    @Binding var selected: String?
    let navID: String?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let extent = mapExtent
            let scale = Double(min(size.width, size.height)) / 2 / extent * 0.92
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            ZStack {
                Canvas { ctx, _ in
                    for o in map.orbits {
                        let r = CGFloat(o * scale)
                        ctx.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                                   with: .color(.white.opacity(0.12)), lineWidth: 1)
                    }
                    for b in map.belts {
                        let r = CGFloat(b * scale)
                        ctx.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                                   with: .color(Color(red: 0.75, green: 0.6, blue: 0.45).opacity(0.25)),
                                   style: StrokeStyle(lineWidth: 9, dash: [2, 3]))
                    }
                }
                ForEach(map.items) { item in
                    Button {
                        selected = item.id
                    } label: {
                        MapGlyph(item: item, selected: selected == item.id, isNav: navID == item.id,
                                 pixelRadius: item.radius * scale)
                    }
                    .buttonStyle(.plain)
                    .position(x: center.x + CGFloat(item.x * scale + item.nudgeX), y: center.y + CGFloat(item.z * scale + item.nudgeY))
                    .accessibilityLabel("\(item.name), \(item.detail)")
                }
                Image(systemName: "location.north.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.yellow)
                    .rotationEffect(.radians(map.playerHeading))
                    .shadow(color: .black, radius: 3)
                    .position(x: center.x + CGFloat(map.playerX * scale), y: center.y + CGFloat(map.playerZ * scale))
                    .allowsHitTesting(false)
                    .accessibilityLabel("Votre vaisseau")
            }
        }
        .background(RadialGradient(colors: [Color(red: 0.08, green: 0.09, blue: 0.16), .black], center: .center,
                                   startRadius: 10, endRadius: 600),
                    in: RoundedRectangle(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private var mapExtent: Double {
        let items = map.items.map { ($0.x * $0.x + $0.z * $0.z).squareRoot() }.max() ?? 1
        let player = (map.playerX * map.playerX + map.playerZ * map.playerZ).squareRoot()
        return max(items, map.belts.max() ?? 0, player, 1) * 1.06
    }
}

struct MapGlyph: View {
    let item: MapItem
    let selected: Bool
    let isNav: Bool
    let pixelRadius: Double

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                shape
                if isNav {
                    Image(systemName: "diamond")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.4))
                }
                if selected {
                    Circle()
                        .stroke(.white, lineWidth: 1.5)
                        .frame(width: 34, height: 34)
                }
            }
            .frame(width: 36, height: 36)
            if showsLabel {
                Text(item.name)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .shadow(color: .black, radius: 2)
            }
        }
        .contentShape(Rectangle())
    }

    private var showsLabel: Bool {
        switch item.kind {
        case .moon, .mission, .whales, .race: return selected
        default: return true
        }
    }

    @ViewBuilder private var shape: some View {
        switch item.kind {
        case .star:
            Circle()
                .fill(item.color)
                .frame(width: CGFloat(max(14, pixelRadius * 2)), height: CGFloat(max(14, pixelRadius * 2)))
                .shadow(color: item.color, radius: 10)
        case .hole:
            ZStack {
                Circle().stroke(Color.orange, lineWidth: 3).frame(width: 24, height: 24).blur(radius: 1)
                Circle().fill(.black).frame(width: 14, height: 14)
            }
        case .planet:
            Circle()
                .fill(item.color)
                .frame(width: CGFloat(max(12, pixelRadius * 2)), height: CGFloat(max(12, pixelRadius * 2)))
        case .moon:
            Circle()
                .fill(item.color.opacity(0.85))
                .frame(width: 7, height: 7)
        case .station:
            Rectangle()
                .fill(item.color)
                .frame(width: 9, height: 9)
                .rotationEffect(.degrees(45))
        case .gate:
            Image(systemName: item.locked ? "lock.circle" : "circle.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(item.color)
        case .relic:
            Image(systemName: "sparkle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(item.color)
        case .mission:
            Image(systemName: "scope")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(item.color)
        case .whales:
            Image(systemName: "water.waves")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(item.color)
                .shadow(color: item.color.opacity(0.8), radius: 4)
        case .race:
            Image(systemName: "flag.checkered")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(item.color)
        }
    }
}

// MARK: Galaxy chart

struct GalaxyMapView: View {
    let map: MapInfo
    var pick: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 40
            let h = geo.size.height - 40
            let point = { (i: Int) -> CGPoint in
                let p = Galaxy.systems[i].mapPosition
                return CGPoint(x: 20 + CGFloat(p.x) * w, y: 20 + CGFloat(p.y) * h)
            }
            let route = map.routeTarget.flatMap { Galaxy.route(from: map.current, to: $0) } ?? []
            ZStack {
                Canvas { ctx, _ in
                    for (i, s) in Galaxy.systems.enumerated() {
                        for g in s.gates where g.target > i {
                            var line = Path()
                            line.move(to: point(i))
                            line.addLine(to: point(g.target))
                            let locked = g.target == Galaxy.heart && !map.unlockedHeart
                            ctx.stroke(line, with: .color(.white.opacity(locked ? 0.15 : 0.35)),
                                       style: StrokeStyle(lineWidth: 1.5, dash: locked ? [4, 4] : []))
                        }
                    }
                    var previous = map.current
                    for step in route {
                        var line = Path()
                        line.move(to: point(previous))
                        line.addLine(to: point(step))
                        ctx.stroke(line, with: .color(Color(red: 1, green: 0.85, blue: 0.4)), lineWidth: 2.5)
                        previous = step
                    }
                }
                ForEach(Galaxy.systems.indices, id: \.self) { i in
                    Button {
                        pick(i)
                    } label: {
                        node(i)
                    }
                    .buttonStyle(.plain)
                    .position(point(i))
                    .disabled(i == map.current)
                }
            }
        }
        .frame(height: 200)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
    }

    private func node(_ i: Int) -> some View {
        let current = i == map.current
        let visited = map.visited.contains(i)
        let locked = i == Galaxy.heart && !map.unlockedHeart
        return VStack(spacing: 2) {
            ZStack {
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                } else {
                    Circle()
                        .fill(visited ? Color.white : Color.clear)
                        .stroke(.white, lineWidth: 1.5)
                        .frame(width: 12, height: 12)
                }
                if current {
                    Circle()
                        .stroke(Color(red: 0.45, green: 1, blue: 0.9), lineWidth: 2)
                        .frame(width: 22, height: 22)
                }
            }
            .frame(width: 26, height: 26)
            Text(Galaxy.systems[i].name)
                .font(.caption2.weight(current ? .bold : .regular))
                .fixedSize()
        }
        .contentShape(Rectangle())
        .accessibilityLabel("\(Galaxy.systems[i].name)\(current ? ", système actuel" : "")\(locked ? ", verrouillé" : "")")
    }
}
