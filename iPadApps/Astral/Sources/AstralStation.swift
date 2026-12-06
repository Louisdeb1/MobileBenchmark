import SwiftUI

/// Docked screen: market, contracts, shipyard and the bar's rumours.
struct StationView: View {
    let game: AstralGame
    @ObservedObject var hud: AstralHUDState
    @State private var tab: Tab = ShotMode.index == 8 || ShotMode.index == 9 ? .hangar : .market

    enum Tab: String, CaseIterable, Identifiable {
        case market = "Marché"
        case contracts = "Contrats"
        case shipyard = "Chantier"
        case hangar = "Hangar"
        case bar = "Comptoir"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .market: return "chart.line.uptrend.xyaxis"
            case .contracts: return "doc.text.fill"
            case .shipyard: return "wrench.and.screwdriver.fill"
            case .hangar: return "airplane"
            case .bar: return "cup.and.saucer.fill"
            }
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if let info = hud.station {
                VStack(spacing: 14) {
                    header(info)
                    Picker("Section", selection: $tab) {
                        ForEach(Tab.allCases) { t in
                            Label(t.rawValue, systemImage: t.symbol).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 720)
                    if let notice = hud.notice {
                        Text(notice)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.white.opacity(0.12), in: Capsule())
                            .transition(.opacity)
                    }
                    ScrollView {
                        Group {
                            switch tab {
                            case .market: MarketPanel(game: game, info: info, cargoFree: hud.cargoMax - hud.cargoUsed)
                            case .contracts: ContractsPanel(game: game, info: info)
                            case .shipyard: ShipyardPanel(game: game, info: info, credits: hud.credits)
                            case .hangar: HangarPanel(game: game, info: info, credits: hud.credits)
                            case .bar: BarPanel(info: info, fragments: hud.fragments)
                            }
                        }
                        .padding(.bottom, 12)
                    }
                    .scrollIndicators(.hidden)
                    // Screenshot 9 opens on the paint shop, at the bottom of the hangar.
                    .defaultScrollAnchor(ShotMode.index == 9 ? .bottom : nil)
                    Button {
                        game.undock()
                    } label: {
                        Label("Décoller", systemImage: "airplane.departure")
                            .font(.title3.weight(.semibold))
                            .frame(width: 260, height: 52)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.black)
                    .background(Color.white.opacity(0.92), in: Capsule())
                }
                .padding(24)
                .frame(maxWidth: 980)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
                .padding(.vertical, 26)
                .padding(.horizontal, 30)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.2), value: hud.notice)
    }

    private func header(_ info: StationInfo) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(info.name)
                    .font(.system(size: 34, weight: .light, design: .serif))
                Text("\(info.kind) · système \(info.systemName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(info.blurb)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Label(formatCredits(hud.credits), systemImage: "creditcard.fill")
                    .font(.title3.monospacedDigit().weight(.semibold))
                Label("Soute \(hud.cargoUsed)/\(hud.cargoMax)", systemImage: "shippingbox.fill")
                    .font(.subheadline.monospacedDigit())
                Label("Coque \(info.hullPercent) %", systemImage: "hexagon.fill")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(info.hullPercent < 50 ? .orange : .white)
            }
        }
    }
}

// MARK: Market

struct MarketPanel: View {
    let game: AstralGame
    let info: StationInfo
    let cargoFree: Int

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Marchandise").frame(maxWidth: .infinity, alignment: .leading)
                Text("Stock").frame(width: 60, alignment: .trailing)
                Text("Achat").frame(width: 100, alignment: .trailing)
                Text("Vente").frame(width: 100, alignment: .trailing)
                Text("Soute").frame(width: 60, alignment: .trailing)
                Color.clear.frame(width: 250, height: 1)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            ForEach(info.market) { row in
                MarketRowView(game: game, row: row)
            }
            Text("Les stations vendent bon marché ce qu'elles produisent et paient cher ce qui leur manque. Les prix reviennent à la normale en une dizaine de minutes.".frenchSpacing)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        }
    }
}

