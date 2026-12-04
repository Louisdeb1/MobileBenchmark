import simd

/// What an inhabitant of the archipelago does all day.
enum Role {
    case elder, villager, farmer, fisher, merchant, child, musician, traveler, keeper, hermit, explorer

    func label(feminine: Bool) -> String {
        switch self {
        case .elder: return feminine ? "Ancienne" : "Ancien"
        case .villager: return feminine ? "Habitante" : "Habitant"
        case .farmer: return feminine ? "Fermière" : "Fermier"
        case .fisher: return feminine ? "Pêcheuse" : "Pêcheur"
        case .merchant: return feminine ? "Marchande" : "Marchand"
        case .child: return "Enfant"
        case .musician: return feminine ? "Musicienne" : "Musicien"
        case .traveler: return feminine ? "Voyageuse" : "Voyageur"
        case .keeper: return feminine ? "Gardienne du phare" : "Gardien du phare"
        case .hermit: return "Ermite"
        case .explorer: return feminine ? "Exploratrice" : "Explorateur"
        }
    }

    var lines: [String] {
        switch self {
        case .elder, .villager: return Lore.villagerLines
        case .farmer: return [
            "Les moutons ont encore trouvé un trou dans la clôture…",
            "La terre est bonne ici. Regarde comme l'herbe est verte !",
            "Si tu croises un renard, éloigne-le de mon poulailler, veux-tu ?",
            "Le coq chante tous les matins à l'aube. Impossible de faire la grasse matinée !",
            "Mes chevaux adorent galoper dans la prairie quand le vent se lève.",
        ]
        case .fisher: return [
            "Ça mord bien ce matin. La mer est généreuse.",
            "J'ai vu des dauphins sauter au large, hier. Toute une famille !",
            "Une baleine passe parfois au large quand la mer est calme. Guette son souffle à l'horizon.",
            "Les phoques adorent se dorer sur les plages de galets.",
            "Sous l'eau claire des criques, les bancs de poissons brillent comme de l'argent.",
        ]
        case .merchant: return [
            "Des pommes, des épices, des cordes… Tout ce qu'il faut pour un voyageur !",
            "Tu as l'air d'avoir parcouru du chemin. Les routes de l'archipel sont belles, hein ?",
            "Les marins racontent qu'on voit des flamants roses dans les lagunes peu profondes.",
            "Reviens quand tu veux, ma boutique est toujours ouverte… sauf quand il pleut.",
        ]
        case .child: return [
            "Tu veux jouer à chat ? Attrape-moi si tu peux !",
            "J'ai vu un hérisson près du bois ! Il était tout petit, tout rond !",
            "Plus tard, je serai gardienne de phare. Ou dresseuse de dauphins !",
            "Mon chien me suit partout. Il s'appelle Biscuit !",
            "Tu as un planeur ? Trop bien ! Tu m'emmènes ?",
        ]
        case .musician: return [
            "Cette chanson parle des sept phares et de la nuit qui recule.",
            "Le soir venu, tout le village danse sur la place. Reste avec nous !",
            "La musique, c'est comme le vent : elle voyage d'île en île.",
        ]
        case .traveler: return [
            "Je marche d'un village à l'autre depuis trois lunes.",
            "Les flamants roses se rassemblent dans les lagunes. Quel spectacle au coucher du soleil !",
            "Prends de la hauteur avec ton planeur : d'en haut, l'archipel est incroyable.",
            "Les aigles tournent au-dessus des sommets. Ils voient tout, eux.",
            "La nuit, méfie-toi : les loups hurlent dans les montagnes. Mais ils ont plus peur de toi que toi d'eux.",
        ]
        case .keeper: return [
            "Ce phare veille sur les marins depuis des siècles.",
            "Chaque nuit, je regarde la lumière balayer la mer. On ne s'en lasse jamais.",
            "Quand la brume tombe, le phare est le seul ami des bateaux.",
        ]
        case .hermit: return [
            "Le silence des sommets apaise l'esprit.",
            "J'ai choisi de vivre ici, près du sanctuaire. Le vent m'apporte tout ce qu'il faut savoir.",
            "Assieds-toi un moment. Regarde les nuages. Rien ne presse.",
        ]
        case .explorer: return [
            "Ces ruines cachent encore bien des secrets.",
            "J'ai trouvé des gravures étranges sur ces pierres. Elles parlent d'étoiles tombées…",
            "Il y a des coffres anciens dans certaines ruines. Ouvre l'œil !",
        ]
        }
    }
}

