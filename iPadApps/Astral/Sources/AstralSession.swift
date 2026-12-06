import Foundation
import SwiftUI
import simd

/// sRGB colour from a hex value, for SwiftUI.
func uiColor(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
}

/// Game sessions, stations, contracts, the map and the HUD snapshot.
extension AstralGame {

    // MARK: Sessions

    func newGame() {
        AstralSave.erase()
        save = AstralSave()
        save.started = true
        player.alive = true
        applyStats(refill: true)
        npcs.removeAll()
        bolts.removeAll()
        loot.removeAll()
        clearWeapons()
        audio.confirm()
        let begin = { [weak self] in
            guard let self, let sys = self.system else { return }
            let axis = sys.stationAxis[0]
            self.player.position = self.dockTarget(0, sys: sys) + d3(axis) * 1800
            self.player.orientation = simd_quatf.looking(-axis)
            self.player.velocity = -axis * 40
            self.camOrientation = self.player.orientation
            self.previousPosition = self.player.position
            self.throttleSet = 0.15
            self.docked = nil
            self.navKind = 1
            self.navIndex = 0
            self.hud.overlay = .none
            self.showToast("Bienvenue à bord de l'Alcyon",
                           "Port-Aube est droit devant. Son marché rachète le minerai de la ceinture de Vey.",
                           symbol: "sparkles", tone: .lore)
            self.showToast("Pilotage", "Joystick à gauche pour diriger, curseur de poussée à droite. La carte choisit les destinations.",
                           symbol: "gamecontroller.fill")
            self.storeSave()
        }
        if system?.index == Galaxy.startSystem {
            begin()
        } else {
            switchSystem(to: Galaxy.startSystem, then: begin)
        }
    }

    func continueGame() {
        guard let sys = system else { return }
        applyStats(refill: false)
        player.alive = true
        player.hull = min(max(save.hull, 1), player.maxHull)
        player.shield = player.maxShield
        navKind = save.navKind
        navIndex = save.navIndex
        for i in save.missions.indices { save.missions[i].spawned = false }
        let p = save.position
        if p.count == 3, p.allSatisfy({ $0.isFinite }) {
            player.position = double3(p[0], p[1], p[2])
        } else {
            player.position = dockTarget(0, sys: sys) + d3(sys.stationAxis[0]) * 400
        }
        let o = save.orientation
        if o.count == 4, o.allSatisfy({ $0.isFinite }) {
            player.orientation = simd_normalize(simd_quatf(ix: o[0], iy: o[1], iz: o[2], r: o[3]))
        }
        player.velocity = .zero
        throttleSet = 0
        docked = nil
        camOrientation = player.orientation
        previousPosition = player.position
        hud.overlay = .none
        audio.confirm()
        showToast(sys.def.name, "Reprise du vol", symbol: "play.fill")
    }

    func returnToTitle() {
        storeSave()
        autopilot = false
        cruiseState = 0
        docked = nil
        hud.station = nil
        hud.overlay = .title
    }

    /// Bakes another system behind the loading screen, then runs `completion`.
    func switchSystem(to index: Int, then completion: @escaping () -> Void) {
        guard let r = renderer else { return }
        hud.overlay = .loading
        hud.loadingText = "Cap sur \(Galaxy.systems[index].name)…"
        DispatchQueue.global(qos: .userInitiated).async {
            let baked = Self.bake(system: index, renderer: r)
            DispatchQueue.main.async {
                self.install(baked)
                completion()
            }
        }
    }

    func respawn() {
        save.credits -= save.credits / 10
        save.cargo = Array(repeating: 0, count: Good.allCases.count)
        for i in save.missions.indices { save.missions[i].spawned = false }
        player.alive = true
        applyStats(refill: true)
        npcs.removeAll()
        bolts.removeAll()
        loot.removeAll()
        clearWeapons()
        var s = save.lastStation.first ?? 0
        var st = save.lastStation.count > 1 ? save.lastStation[1] : 0
        if !Galaxy.systems.indices.contains(s) || !Galaxy.systems[s].stations.indices.contains(st) {
            s = Galaxy.startSystem
            st = 0
        }
        if system?.index == s {
            dock(at: st)
        } else {
            switchSystem(to: s) { [weak self] in self?.dock(at: st) }
        }
    }

