import SwiftUI

/// The bag: what is carried, what can be made with it, and the open chest when there is one.
struct BagView: View {
    let game: RefugeGame
    @ObservedObject var hud: RefugeHUDState

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 130), spacing: 10)]

    var body: some View {
        ZStack {
            // Tapping outside the panel closes it; VoiceOver uses the explicit close button instead.
            Button { game.closeOverlay() } label: {
                Color.black.opacity(0.55).ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 18) {
                inventoryColumn
                Divider().overlay(Color.white.opacity(0.2))
                if hud.chestID != nil { chestColumn } else { craftingColumn }
            }
            .padding(24)
            .frame(maxWidth: 1080, maxHeight: 700)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            .overlay(alignment: .topTrailing) {
                Button("Fermer", systemImage: "xmark.circle.fill") { game.closeOverlay() }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(14)
            }
            .padding(30)
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: Inventory

    private var inventoryColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sac")
                .font(.system(.largeTitle, design: .serif))
            HStack(spacing: 16) {
                VitalBar(symbol: "heart.fill", label: "Santé", value: hud.health, color: .red)
                VitalBar(symbol: "fork.knife", label: "Faim", value: hud.food, color: .orange)
                VitalBar(symbol: "flame.fill", label: "Chaleur", value: hud.warmth, color: .yellow)
            }
            .frame(maxWidth: 420)
            Text(hud.chestID != nil ? "Touche un objet pour le ranger dans le coffre." : "Touche un objet pour le manger, l'équiper ou l'enfiler.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ScrollView {
                if hud.stacks.isEmpty {
                    Text("Le sac est vide. Ramasse des branches, des cailloux et des fibres sur la plage.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 20)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(hud.stacks) { stack in
                            ItemCell(stack: stack, action: actionLabel(stack.item), highlighted: isActive(stack.item)) {
                                if hud.chestID != nil { game.moveToChest(stack.item) } else { tap(stack.item) }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isActive(_ item: Item) -> Bool {
        (item == .furCoat && hud.coat) || (item.isTool && hud.equipped == item)
    }

    private func actionLabel(_ item: Item) -> String? {
        if hud.chestID != nil { return "Ranger" }
        if item.isTool { return hud.equipped == item ? "En main" : "Prendre en main" }
        switch item {
        case .furCoat: return hud.coat ? "Retirer" : "Enfiler"
        case .bandage: return "Se soigner"
        default: return item.food > 0 ? "Manger" : nil
        }
    }

    private func tap(_ item: Item) {
        if item.isTool {
            game.equip(hud.equipped == item ? nil : item)
        } else {
            game.use(item)
        }
    }

    // MARK: Chest

    private var chestColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Coffre")
                .font(.system(.largeTitle, design: .serif))
            Text("Touche un objet pour le reprendre.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ScrollView {
                if hud.chest.isEmpty {
                    Text("Le coffre est vide.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 20)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(hud.chest) { stack in
                            ItemCell(stack: stack, action: "Prendre", highlighted: false) { game.takeFromChest(stack.item) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Crafting

    private var craftingColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fabriquer")
                .font(.system(.largeTitle, design: .serif))
            Text(stationsText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Recipes.all) { recipe in
                        RecipeRow(recipe: recipe, enabled: game.canCraft(recipe), stationReady: stationReady(recipe),
                                  have: { game.count($0) }) {
                            game.craft(recipe)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stationReady(_ recipe: Recipe) -> Bool {
        guard let station = recipe.station else { return true }
        return hud.stations.contains(station)
    }

    private var stationsText: String {
        if hud.stations.isEmpty { return "À la main. Les feux, l'établi et le four débloquent d'autres recettes quand tu es à côté." }
        let names = [Recipe.Station.campfire, .workbench, .furnace].filter { hud.stations.contains($0) }.map(\.rawValue.localizedLowercase)
        return "À côté de toi : " + names.joined(separator: ", ") + "."
    }
}

struct ItemCell: View {
    var stack: ItemStack
    var action: String?
    var highlighted: Bool
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Image(systemName: stack.item.symbol)
                    .font(.system(size: 24))
                    .frame(height: 30)
                Text(stack.item.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text("× \(stack.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let action {
                    Text(action)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 112)
            .background(highlighted ? Color.orange.opacity(0.3) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(highlighted ? Color.orange : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(action ?? "")
    }
}

struct RecipeRow: View {
    var recipe: Recipe
    var enabled: Bool
    var stationReady: Bool
    var have: (Item) -> Int
    var onCraft: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: recipe.output.symbol)
                .font(.system(size: 22))
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.count > 1 ? "\(recipe.output.name) × \(recipe.count)" : recipe.output.name)
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(recipe.cost.indices, id: \.self) { i in
                        let item = recipe.cost[i].0, n = recipe.cost[i].1
                        Text("\(n) \(item.name.lowercased())")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(have(item) >= n ? Color.white.opacity(0.75) : Color.red)
                    }
                }
                if let station = recipe.station, !stationReady {
                    Text("Près d'un \(station == .furnace ? "four" : (station == .workbench ? "établi" : "feu de camp"))")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Button("Fabriquer", action: onCraft)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(!enabled)
        }
        .padding(10)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}