/// Every inhabitant of the archipelago: villagers with jobs, travellers, lighthouse keepers, hermits and explorers.
final class Villagers {
    enum Activity { case wander, work, sit, fish, dance, play, chat, stand }
    enum HeldItem: Int { case none, staff, lantern, basket, hoe, rod, tambourine }

    struct NPC {
        var village: Int
        var role: Role
        var name: String
        var feminine: Bool
        var position: float3
        var yaw: Float
        var target: float3
        var wait: Float
        var phase: Float = 0
        var rig: Int
        var line: Int
        var elder: Bool { role == .elder }
        var talking: Float = 0
        var speed: Float = 0
        var scale: Float = 1
        var home: float3
        var roam: Float
        var spot: float3
        var spotYaw: Float = 0
        var activity: Activity = .wander
        var item: HeldItem = .none
        var route: [float3] = []
        var routeIndex = 0
        var waveTimer: Float = 0
        var seed: Float = 0
    }

    private(set) var npcs: [NPC] = []
    private var rigs: [CharacterRig] = []
    private var items: [Int] = []
    private var rng = SeededRandom(seed: 77)
    var lineCount: Int { Lore.villagerLines.count }

    private static let femaleNames = ["Lina", "Maëlle", "Rose", "Inès", "Jeanne", "Louise", "Nora", "Alix", "Margot", "Élise",
                                      "Salomé", "Iris", "Capucine", "Zoé", "Anaïs", "Lou", "Mila", "Héloïse"]
    private static let maleNames = ["Malo", "Yann", "Gaspard", "Elouan", "Jules", "Basile", "Noé", "Armand", "Corentin",
                                    "Titouan", "Léon", "Ewen", "Sacha", "Baptiste", "Mathis", "Félix", "Aurèle"]