    func storeSave() {
        guard save.started, let sys = system else { return }
        save.system = sys.index
        var pos = player.position
        var rot = player.orientation
        if let i = docked ?? dockingStation, sys.stationAxis.indices.contains(i) {
            pos = dockTarget(i, sys: sys) + d3(sys.stationAxis[i]) * 200
            rot = simd_quatf.looking(sys.stationAxis[i])
        }
        save.position = [pos.x, pos.y, pos.z]
        save.orientation = [rot.imag.x, rot.imag.y, rot.imag.z, rot.real]
        save.hull = player.alive ? player.hull : player.maxHull
        save.navKind = navKind
        save.navIndex = navIndex
        save.store()
        hud.hasSave = true
    }

    // MARK: Stations

    private func marketKey(_ sys: StarSystem, _ i: Int) -> String { Market.key(system: sys.index, station: i) }
    private func marketSeed(_ sys: StarSystem, _ i: Int) -> Int { sys.index * 31 + i }

    private func market(_ sys: StarSystem, _ i: Int) -> StationMarket {
        save.markets[marketKey(sys, i)] ?? Market.initial(kind: sys.def.stations[i].kind, seed: marketSeed(sys, i))
    }

    func dock(at i: Int) {
        guard let sys = system, sys.def.stations.indices.contains(i) else { return }
        docked = i
        dockingStation = nil
        autopilot = false
        cruiseState = 0
        cruiseSpeed = 0
        player.velocity = .zero
        player.shield = player.maxShield
        bolts.removeAll()
        missiles.removeAll()
        world.interrupt()
        lockShip = nil
        lockProgress = 0
        missileWarningActive = false
        hud.callout = nil
        npcs.removeAll { $0.faction == .pirate && $0.missionID == nil }
        hud.toast = nil
        toastQueue.removeAll()
        titleAngle = 0
        let st = sys.def.stations[i]
        if navKind == 1 && navIndex == i { navKind = -1 }
        if st.kind == .ancient {
            save.ended = true
            hud.summary = endingSummary()
            hud.overlay = .ending
            audio.relic()
            storeSave()
            return
        }
        save.lastStation = [sys.index, i]
        let key = marketKey(sys, i)
        save.visits[key, default: 0] += 1
        var m = market(sys, i)
        let elapsed = save.playTime - (save.marketTime[key] ?? save.playTime)
        Market.relax(&m, kind: st.kind, seconds: elapsed)
        save.markets[key] = m
        save.marketTime[key] = save.playTime
        hud.notice = nil
        completeContracts(at: i, sys: sys)
        if missileCount < missileCapacity {
            save.missileStock = missileCapacity
            let line = "Soute à missiles rechargée : \(missileCapacity) missiles.".frenchSpacing
            hud.notice = [hud.notice, line].compactMap { $0 }.joined(separator: "\n")
        }
        learnRumor(sys)
        let active = Set(save.missions.map(\.title))
        let leviathanGone = save.leviathanDefeated ?? false
        stationOffers = Contracts.offers(system: sys.index, station: i, visit: save.visits[key] ?? 0, cargo: stats.cargo)
            .filter { !active.contains($0.title) && !(leviathanGone && $0.targetName == Contracts.leviathanName) }
        refreshStation()
        hud.overlay = .station
        storeSave()
    }

    func undock() {
        guard let sys = system, let i = docked else { return }
        let axis = sys.stationAxis[i]
        player.position = dockTarget(i, sys: sys) + d3(axis) * 150
        player.orientation = simd_quatf.looking(axis)
        player.velocity = axis * 80
        camOrientation = player.orientation
        previousPosition = player.position
        throttleSet = 0.35
        docked = nil
        hud.station = nil
        hud.notice = nil
        hud.overlay = .none
        audio.dock()
        storeSave()
    }

    private func completeContracts(at i: Int, sys: StarSystem) {
        var notes: [String] = []
        for k in save.missions.indices.reversed() {
            let m = save.missions[k]
            guard m.system == sys.index, m.station == i else { continue }
            switch m.kind {
            case .courier:
                pay(m)
                removeMission(at: k)
                notes.append("Livraison remise : +\(formatCredits(m.reward))")
            case .supply:
                guard let g = m.good else { continue }
                if save.cargo[g.rawValue] >= m.quantity {
                    save.cargo[g.rawValue] -= m.quantity
                    pay(m)
                    removeMission(at: k)
                    notes.append("\(m.quantity) \(g.name.lowercased()) livrés : +\(formatCredits(m.reward))")
                } else {
                    notes.append("Il manque \(m.quantity - save.cargo[g.rawValue]) \(g.name.lowercased()) pour remplir le contrat.")
                }
            case .bounty:
                break
            }
        }
        if !notes.isEmpty { hud.notice = notes.joined(separator: "\n").frenchSpacing }
    }