struct MarketRowView: View {
    let game: AstralGame
    let row: MarketRow

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                Image(systemName: row.good.symbol)
                    .frame(width: 22)
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.good.name).font(.subheadline.weight(.semibold))
                    if row.produced {
                        Text("Produit ici").font(.caption2).foregroundStyle(.green)
                    } else if row.wanted {
                        Text("Très demandé").font(.caption2).foregroundStyle(.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(row.stock)").frame(width: 60, alignment: .trailing)
            Text(formatCredits(row.buy)).frame(width: 100, alignment: .trailing)
            Text(formatCredits(row.sell)).frame(width: 100, alignment: .trailing)
                .foregroundStyle(row.wanted ? .orange : .white)
            Text("\(row.held)").frame(width: 60, alignment: .trailing)
                .foregroundStyle(row.held > 0 ? Color.white : Color.secondary)
            HStack(spacing: 6) {
                TradeButton(title: "+1", enabled: row.stock > 0) { game.buy(row.good, quantity: 1) }
                TradeButton(title: "+10", enabled: row.stock > 0) { game.buy(row.good, quantity: 10) }
                TradeButton(title: "−1", enabled: row.held > 0) { game.sell(row.good, quantity: 1) }
                TradeButton(title: "Tout", enabled: row.held > 0) { game.sell(row.good, quantity: row.held) }
            }
            .frame(width: 250, alignment: .trailing)
        }
        .font(.subheadline.monospacedDigit())
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct TradeButton: View {
    var title: String
    var enabled: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .frame(minWidth: 52, minHeight: 34)
        }
        .buttonStyle(.plain)
        .background(.white.opacity(enabled ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(enabled ? Color.white : Color.secondary)
        .disabled(!enabled)
    }
}

// MARK: Contracts

struct ContractsPanel: View {
    let game: AstralGame
    let info: StationInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Au tableau")
                .font(.headline)
            if info.offers.isEmpty {
                Text("Plus aucune offre pour aujourd'hui. Repassez après un tour dans le système.".frenchSpacing)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(info.offers) { m in
                MissionCard(mission: m) {
                    Button("Accepter") { game.accept(m) }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                }
            }
            Text("En cours (\(info.active.count)/6)")
                .font(.headline)
                .padding(.top, 8)
            if info.active.isEmpty {
                Text("Aucun contrat en cours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(info.active) { m in
                MissionCard(mission: m) {
                    Button("Abandonner", role: .destructive) { game.abandon(m) }
                        .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MissionCard<Actions: View>: View {
    let mission: Mission
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: mission.kind.symbol)
                .font(.title2)
                .foregroundStyle(.orange)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(mission.kind.label.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(.orange)
                    Text("· \(Galaxy.systems[mission.system].name)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(mission.title.frenchSpacing)
                    .font(.subheadline.weight(.semibold))
                Text(mission.detail.frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Text(formatCredits(mission.reward))
                    .font(.headline.monospacedDigit())
                actions()
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: Shipyard

struct ShipyardPanel: View {
    let game: AstralGame
    let info: StationInfo
    let credits: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "hexagon.fill")
                    .font(.title2)
                    .foregroundStyle(info.hullPercent < 50 ? .orange : .green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Coque à \(info.hullPercent) %")
                        .font(.headline)
                    Text(info.repairCost > 0 ? "Réparation complète : \(formatCredits(info.repairCost))" : "Aucun dégât à réparer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Réparer") { game.repair() }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(info.repairCost == 0)
            }
            .padding(14)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

            Text("Améliorations \(info.shipOf)")
                .font(.headline)
                .padding(.top, 6)
            ForEach(info.upgrades) { u in
                UpgradeRowView(row: u, affordable: (u.price ?? .max) <= credits) { game.buyUpgrade(u.kind) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UpgradeRowView: View {
    let row: UpgradeRow
    let affordable: Bool
    var buy: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: row.kind.symbol)
                .font(.title3)
                .foregroundStyle(.cyan)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(row.kind.name).font(.subheadline.weight(.semibold))
                    HStack(spacing: 3) {
                        ForEach(0...UpgradeKind.maxLevel, id: \.self) { l in
                            Circle()
                                .fill(l <= row.level ? Color.cyan : Color.white.opacity(0.2))
                                .frame(width: 7, height: 7)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Niveau \(row.level + 1) sur \(UpgradeKind.maxLevel + 1)")
                }
                Text("Actuel : \(row.current)".frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let next = row.next {
                    Text("Suivant : \(next)".frenchSpacing)
                        .font(.footnote)
                        .foregroundStyle(.cyan.opacity(0.9))
                }
            }
            Spacer()
            if let price = row.price {
                Button {
                    buy()
                } label: {
                    Text(formatCredits(price))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .tint(affordable ? .cyan : .gray)
            } else {
                Text("Niveau max")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: Bar

struct BarPanel: View {
    let info: StationInfo
    let fragments: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let rumor = info.rumor {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Une rumeur au comptoir", systemImage: "ear.fill")
                        .font(.headline)
                        .foregroundStyle(Color(red: 0.45, green: 1, blue: 0.9))
                    Text("« \(rumor) »")
                        .font(.system(.body, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                    if let relic = info.rumorRelic {
                        Text("Ajouté à la carte : \(relic)".frenchSpacing)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            } else {
                Text("Personne n'a de nouvelle histoire à raconter aujourd'hui.".frenchSpacing)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Les Veilleurs")
                    .font(.headline)
                Text(lore.frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Fragments réunis : \(fragments) sur 5".frenchSpacing)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(red: 0.45, green: 1, blue: 0.9))
            }
            .padding(16)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lore: String {
        "Les dockers parlent d'épaves trop anciennes pour figurer dans les registres, semées entre Aube et Lanterne. Chacune garderait un fragment d'une carte. Réunies, elles ouvriraient la porte scellée de Lanterne, celle qui mène au Cœur."
    }
}