    init(gpu: GPU, batch: ObjectBatch, villages: [Village], world: WorldData,
         lighthouses: [Lighthouse] = [], shrines: [Shrine] = [], ruins: [Ruin] = []) {
        // A wardrobe of varied looks shared by everyone (each look is one rig).
        var lookRNG = SeededRandom(seed: 2718)
        var looks: [CharacterLook] = []
        var elderLook = CharacterLook(skin: rgb(0xD8A07A), shirt: rgb(0xEDE4D0), pants: rgb(0x6A4A30), boots: rgb(0x3A2A1E),
                                      hair: rgb(0xD8D8D8), accent: rgb(0x8A3E2A), cape: true)
        elderLook.beard = true
        looks.append(elderLook)
        for _ in 0..<22 { looks.append(CharacterLook.random(&lookRNG)) }
        var keeper = CharacterLook(skin: rgb(0xC08A62), shirt: rgb(0x2A3A5A), pants: rgb(0x2E2E36), boots: rgb(0x1E1A18),
                                   hair: rgb(0x4A2E1A), accent: rgb(0xD9A441), backpack: false)
        keeper.hatStyle = 4
        keeper.scarf = true
        looks.append(keeper)
        var traveler = CharacterLook.random(&lookRNG)
        traveler.backpack = true
        traveler.hatStyle = 3
        looks.append(traveler)
        var hermit = CharacterLook(skin: rgb(0xE0AC84), shirt: rgb(0x7A6A50), pants: rgb(0x5A4A3A), boots: rgb(0x3A2A1E),
                                   hair: rgb(0xEEEEEE), accent: rgb(0x6A5A40), cape: true)
        hermit.hatStyle = 2
        hermit.beard = true
        looks.append(hermit)
        rigs = looks.map { CharacterRig(gpu: gpu, batch: batch, look: $0) }
        let keeperRig = looks.count - 3, travelerRig = looks.count - 2, hermitRig = looks.count - 1

        func make(_ name: String, _ build: (inout MeshBuilder) -> Void) -> Int {
            var b = MeshBuilder()
            build(&b)
            return batch.register(GPUMesh(gpu: gpu, builder: b, label: name))
        }
        let wood = rgb(0x7A5634)
        items = [
            -1,
            make("Staff") { $0.addCylinder(base: float3(0, -1.0, 0), height: 1.75, r0: 0.022, r1: 0.028, segments: 5, color: wood) },
            make("Lantern") { b in
                b.addCylinder(base: float3(0, -0.06, 0), height: 0.06, r0: 0.006, r1: 0.006, segments: 4, color: rgb(0x2A2A2A))
                b.addBox(center: float3(0, -0.17, 0), size: float3(0.11, 0.16, 0.11), color: rgb(0xFFC870, emissive: 2.5))
                b.addBox(center: float3(0, -0.085, 0), size: float3(0.13, 0.02, 0.13), color: rgb(0x2A2A2A))
                b.addBox(center: float3(0, -0.26, 0), size: float3(0.13, 0.02, 0.13), color: rgb(0x2A2A2A))
            },
            make("Basket") { b in
                b.addCylinder(base: float3(0, -0.3, 0), height: 0.18, r0: 0.11, r1: 0.15, segments: 8, color: rgb(0xB08850))
                b.addIcosphere(center: float3(0.03, -0.1, 0), radius: float3(0.05, 0.05, 0.05), subdivisions: 0, color: rgb(0xD83A2A))
                b.addIcosphere(center: float3(-0.04, -0.11, 0.03), radius: float3(0.05, 0.05, 0.05), subdivisions: 0, color: rgb(0x8AC040))
                b.addCylinder(base: float3(0, -0.13, 0), height: 0.14, r0: 0.01, r1: 0.01, segments: 4, color: rgb(0x8A6A40))
            },
            make("Hoe") { b in
                b.addCylinder(base: float3(0, -1.1, 0), height: 1.5, r0: 0.02, r1: 0.02, segments: 5, color: wood)
                b.addBox(center: float3(0, -1.1, -0.08), size: float3(0.16, 0.04, 0.18), color: rgb(0x8A8A90))
            },
            make("Rod") { b in
                b.transform = FaunaMeshes.lookRotation(simd_normalize(float3(0, -1, -0.8)))
                b.addCylinder(base: float3(0, -0.3, 0), height: 2.6, r0: 0.018, r1: 0.006, segments: 4, color: rgb(0x9A7040))
                b.transform = .identity
            },
            make("Tambourine") { b in
                b.transform = .rotationX(.pi / 2)
                b.addCylinder(base: float3(0, -0.03, 0), height: 0.05, r0: 0.14, r1: 0.14, segments: 10, color: rgb(0xE8D8B0),
                              topColor: rgb(0xF2EAD6))
                b.transform = .identity
            },
        ]

        func ground(_ q: float2) -> float3 { float3(q.x, world.height(x: q.x, z: q.y), q.y) }
        func name(_ fem: Bool) -> String { fem ? rng.pick(Self.femaleNames) : rng.pick(Self.maleNames) }

        for v in villages {
            let roles: [Role] = [.elder, .farmer, .fisher, .merchant, .child, .child, .musician, .villager, .villager, .villager]
            for (k, role) in roles.enumerated() {
                let a = rng.float(0, 6.28)
                let p = ground(v.center.xz + float2(cos(a), sin(a)) * rng.float(4, 16))
                let fem = rng.chance(0.5)
                var n = NPC(village: v.id, role: role, name: name(fem), feminine: fem, position: p, yaw: rng.float(0, 6.28), target: p,
                            wait: rng.float(0, 4), rig: role == .elder ? 0 : 1 + rng.int(22), line: rng.int(role.lines.count),
                            home: v.center, roam: role == .elder ? 8 : 30, spot: p)
                n.seed = Float(k) * 1.7 + rng.float(0, 10)
                switch role {
                case .farmer:
                    var spot = v.center
                    for _ in 0..<12 {
                        let b = rng.float(0, 6.28)
                        let d = float2(cos(b), sin(b))
                        if simd_dot(d, v.seaDirection) > 0.2 { continue }
                        let q = v.center.xz + d * rng.float(14, 26)
                        if world.height(x: q.x, z: q.y) > 2 && world.slope(x: q.x, z: q.y) < 0.3 { spot = ground(q); break }
                    }
                    n.spot = spot
                    n.activity = .work
                    n.item = .hoe
                case .fisher:
                    if let dock = v.dockStart {
                        let end = dock.xz + v.seaDirection * 13.4
                        n.spot = float3(end.x, dock.y - 0.47, end.y)
                        n.spotYaw = atan2(-v.seaDirection.x, -v.seaDirection.y)
                        n.activity = .fish
                        n.item = .rod
                        n.position = n.spot
                    }
                case .merchant:
                    n.item = .basket
                    n.activity = .stand
                    n.spot = ground(v.center.xz + float2(cos(a), sin(a)) * 5)
                    n.position = n.spot
                case .child:
                    n.scale = rng.float(0.58, 0.68)
                    n.activity = .play
                    n.roam = 14
                case .musician:
                    n.item = .tambourine
                    n.activity = .stand
                    n.spot = ground(v.center.xz + float2(cos(a + 2), sin(a + 2)) * 3)
                default: break
                }
                npcs.append(n)
            }
        }
        // Lighthouse keepers.
        for lh in lighthouses {
            let fem = rng.chance(0.5)
            let p = lh.doorPosition
            var n = NPC(village: nearestVillage(lh.position, villages), role: .keeper, name: name(fem), feminine: fem,
                        position: ground(p.xz), yaw: lh.yaw, target: p, wait: 2, rig: keeperRig, line: 0, home: lh.position,
                        roam: 12, spot: p)
            n.item = .lantern
            npcs.append(n)
        }
        // Hermits near some shrines, explorers in some ruins.
        for s in shrines where s.id % 3 == 0 {
            let fem = rng.chance(0.5)
            let p = ground(s.position.xz + float2(4, 3))
            var n = NPC(village: nearestVillage(s.position, villages), role: .hermit, name: name(fem), feminine: fem, position: p,
                        yaw: 0, target: p, wait: 3, rig: hermitRig, line: 0, home: s.position, roam: 10, spot: p)
            n.item = .staff
            n.activity = .sit
            npcs.append(n)
        }
        for r in ruins where r.id % 2 == 0 {
            let fem = rng.chance(0.5)
            let p = ground(r.center.xz + float2(-3, 2))
            var n = NPC(village: nearestVillage(r.center, villages), role: .explorer, name: name(fem), feminine: fem, position: p,
                        yaw: 0, target: p, wait: 3, rig: 1 + rng.int(22), line: 0, home: r.center, roam: 14, spot: p)
            n.item = .lantern
            n.activity = .work
            npcs.append(n)
        }
        // Travellers walking between neighbouring villages over land.
        for (i, v) in villages.enumerated() {
            guard let j = villages.indices.filter({ $0 != i }).min(by: {
                simd_distance(villages[$0].center, v.center) < simd_distance(villages[$1].center, v.center)
            }) else { continue }
            let w = villages[j]
            let d = simd_distance(v.center.xz, w.center.xz)
            guard d < 1600 else { continue }
            var route: [float3] = []
            var ok = true
            let steps = max(Int(d / 20), 2)
            for k in 0...steps {
                let q = v.center.xz + (w.center.xz - v.center.xz) * (Float(k) / Float(steps))
                let h = world.height(x: q.x, z: q.y)
                if h < 0.6 || world.slope(x: q.x, z: q.y) > 0.5 { ok = false; break }
                route.append(float3(q.x, h, q.y))
            }
            guard ok, route.count > 2 else { continue }
            let fem = rng.chance(0.5)
            var n = NPC(village: v.id, role: .traveler, name: name(fem), feminine: fem, position: route[0], yaw: 0, target: route[1],
                        wait: 0, rig: travelerRig, line: rng.int(Role.traveler.lines.count), home: v.center, roam: 0, spot: route[0])
            n.route = route
            n.routeIndex = 1
            n.item = .staff
            npcs.append(n)
        }
    }