    private func pay(_ m: Mission) {
        save.credits += m.reward
        save.earned += m.reward
        audio.cash()
    }

    /// Each visit can reveal one rumour: this system's relic first, then a neighbour's.
    private func learnRumor(_ sys: StarSystem) {
        stationRumor = nil
        let candidates = ([sys.index] + Galaxy.neighbours(sys.index)).filter {
            Galaxy.systems[$0].relic != nil && !save.fragments.contains($0) && !save.rumors.contains($0)
        }
        guard let s = candidates.first, let relic = Galaxy.systems[s].relic else { return }
        save.rumors.append(s)
        stationRumor = (relic.rumor, "\(relic.name) · \(Galaxy.systems[s].name)")
    }

    func refreshStation() {
        guard let sys = system, let i = docked, sys.def.stations.indices.contains(i) else {
            hud.station = nil
            return
        }
        let st = sys.def.stations[i]
        let m = market(sys, i)
        let seed = marketSeed(sys, i)
        let rows = Good.allCases.map { g -> MarketRow in
            let q = Market.quote(g, kind: st.kind, market: m, seed: seed)
            return MarketRow(good: g, buy: q.buy, sell: q.sell, stock: q.stock, held: save.cargo[g.rawValue],
                             produced: q.produced, wanted: q.wanted)
        }
        let hullModel = currentHull
        let ups = UpgradeKind.allCases.map { k -> UpgradeRow in
            let level = k.rawValue < save.upgrades.count ? save.upgrades[k.rawValue] : 0
            let next: Int? = level < UpgradeKind.maxLevel ? level + 1 : nil
            return UpgradeRow(kind: k, level: level, price: next.map { k.price(toLevel: $0) },
                              current: k.summary(level: level, hull: hullModel), next: next.map { k.summary(level: $0, hull: hullModel) })
        }
        var info = StationInfo(
            name: st.name, kind: st.kind.label, blurb: st.blurb.frenchSpacing, systemName: sys.def.name,
            market: rows, upgrades: ups,
            repairCost: Int(((player.maxHull - player.hull) * 6).rounded(.up)),
            hullPercent: Int((player.hull / max(player.maxHull, 1) * 100).rounded()),
            offers: stationOffers, active: save.missions,
            rumor: stationRumor?.text.frenchSpacing, rumorRelic: stationRumor?.title,
            canTrade: true)
        info.hulls = hangarRows()
        info.liveries = liveryRows()
        info.shipOf = hullModel.ofName
        hud.station = info
    }

    private func notice(_ text: String, ok: Bool) {
        hud.notice = text.frenchSpacing
        if ok { audio.cash() } else { audio.deny() }
    }

    func buy(_ g: Good, quantity: Int) {
        guard let sys = system, let i = docked else { return }
        var m = market(sys, i)
        let q = Market.quote(g, kind: sys.def.stations[i].kind, market: m, seed: marketSeed(sys, i))
        let space = stats.cargo - save.cargoCount
        let n = min(quantity, space, save.credits / max(q.buy, 1), m.stock[g.rawValue])
        guard n > 0 else {
            if space <= 0 { notice("La soute est pleine.", ok: false) }
            else if m.stock[g.rawValue] <= 0 { notice("Plus de \(g.name.lowercased()) en stock ici.", ok: false) }
            else { notice("Crédits insuffisants.", ok: false) }
            refreshStation()
            return
        }
        save.credits -= n * q.buy
        save.cargo[g.rawValue] += n
        m.stock[g.rawValue] -= n
        m.pressure[g.rawValue] = min(1.6, m.pressure[g.rawValue] * pow(1.012, Double(n)))
        save.markets[marketKey(sys, i)] = m
        notice("Acheté : \(n) × \(g.name.lowercased()) pour \(formatCredits(n * q.buy)).", ok: true)
        refreshStation()
    }

