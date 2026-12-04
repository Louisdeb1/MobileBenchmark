import SwiftUI
import simd

/// Relief map of the archipelago, generated once from the height field.
final class MapCache {
    static let shared = MapCache()
    var image: CGImage?
    var building = false

    static func makeImage(world: WorldData, size: Int = 768) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let scale = world.size / Float(size)
        let light = simd_normalize(float3(-1, 1.6, -1))
        for j in 0..<size {
            for i in 0..<size {
                let x = (Float(i) + 0.5) * scale, z = (Float(j) + 0.5) * scale
                let h = world.height(x: x, z: z)
                var c: float3
                if h < 0 {
                    let depth = min(-h / 55, 1)
                    c = mix3(float3(0.36, 0.78, 0.80), float3(0.08, 0.25, 0.45), depth)
                    // Shore line.
                    if h > -0.8 { c = mix3(c, float3(0.9, 0.95, 0.95), 0.4) }
                } else {
                    let b = world.biome(x: x, z: z)
                    let n = world.normal(x: x, z: z)
                    let shade = max(0.35, min(1.25, simd_dot(n, light) * 1.15 + 0.2))
                    if h < 2.5 {
                        c = float3(0.89, 0.82, 0.62)
                    } else {
                        let grass = mix3(float3(0.66, 0.66, 0.36), float3(0.38, 0.6, 0.28), b.x)
                        c = mix3(grass, float3(0.2, 0.38, 0.18), b.z * 0.85)
                        let rock = smoothstepf(0.35, 0.55, 1 - n.y) + smoothstepf(300, 520, h) * 0.6
                        c = mix3(c, float3(0.55, 0.52, 0.48), min(rock, 1))
                        c = mix3(c, float3(0.96, 0.97, 1.0), smoothstepf(540, 600, h))
                    }
                    c *= shade
                    // Contour lines every 50 m.
                    let frac = (h / 50).truncatingRemainder(dividingBy: 1)
                    if h > 20 && (frac < 0.04 || frac > 0.96) { c *= 0.85 }
                }
                let k = (j * size + i) * 4
                pixels[k] = UInt8(max(0, min(255, c.x * 255)))
                pixels[k + 1] = UInt8(max(0, min(255, c.y * 255)))
                pixels[k + 2] = UInt8(max(0, min(255, c.z * 255)))
                pixels[k + 3] = 255
            }
        }
        return image(from: &pixels, width: size, height: size)
    }

    static func fogImage(_ fog: FogOfWar) -> CGImage? {
        let n = FogOfWar.size
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        for k in 0..<(n * n) {
            let a = 255 - Int(fog.cells[k])
            // Premultiplied parchment colour.
            pixels[k * 4] = UInt8(a * 200 / 255)
            pixels[k * 4 + 1] = UInt8(a * 186 / 255)
            pixels[k * 4 + 2] = UInt8(a * 150 / 255)
            pixels[k * 4 + 3] = UInt8(a * 235 / 255)
        }
        return image(from: &pixels, width: n, height: n)
    }

    private static func image(from pixels: inout [UInt8], width: Int, height: Int) -> CGImage? {
        let space = CGColorSpaceCreateDeviceRGB()
        return pixels.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
    }

    private static func mix3(_ a: float3, _ b: float3, _ t: Float) -> float3 { a + (b - a) * t }
}