    private func nearestVillage(_ p: float3, _ villages: [Village]) -> Int {
        villages.min { simd_distance($0.center, p) < simd_distance($1.center, p) }?.id ?? 0
    }

    func update(dt: Float, player: float3, villages: [Village], world: WorldData, props: PropSystem,
                timeOfDay: Float = 0.4, rain: Float = 0) {
        let evening = timeOfDay > 0.77 && timeOfDay < 0.9 && rain < 0.3
        let nightTime = timeOfDay > 0.9 || timeOfDay < 0.22
        for i in npcs.indices {
            var n = npcs[i]
            guard simd_distance(n.position.xz, player.xz) < 450 else { continue }
            let toPlayer = player.xz - n.position.xz
            let distPlayer = simd_length(toPlayer)
            // Greet the player.
            if distPlayer < 7 && n.waveTimer <= -20 && n.talking <= 0 && n.activity != .fish { n.waveTimer = 2.2 }
            n.waveTimer -= dt
            if n.talking > 0 {
                n.talking -= dt
                let target = atan2(-toPlayer.x, -toPlayer.y)
                n.yaw += angleDelta(n.yaw, target) * damp(6, dt)
                n.speed = 0
                npcs[i] = n
                continue
            }
            // Evening: villagers gather and dance on the square.
            let dancer = n.role != .traveler && n.role != .keeper && n.role != .hermit && n.role != .explorer && n.role != .fisher
            if evening && dancer {
                n.activity = .dance
            } else if n.activity == .dance {
                n.activity = defaultActivity(n.role)
            }
            if n.activity == .dance {
                let ring = n.home.xz + float2(cos(n.seed), sin(n.seed)) * (n.role == .musician ? 1.5 : 6)
                moveTowards(&n, float3(ring.x, 0, ring.y), dt: dt, world: world, props: props, speed: 1.5)
                if simd_distance(n.position.xz, ring) < 1 {
                    n.speed = 0
                    let face = n.home.xz - n.position.xz
                    n.yaw += angleDelta(n.yaw, atan2(-face.x, -face.y)) * damp(3, dt)
                }
                npcs[i] = n
                continue
            }
            switch n.role {
            case .traveler where !n.route.isEmpty:
                let target = n.route[n.routeIndex]
                if simd_distance(target.xz, n.position.xz) < 1.5 {
                    if n.routeIndex == n.route.count - 1 || n.routeIndex == 0 {
                        n.route.reverse()
                        n.routeIndex = 1
                        n.wait = rng.float(8, 20)
                    } else {
                        n.routeIndex += 1
                    }
                }
                if n.wait > 0 { n.wait -= dt; n.speed += (0 - n.speed) * damp(5, dt) }
                else { moveTowards(&n, n.route[n.routeIndex], dt: dt, world: world, props: props, speed: 1.3) }
            default:
                switch n.activity {
                case .work, .fish, .sit, .stand:
                    if simd_distance(n.position.xz, n.spot.xz) > 1.2 {
                        moveTowards(&n, n.spot, dt: dt, world: world, props: props, speed: 1.3)
                    } else {
                        n.speed += (0 - n.speed) * damp(6, dt)
                        if n.activity == .fish {
                            n.position = n.spot
                            n.yaw = n.spotYaw
                        } else if n.activity == .stand && distPlayer < 10 {
                            n.yaw += angleDelta(n.yaw, atan2(-toPlayer.x, -toPlayer.y)) * damp(3, dt)
                        }
                    }
                    // Farmers take short breaks to stroll around.
                    n.wait -= dt
                    if n.role == .farmer && n.wait < -40 { n.activity = .wander; n.wait = 0 }
                case .play:
                    // Children run around in circles, chasing each other.
                    n.wait -= dt
                    if n.wait <= 0 || simd_distance(n.target.xz, n.position.xz) < 1 {
                        let a = rng.float(0, 6.28)
                        let q = n.home.xz + float2(cos(a), sin(a)) * rng.float(3, n.roam)
                        n.target = float3(q.x, world.height(x: q.x, z: q.y), q.y)
                        n.wait = rng.float(2, 5)
                    }
                    moveTowards(&n, n.target, dt: dt, world: world, props: props, speed: 3.2)
                default:
                    if nightTime && n.role == .villager {
                        n.speed += (0 - n.speed) * damp(6, dt)
                        break
                    }
                    if n.wait > 0 {
                        n.wait -= dt
                        n.speed += (0 - n.speed) * damp(6, dt)
                        if n.wait <= 0 {
                            let a = rng.float(0, 6.28)
                            let q = n.home.xz + float2(cos(a), sin(a)) * rng.float(3, max(n.roam, 4))
                            n.target = float3(q.x, world.height(x: q.x, z: q.y), q.y)
                            if n.role == .farmer && rng.chance(0.5) { n.activity = .work; n.wait = 0 }
                        }
                    } else if simd_distance(n.target.xz, n.position.xz) < 0.8 {
                        n.wait = rng.float(2, 9)
                    } else {
                        moveTowards(&n, n.target, dt: dt, world: world, props: props, speed: 1.3)
                    }
                }
            }
            npcs[i] = n
        }
    }