    func sell(_ g: Good, quantity: Int) {
        guard let sys = system, let i = docked else { return }
        var m = market(sys, i)
        let q = Market.quote(g, kind: sys.def.stations[i].kind, market: m, seed: marketSeed(sys, i))
        let n = min(quantity, save.cargo[g.rawValue])
        guard n > 0 else { return }
        save.credits += n * q.sell
        save.earned += n * q.sell
        save.cargo[g.rawValue] -= n
        m.stock[g.rawValue] += n
        m.pressure[g.rawValue] = max(0.55, m.pressure[g.rawValue] * pow(0.988, Double(n)))
        save.markets[marketKey(sys, i)] = m
        notice("Vendu : \(n) × \(g.name.lowercased()) pour \(formatCredits(n * q.sell)).", ok: true)
        refreshStation()
    }

    func buyUpgrade(_ k: UpgradeKind) {
        guard docked != nil, k.rawValue < save.upgrades.count else { return }
        let level = save.upgrades[k.rawValue]
        guard level < UpgradeKind.maxLevel else { return }
        let price = k.price(toLevel: level + 1)
        guard save.credits >= price else {
            notice("Il vous manque \(formatCredits(price - save.credits)).", ok: false)
            return
        }
        let oldHull = player.maxHull
        save.credits -= price
        save.upgrades[k.rawValue] += 1
        applyStats(refill: false)
        player.hull += player.maxHull - oldHull
        player.shield = player.maxShield
        notice("\(k.name) niveau \(level + 2) installé.", ok: true)
        audio.confirm()
        refreshStation()
        storeSave()
    }

    func repair() {
        guard docked != nil else { return }
        let missing = player.maxHull - player.hull
        guard missing > 0.5 else { return }
        let cost = Int((missing * 6).rounded(.up))
        if save.credits >= cost {
            save.credits -= cost
            player.hull = player.maxHull
            notice("Coque réparée pour \(formatCredits(cost)).", ok: true)
        } else if save.credits > 0 {
            let fixed = Float(save.credits) / 6
            player.hull += fixed
            notice("Réparation partielle : vos \(formatCredits(save.credits)) ont suffi pour \(Int(fixed)) points.", ok: true)
            save.credits = 0
        } else {
            notice("Crédits insuffisants pour réparer.", ok: false)
        }
        refreshStation()
    }

    func accept(_ mission: Mission) {
        guard save.missions.count < 6 else {
            notice("Six contrats au maximum : terminez-en un d'abord.", ok: false)
            return
        }
        save.missions.append(mission)
        stationOffers.removeAll { $0.id == mission.id }
        if navKind < 0 {
            navKind = 4
            navIndex = save.missions.count - 1
        }
        hud.notice = "Contrat accepté : \(mission.title).".frenchSpacing
        audio.confirm()
        refreshStation()
    }

    func abandon(_ mission: Mission) {
        guard let k = save.missions.firstIndex(where: { $0.id == mission.id }) else { return }
        removeMission(at: k)
        npcs.removeAll { $0.missionID == mission.id }
        hud.notice = "Contrat abandonné.".frenchSpacing
        audio.click()
        refreshStation()
    }

    func endingSummary() -> String {
        let visited = Set(save.visited).count
        var lines = [
            "Temps de vol : \(formatDuration(save.playTime))",
            "Systèmes visités : \(visited) sur \(Galaxy.systems.count)",
            "Pirates abattus : \(save.kills)",
            "Crédits gagnés : \(formatCredits(save.earned))",
            "Remorquages : \(save.deaths)",
        ]
        if save.leviathanDefeated ?? false { lines.append("Le Léviathan : envoyé par le fond") }
        return lines.joined(separator: "\n").frenchSpacing
    }

    // MARK: Map

    func openMap() {
        guard let sys = system else { return }
        hud.map = buildMap(sys)
        hud.overlay = .map
        audio.click()
    }

    func closeMap(engage: Bool) {
        hud.overlay = .none
        if engage, let sys = system, !autopilot { toggleAutopilot(sys: sys) }
    }

    func chooseNav(kind: Int, index: Int) {
        setNav(kind: kind, index: index)
        if let sys = system { hud.map = buildMap(sys) }
    }

    /// Points the navigation at the gate leading towards another system.
    func plotRoute(to target: Int) {
        guard let sys = system, let route = Galaxy.route(from: sys.index, to: target), let next = route.first,
              let gi = sys.def.gates.firstIndex(where: { $0.target == next }) else { return }
        chooseNav(kind: 2, index: gi)
    }