struct MapScreen: View {
    let game: ArchipelGame
    @ObservedObject var hud: HUDState
    @State private var relief: CGImage?
    @State private var fogImage: CGImage?
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var travelTarget: Int?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 340, geo.size.height - 40)
            ZStack {
                Color(red: 0.08, green: 0.1, blue: 0.13).ignoresSafeArea()
                HStack(spacing: 20) {
                    mapArea(side: side)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.25), lineWidth: 1))
                    sidePanel
                        .frame(width: 290, height: side)
                }
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear(perform: refresh)
        .onChange(of: hud.mapVersion) { _, _ in refresh() }
        .alert("Voyage rapide", isPresented: Binding(get: { travelTarget != nil }, set: { if !$0 { travelTarget = nil } })) {
            Button("Voyager") {
                if let t = travelTarget { game.travel(toLighthouse: t) }
                travelTarget = nil
            }
            Button("Annuler", role: .cancel) { travelTarget = nil }
        } message: {
            if let t = travelTarget, let lm = game.landmarks {
                Text("Rejoindre le \(lm.lighthouses[t].name) ?")
            }
        }
    }

    private func refresh() {
        fogImage = MapCache.fogImage(game.fog)
        if let img = MapCache.shared.image {
            relief = img
        } else if let world = game.world, !MapCache.shared.building {
            MapCache.shared.building = true
            DispatchQueue.global(qos: .userInitiated).async {
                let img = MapCache.makeImage(world: world)
                DispatchQueue.main.async {
                    MapCache.shared.image = img
                    MapCache.shared.building = false
                    relief = img
                }
            }
        }
    }

    private func mapArea(side: CGFloat) -> some View {
        let worldSize = CGFloat(game.world?.size ?? 10240)
        func toView(_ p: float3) -> CGPoint {
            let mx = CGFloat(p.x) / worldSize * side, mz = CGFloat(p.z) / worldSize * side
            return CGPoint(x: side / 2 + (mx - side / 2) * scale + offset.width,
                           y: side / 2 + (mz - side / 2) * scale + offset.height)
        }
        func toWorld(_ v: CGPoint) -> float2 {
            let mx = (v.x - side / 2 - offset.width) / scale + side / 2
            let mz = (v.y - side / 2 - offset.height) / scale + side / 2
            return float2(Float(mx / side * worldSize), Float(mz / side * worldSize))
        }
        return ZStack(alignment: .topLeading) {
            Color(red: 0.08, green: 0.25, blue: 0.45)
            Group {
                if let relief {
                    Image(decorative: relief, scale: 1).resizable().interpolation(.medium)
                } else {
                    ProgressView("Dessin de la carte…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let fogImage {
                    Image(decorative: fogImage, scale: 1).resizable().interpolation(.high)
                }
            }
            .frame(width: side, height: side)
            .scaleEffect(scale)
            .offset(offset)

            if let lm = game.landmarks {
                ForEach(lm.villages, id: \.id) { v in
                    if game.save.discoveredVillages.contains(v.id) || game.fog.value(x: v.center.x, z: v.center.z, worldSize: Float(worldSize)) > 0.5 {
                        marker("house.fill", .orange, label: v.name).position(toView(v.center))
                    }
                }
                ForEach(lm.ruins, id: \.id) { r in
                    if game.save.discoveredRuins.contains(r.id) {
                        marker(game.save.chests.contains(r.id) ? "building.columns" : "building.columns.fill", .brown,
                               label: scale > 1.6 ? r.name : nil).position(toView(r.center))
                    }
                }
                ForEach(lm.shrines, id: \.id) { s in
                    if game.save.shrines.contains(s.id) || game.fog.value(x: s.position.x, z: s.position.z, worldSize: Float(worldSize)) > 0.5 {
                        marker("sparkle", game.save.shrines.contains(s.id) ? .yellow : .cyan, label: nil).position(toView(s.position))
                    }
                }
                ForEach(lm.shards, id: \.id) { s in
                    if game.save.revealedShards.contains(s.id) {
                        marker("star.fill", .cyan, label: nil, small: true).position(toView(s.position))
                    }
                }
                ForEach(lm.lighthouses, id: \.id) { lh in
                    let lit = game.save.lit.contains(lh.id)
                    if lit || game.fog.value(x: lh.position.x, z: lh.position.z, worldSize: Float(worldSize)) > 0.3 {
                        marker(lit ? "light.beacon.max.fill" : "light.beacon.min", lit ? .yellow : .white, label: lh.name)
                            .position(toView(lh.position))
                            .onTapGesture { if lit { travelTarget = lh.id } }
                    }
                }
            }
            if let pin = game.save.pin, pin.count == 3 {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.red, .white)
                    .shadow(radius: 3)
                    .position(toView(float3(pin[0], pin[1], pin[2])))
                    .onTapGesture { game.clearPin() }
            }
            if let p = game.playerPosition {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white, .blue)
                    .rotationEffect(.radians(Double(game.cameraHeading)))
                    .shadow(color: .black, radius: 3)
                    .position(toView(p))
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { v in
                    offset = CGSize(width: baseOffset.width + v.translation.width, height: baseOffset.height + v.translation.height)
                }
                .onEnded { _ in baseOffset = offset }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in scale = max(1, min(6, baseScale * v.magnification)) }
                .onEnded { _ in baseScale = scale }
        )
        .onTapGesture(count: 1, coordinateSpace: .local) { location in
            let w = toWorld(location)
            if w.x > 0, w.y > 0, w.x < Float(worldSize), w.y < Float(worldSize) {
                game.setPin(world: w.x, z: w.y)
            }
        }
    }

    private func marker(_ symbol: String, _ color: Color, label: String?, small: Bool = false) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: small ? 12 : 17, weight: .bold))
                .foregroundStyle(color)
                .padding(small ? 3 : 5)
                .background(.black.opacity(0.45), in: Circle())
            if let label {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 5)
                    .background(.black.opacity(0.45), in: Capsule())
                    .fixedSize()
            }
        }
    }

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Carte").font(.system(size: 34, weight: .light, design: .serif))
                Spacer()
                Button { hud.overlay = .none } label: {
                    Image(systemName: "xmark").font(.title2.weight(.semibold)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
            Text(String(format: "Archipel exploré à %.0f %%", game.fog.exploredFraction * 100))
                .font(.subheadline).foregroundStyle(.secondary)
            Text("Voyage rapide").font(.headline).padding(.top, 6)
            if let lm = game.landmarks {
                let lit = lm.lighthouses.filter { game.save.lit.contains($0.id) }
                if lit.isEmpty {
                    Text("Rallume un phare pour pouvoir t'y rendre instantanément.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(lit, id: \.id) { lh in
                            Button { game.travel(toLighthouse: lh.id) } label: {
                                HStack {
                                    Image(systemName: "light.beacon.max.fill").foregroundStyle(.yellow)
                                    Text(lh.name).font(.subheadline)
                                    Spacer()
                                    Image(systemName: "arrow.right.circle.fill")
                                }
                                .padding(10)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                legend("light.beacon.max.fill", .yellow, "Phare allumé (touche pour voyager)")
                legend("house.fill", .orange, "Village")
                legend("sparkle", .cyan, "Sanctuaire")
                legend("star.fill", .cyan, "Éclat d'étoile révélé")
                legend("mappin.circle.fill", .red, "Repère : touche la carte")
            }
            .font(.caption)
            if game.save.pin != nil {
                Button("Effacer le repère") { game.clearPin() }.font(.subheadline)
            }
        }
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func legend(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