    private func defaultActivity(_ role: Role) -> Activity {
        switch role {
        case .farmer: return .work
        case .merchant, .musician: return .stand
        case .child: return .play
        case .hermit: return .sit
        case .explorer: return .work
        default: return .wander
        }
    }

    private func moveTowards(_ n: inout NPC, _ target: float3, dt: Float, world: WorldData, props: PropSystem, speed: Float) {
        let d = target.xz - n.position.xz
        let len = simd_length(d)
        guard len > 0.3 else { n.speed += (0 - n.speed) * damp(6, dt); return }
        let dir = d / len
        n.yaw += angleDelta(n.yaw, atan2(-dir.x, -dir.y)) * damp(5, dt)
        n.speed += (speed - n.speed) * damp(3, dt)
        let fwd = float2(-sin(n.yaw), -cos(n.yaw))
        var p = n.position + float3(fwd.x, 0, fwd.y) * n.speed * dt
        let resolved = props.resolveCollisions(position: p, radius: 0.35, height: 1.8)
        if simd_distance(resolved.xz, p.xz) > 0.01 { n.yaw += 0.6 * dt * 4 }
        p = resolved
        p.y = world.height(x: p.x, z: p.z)
        if p.y > 0.4 { n.position = p } else { n.yaw += 1.5 }
        n.phase += n.speed * dt / max(0.95 * n.scale, 0.3) * .pi
    }