    func buildMap(_ sys: StarSystem) -> MapInfo {
        var items: [MapItem] = []
        if let s = sys.def.star {
            items.append(MapItem(id: "star", kind: .star, name: s.name, detail: "Étoile", x: 0, z: 0, radius: s.radius,
                                 color: uiColor(s.color), navKind: -1, navIndex: 0, locked: false))
        }
        if let h = sys.def.hole {
            items.append(MapItem(id: "hole", kind: .hole, name: h.name, detail: "Trou noir", x: 0, z: 0, radius: h.rs * Double(h.diskOuter),
                                 color: Color(red: 1, green: 0.7, blue: 0.4), navKind: -1, navIndex: 0, locked: false))
        }
        for (i, b) in sys.def.bodies.enumerated() {
            let p = sys.bodyPos[i]
            items.append(MapItem(id: "b\(i)", kind: b.parent == nil ? .planet : .moon, name: b.name, detail: b.kind.label,
                                 x: p.x, z: p.z, radius: b.radius, color: uiColor(b.atmosphere ?? b.palette.first ?? 0x888888),
                                 navKind: 0, navIndex: i, locked: false))
        }
        for (i, s) in sys.def.stations.enumerated() {
            let p = sys.stationPos[i]
            items.append(MapItem(id: "s\(i)", kind: .station, name: s.name, detail: s.kind.label, x: p.x, z: p.z, radius: 0,
                                 color: uiColor(s.kind.accent), navKind: 1, navIndex: i, locked: false))
        }
        for (i, g) in sys.def.gates.enumerated() {
            let p = sys.gatePos[i]
            let locked = isLocked(gate: i, sys: sys)
            items.append(MapItem(id: "g\(i)", kind: .gate, name: "Porte vers \(Galaxy.systems[g.target].name)",
                                 detail: locked ? "Scellée · \(save.fragments.count)/5 fragments" : "Porte de saut",
                                 x: p.x, z: p.z, radius: 0, color: locked ? .red : .cyan, navKind: 2, navIndex: i, locked: locked))
        }
        if let p = sys.relicPos, let r = sys.def.relic {
            let found = save.fragments.contains(sys.index)
            if found || save.rumors.contains(sys.index) {
                items.append(MapItem(id: "relic", kind: .relic, name: r.name, detail: found ? "Fragment récupéré" : "Relique d'après une rumeur",
                                     x: p.x, z: p.z, radius: 0, color: Color(red: 0.4, green: 1, blue: 0.9), navKind: 3, navIndex: 0, locked: false))
            }
        }
        for (k, m) in save.missions.enumerated() where m.system == sys.index && m.kind == .bounty {
            guard let p = m.locationVector else { continue }
            items.append(MapItem(id: "m\(k)", kind: .mission, name: m.title, detail: "\(formatCredits(m.reward))",
                                 x: p.x, z: p.z, radius: 0, color: .orange, navKind: 4, navIndex: k, locked: false))
        }
        items += worldMapItems()
        let orbits = sys.def.bodies.filter { $0.parent == nil }.map(\.orbit)
        let fwd = player.forward
        var routeTarget: Int?
        if navKind == 4, save.missions.indices.contains(navIndex), save.missions[navIndex].system != sys.index {
            routeTarget = save.missions[navIndex].system
        }
        return MapInfo(systemName: sys.def.name, blurb: sys.def.blurb.frenchSpacing, items: items,
                       belts: sys.def.belts.map(\.radius), orbits: orbits,
                       playerX: player.position.x, playerZ: player.position.z,
                       playerHeading: Double(atan2(fwd.x, -fwd.z)),
                       current: sys.index, unlockedHeart: save.fragments.count >= 5,
                       visited: Set(save.visited), routeTarget: routeTarget)
    }

    /// Identifier of the current navigation target in the map's item list.
    var navItemID: String? {
        switch navKind {
        case 0: return "b\(navIndex)"
        case 1: return "s\(navIndex)"
        case 2: return "g\(navIndex)"
        case 3: return "relic"
        case 4: return "m\(navIndex)"
        case 5: return "w\(navIndex)"
        case 6: return "r\(navIndex)"
        default: return nil
        }
    }

    // MARK: HUD snapshot

    func publishHUD(r: SpaceRenderer, sys: StarSystem) {
        func set<T: Equatable>(_ kp: ReferenceWritableKeyPath<AstralHUDState, T>, _ v: T) {
            if hud[keyPath: kp] != v { hud[keyPath: kp] = v }
        }
        set(\.credits, save.credits)
        set(\.cargoUsed, save.cargoCount)
        set(\.cargoMax, stats.cargo)
        set(\.fragments, save.fragments.count)
        guard hud.overlay == .none else {
            set(\.markers, [])
            set(\.prompt, nil)
            set(\.missileWarning, false)
            set(\.boss, nil)
            set(\.race, nil)
            return
        }
        let speed = cruiseState == 2 ? cruiseSpeed : player.speed
        set(\.speed, speed.rounded())
        set(\.throttle, ((autopilot ? autoThrottle : throttleSet) * 100).rounded() / 100)
        set(\.cruise, cruiseState)
        set(\.cruiseCharge, (Double(cruiseCharge) * 50).rounded() / 50)
        set(\.cruiseBlock, cruiseBlockReason)
        set(\.boost, input.isHeld("boost") && boostEnergy > 0.05 && cruiseState == 0)
        set(\.boostLevel, (Double(boostEnergy) * 50).rounded() / 50)
        set(\.shield, (Double(player.shield / max(player.maxShield, 1)) * 100).rounded() / 100)
        set(\.hull, (Double(player.hull / max(player.maxHull, 1)) * 100).rounded() / 100)
        set(\.hurt, (Double(hurt) * 20).rounded() / 20)
        set(\.autopilot, autopilot)
        set(\.hostiles, hostileNear)
        set(\.prompt, dockingStation == nil ? currentPrompt : nil)
        set(\.missiles, missileCount)
        set(\.lockState, lockShip == nil ? 0 : (lockProgress >= 1 ? 2 : 1))
        set(\.missileWarning, missileWarningActive)
        set(\.hitMarker, (Double(hitMarker) * 10).rounded() / 10)
        set(\.killMarker, (Double(killMarker) * 10).rounded() / 10)
        set(\.boss, bossInfo())
        set(\.race, raceInfo())

        let nav = navTarget(sys: sys)
        if let nav {
            let d = simd_length(nav.position - player.position)
            let eta = speed > 5 ? formatDuration(d / Double(speed)) : "—"
            set(\.nav, NavInfo(name: nav.name, detail: nav.detail, distance: formatDistance(d), eta: eta, symbol: nav.symbol))
        } else {
            set(\.nav, nil)
        }
        set(\.markers, dockingStation == nil ? buildMarkers(r: r, sys: sys, nav: nav) : [])
        set(\.radar, buildRadar(sys: sys, nav: nav))
    }