    func nearest(to p: float3, within r: Float) -> Int? {
        var best: Int?
        var bd = r
        for (i, n) in npcs.enumerated() {
            let d = simd_distance(n.position, p)
            if d < bd { bd = d; best = i }
        }
        return best
    }

    func talk(_ i: Int) -> NPC {
        npcs[i].talking = 6
        npcs[i].line = (npcs[i].line + 1) % max(npcs[i].role.lines.count, 1)
        return npcs[i]
    }

    func line(of npc: NPC) -> String {
        let lines = npc.role.lines
        return lines[npc.line % max(lines.count, 1)]
    }

    func speaker(of npc: NPC, villageName: String) -> String {
        switch npc.role {
        case .keeper, .hermit, .explorer, .traveler:
            return "\(npc.name) · \(npc.role.label(feminine: npc.feminine))"
        default:
            return "\(npc.name) · \(npc.role.label(feminine: npc.feminine)) de \(villageName)"
        }
    }

    func draw(_ batch: ObjectBatch, frustum: Frustum, camera: float3, time: Float, night: Float = 0) {
        for n in npcs {
            let dist = simd_distance(n.position, camera)
            guard dist < 220, frustum.intersects(center: n.position + float3(0, 1, 0), radius: 1.2) else { continue }
            var pose: CharacterPose
            if n.speed > 2.2 { pose = .run }
            else if n.speed > 0.3 { pose = .walk }
            else if n.waveTimer > 0 { pose = .wave }
            else {
                switch n.activity {
                case .work: pose = .work
                case .fish: pose = .fish
                case .sit: pose = .sit
                case .dance: pose = n.role == .musician ? .dance : (sin(time * 0.5 + n.seed) > 0.7 ? .cheer : .dance)
                case .play: pose = .cheer
                default: pose = .idle
                }
            }
            let t = time + n.seed
            let hand = rigs[n.rig].draw(batch, position: n.position, yaw: n.yaw, pose: pose, phase: n.phase, time: t,
                                        scale: n.scale, shadows: dist < 90)
            if n.item != .none && n.item.rawValue < items.count {
                let mesh = items[n.item.rawValue]
                if mesh >= 0 {
                    if n.item == .lantern {
                        batch.add(mesh, hand, tint: float4(1, 1, 1, night > 0.3 ? 1.5 : 0), castsShadow: false)
                    } else {
                        batch.add(mesh, hand, castsShadow: dist < 60)
                    }
                }
            }
        }
    }
}