    private func buildMarkers(r: SpaceRenderer, sys: StarSystem, nav: NavTarget?) -> [HUDMarker] {
        var markers: [HUDMarker] = []
        let cam = r.camera.position
        let size = viewSize
        func add(_ id: String, _ kind: HUDMarker.Kind, _ pos: double3, _ label: String, health: Double = -1, lock: Double = -1,
                 showDistance: Bool = true, offscreen: Bool) {
            let rel = f3(pos - cam)
            let dist = simd_length(pos - player.position)
            let distance = showDistance ? formatDistance(dist) : ""
            if let p = r.project(rel, size: size), p.x > 24, p.x < size.width - 24, p.y > 24, p.y < size.height - 24 {
                markers.append(HUDMarker(id: id, kind: kind, x: p.x, y: p.y, onScreen: true, angle: 0, label: label,
                                         distance: distance, health: health, lock: lock))
            } else if offscreen {
                let dir = r.screenDirection(rel)
                let cx = size.width / 2, cy = size.height / 2
                let x = cx + CGFloat(dir.x) * (cx - 70)
                let y = cy + CGFloat(dir.y) * (cy - 80)
                markers.append(HUDMarker(id: id, kind: kind, x: x, y: y, onScreen: false, angle: Double(atan2(dir.y, dir.x)),
                                         label: label, distance: distance, health: health, lock: lock))
            }
        }
        if let nav { add("nav", .target, nav.position, nav.name, offscreen: true) }
        let navStation = nav?.station
        let navGate = nav?.gate
        for (i, b) in sys.def.bodies.enumerated() {
            let d = simd_length(sys.bodyPos[i] - player.position)
            if d > b.radius * 1.6 && !(navKind == 0 && navIndex == i) { add("b\(i)", .body, sys.bodyPos[i], b.name, offscreen: false) }
        }
        for (i, s) in sys.def.stations.enumerated() where i != navStation {
            if simd_length(sys.stationPos[i] - player.position) < 600_000 { add("s\(i)", .station, sys.stationPos[i], s.name, offscreen: false) }
        }
        for (i, g) in sys.def.gates.enumerated() where i != navGate {
            if simd_length(sys.gatePos[i] - player.position) < 600_000 {
                add("g\(i)", .gate, sys.gatePos[i], "Porte · \(Galaxy.systems[g.target].name)", offscreen: false)
            }
        }
        if let p = sys.relicPos, let relic = sys.def.relic, !save.fragments.contains(sys.index), navKind != 3 {
            let known = save.rumors.contains(sys.index)
            if known || simd_length(p - player.position) < 20_000 {
                add("relic", .relic, p, known ? relic.name : "Signal inconnu", offscreen: false)
            }
        }
        for (k, m) in save.missions.enumerated() where m.kind == .bounty && m.system == sys.index && !m.spawned {
            if let p = m.locationVector, !(navKind == 4 && navIndex == k) { add("m\(k)", .mission, p, m.targetName, offscreen: false) }
        }
        var hostiles = 0
        for (k, s) in npcs.enumerated() where s.alive && s.faction.hostile(to: .player) {
            if simd_length(s.position - player.position) > 8000 || hostiles >= 10 { continue }
            hostiles += 1
            let health = Double((s.hull + s.shield) / max(s.maxHull + s.maxShield, 1))
            let lock: Double = s === lockShip ? (Double(lockProgress) * 20).rounded() / 20 : -1
            // Turrets ride the dreadnought: no distance of their own, and no arrow when off screen.
            let turret = s.role == .turret
            // The dreadnought's name is already on its health bar.
            let label = s.leader && s.role != .dreadnought ? s.name : ""
            add("h\(k)", .hostile, s.position, label, health: health, lock: lock, showDistance: !turret, offscreen: !turret)
        }
        for m in worldMarkers() { add(m.id, m.kind, m.position, m.label, offscreen: m.offscreen) }
        var shown = 0
        for (k, l) in loot.enumerated() where shown < 12 && simd_length(l.position - player.position) < 1500 {
            shown += 1
            add("l\(k)", .loot, l.position, "", offscreen: false)
        }
        return markers
    }

    private func buildRadar(sys: StarSystem, nav: NavTarget?) -> [RadarDot] {
        var dots: [RadarDot] = []
        let range: Float = 6000
        let inverse = player.orientation.inverse
        func dot(_ id: Int, _ kind: RadarDot.Kind, _ p: double3, clampToEdge: Bool) {
            let local = inverse.act(f3(p - player.position))
            var v = float2(local.x, -local.z) / range
            let l = simd_length(v)
            if l > 1 {
                if !clampToEdge { return }
                v /= l
            }
            dots.append(RadarDot(id: id, kind: kind, x: CGFloat(v.x), y: CGFloat(v.y), above: local.y > 0))
        }
        if let nav { dot(1, .target, nav.position, clampToEdge: true) }
        for (i, p) in sys.stationPos.enumerated() { dot(100 + i, .station, p, clampToEdge: false) }
        for (k, s) in npcs.enumerated() where s.alive {
            dot(1000 + k, s.faction.hostile(to: .player) ? .hostile : .friend, s.position, clampToEdge: s.faction == .pirate)
        }
        for (k, l) in loot.enumerated() where k < 30 { dot(3000 + k, .loot, l.position, clampToEdge: false) }
        for b in worldBlips() { dot(b.id, b.kind, b.position, clampToEdge: b.clamp) }
        var rocks = 0
        for (k, a) in field.asteroids.enumerated() where rocks < 40 {
            if simd_length_squared(a.position - player.position) < Double(range * range) {
                rocks += 1
                dot(5000 + k, .rock, a.position, clampToEdge: false)
            }
        }
        return dots
    }
}

extension AstralGame {
    func eraseSave() {
        AstralSave.erase()
        save = AstralSave()
        hud.hasSave = false
        docked = nil
        dockingStation = nil
        autopilot = false
        cruiseState = 0
        navKind = -1
        npcs.removeAll()
        bolts.removeAll()
        loot.removeAll()
        clearWeapons()
        hud.station = nil
        hud.overlay = .title
    }
}
