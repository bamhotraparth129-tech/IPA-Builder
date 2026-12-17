import SwiftUI
import SceneKit
import UIKit
import AVFoundation
import MultipeerConnectivity

// MARK: - Inventory & Equipment

enum ChestTransferChoice: CaseIterable, Hashable {
    case one, half, all
    var title: String {
        switch self { case .one: return "1"; case .half: return "½"; case .all: return "All" }
    }
}

struct ChestItemStack: Identifiable {
    let type: BlockType
    let count: Int
    var id: String { type.rawValue }
}

struct ChestStorageSheetView: View {
    @ObservedObject var world: VoxelWorldController
    let chestKey: String
    @Environment(\.dismiss) private var dismiss

    private var playerItems: [ChestItemStack] {
        BlockType.allCases.compactMap { type in
            let amount = world.count(for: type)
            return amount > 0 ? ChestItemStack(type: type, count: amount) : nil
        }.sorted { $0.type.rawValue < $1.type.rawValue }
    }

    private var storedItems: [ChestItemStack] {
        world.chestItems(for: chestKey).map { ChestItemStack(type: $0.0, count: $0.1) }
    }
    private var usedSlots: Int { storedItems.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Storage slots")
                        Spacer()
                        Text("\(usedSlots) / 27").font(.system(.body, design: .monospaced).bold())
                    }
                }
                Section("Chest contents") {
                    Text("Drop an inventory stack here to deposit it")
                        .font(.caption).foregroundStyle(.secondary)
                        .dropDestination(for: String.self) { payloads, _ in
                            handleDrop(payloads, intoChest: true)
                        }
                    if storedItems.isEmpty {
                        Text("This chest is empty.").foregroundStyle(.secondary)
                    }
                    ForEach(storedItems) { item in
                        HStack(spacing: 8) {
                            Image(uiImage: item.type.previewImage).interpolation(.none).resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.type.rawValue)
                                Text("\(item.count) / 64").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            transferButtons(type: item.type, count: item.count, toChest: false)
                        }
                        .draggable("chest:\(item.type.rawValue)")
                    }
                }
                Section("Your inventory") {
                    Text("Drop a chest stack here to withdraw it")
                        .font(.caption).foregroundStyle(.secondary)
                        .dropDestination(for: String.self) { payloads, _ in
                            handleDrop(payloads, intoChest: false)
                        }
                    if playerItems.isEmpty {
                        Text("Your inventory is empty.").foregroundStyle(.secondary)
                    }
                    ForEach(playerItems) { item in
                        HStack(spacing: 8) {
                            Image(uiImage: item.type.previewImage).interpolation(.none).resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.type.rawValue)
                                Text("\(item.count) / 64").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            transferButtons(type: item.type, count: item.count, toChest: true)
                        }
                        .draggable("player:\(item.type.rawValue)")
                    }
                }
            }
            .navigationTitle("Chest")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    private func handleDrop(_ payloads: [String], intoChest: Bool) -> Bool {
        guard let payload = payloads.first else { return false }
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let type = BlockType(rawValue: parts[1]) else { return false }
        if intoChest, parts[0] == "player" {
            world.transferToChest(type, amount: world.count(for: type), chestKey: chestKey)
            return true
        }
        if !intoChest, parts[0] == "chest" {
            let amount = world.chestItems(for: chestKey).first(where: { $0.0 == type })?.1 ?? 0
            world.transferFromChest(type, amount: amount, chestKey: chestKey)
            return true
        }
        return false
    }

    @ViewBuilder
    private func transferButtons(type: BlockType, count: Int, toChest: Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(ChestTransferChoice.allCases, id: \.self) { choice in
                Button(choice.title) {
                    let amount = world.transferAmount(for: count, choice: choice)
                    if toChest { world.transferToChest(type, amount: amount, chestKey: chestKey) }
                    else { world.transferFromChest(type, amount: amount, chestKey: chestKey) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}

struct BrewingSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Brewing stand") {
                    Text("Combine rare materials to brew useful survival potions. Healing is instant; other effects last for a limited time.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("Recipes") {
                    ForEach(PotionKind.allCases) { potion in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(potion.rawValue, systemImage: potion.symbol).font(.headline)
                                Spacer()
                                Text("Owned: \(world.potionCount(for: potion))").font(.caption).foregroundStyle(.secondary)
                            }
                            Text(potion.ingredients.map { "\($0.0.rawValue) ×\($0.1)  (have \(world.count(for: $0.0)))" }.joined(separator: "  •  "))
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Brew Potion") { world.brewPotion(potion) }
                                .buttonStyle(.borderedProminent)
                                .disabled(!world.canBrew(potion) || world.potionCount(for: potion) >= 64)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Brewing")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

enum InventoryTab: String, CaseIterable, Identifiable {
    case all = "All"
    case nature = "Nature"
    case stoneOre = "Stone & Ore"
    case woodBuild = "Build"
    case lightSpecial = "Redstone & Realms"
    case foodPotions = "Food & Potions"
    case gear = "Gear & XP"

    var id: String { rawValue }
}

private struct InventoryGridItem: Identifiable {
    let item: HotbarItem
    let count: Int
    var id: String { item.storageToken }
}

struct InventorySheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: InventoryTab = .all
    @State private var searchText: String = ""

    private let columns = Array(repeating: GridItem(.flexible(minimum: 48, maximum: 62), spacing: 6), count: 6)

    private var availableTabs: [InventoryTab] {
        if world.gameMode == .creative {
            return InventoryTab.allCases
        }
        return [.all, .foodPotions, .gear]
    }

    private var gridItems: [InventoryGridItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out: [InventoryGridItem] = []

        if selectedTab != .foodPotions && selectedTab != .gear {
            let blocks: [BlockType]
            if world.gameMode == .creative {
                switch selectedTab {
                case .all: blocks = BlockType.allCases
                case .nature: blocks = BlockType.allCases.filter { $0.category == .nature }
                case .stoneOre: blocks = BlockType.allCases.filter { $0.category == .stoneOre }
                case .woodBuild: blocks = BlockType.allCases.filter { $0.category == .woodBuild }
                case .lightSpecial: blocks = BlockType.allCases.filter { $0.category == .lightSpecial }
                case .foodPotions, .gear: blocks = []
                }
            } else {
                blocks = BlockType.allCases.filter { world.count(for: $0) > 0 }
            }
            for b in blocks {
                let item = HotbarItem.block(b)
                if query.isEmpty || item.displayName.lowercased().contains(query) {
                    out.append(InventoryGridItem(item: item, count: world.count(for: b)))
                }
            }
        }

        if selectedTab == .all || selectedTab == .foodPotions {
            for f in FoodKind.allCases {
                let c = world.foodCount(for: f)
                if world.gameMode == .creative || c > 0 {
                    let item = HotbarItem.food(f)
                    if query.isEmpty || item.displayName.lowercased().contains(query) {
                        out.append(InventoryGridItem(item: item, count: world.gameMode == .creative ? 64 : c))
                    }
                }
            }
            for p in PotionKind.allCases {
                let c = world.potionCount(for: p)
                if world.gameMode == .creative || c > 0 {
                    let item = HotbarItem.potion(p)
                    if query.isEmpty || item.displayName.lowercased().contains(query) {
                        out.append(InventoryGridItem(item: item, count: world.gameMode == .creative ? 64 : c))
                    }
                }
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Minecraft-style category tab strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(availableTabs) { tab in
                            Button {
                                selectedTab = tab
                            } label: {
                                Text(tab.rawValue)
                                    .font(.caption.weight(.heavy))
                                    .foregroundStyle(selectedTab == tab ? Color.black : Color.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(
                                        selectedTab == tab ? Color(red: 0.78, green: 0.78, blue: 0.78) : Color(white: 0.24),
                                        in: RoundedRectangle(cornerRadius: 5)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(selectedTab == tab ? Color.white : Color.black.opacity(0.6), lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(Color(white: 0.18))

                if selectedTab == .gear {
                    gearAndAchievementsList
                } else {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(Color(white: 0.3))
                            TextField("Search blocks, food, potions...", text: $searchText)
                                .textFieldStyle(.plain)
                                .foregroundStyle(.black)
                            if !searchText.isEmpty {
                                Button { searchText = "" } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(white: 0.88), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.35), lineWidth: 1.5))
                        .padding(.horizontal, 12)
                        .padding(.top, 8)

                        ScrollView {
                            if gridItems.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "cube.transparent")
                                        .font(.title)
                                        .foregroundStyle(Color(white: 0.35))
                                    Text(world.gameMode == .survival ? "No items in this category yet. Mine blocks or craft items!" : "No matching items.")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color(white: 0.3))
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                            } else {
                                LazyVGrid(columns: columns, spacing: 6) {
                                    ForEach(gridItems) { entry in
                                        let isEquipped = world.hotbarSlots[world.hotbarSelection] == entry.item
                                        Button {
                                            world.assignToHotbar(entry.item, slot: world.hotbarSelection)
                                        } label: {
                                            MinecraftSlotTile(
                                                item: entry.item,
                                                quantity: entry.count,
                                                showQuantity: world.gameMode == .survival,
                                                isSelected: isEquipped
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 10)
                            }
                        }
                    }
                    .background(Color(red: 0.77, green: 0.77, blue: 0.77))
                }

                // Pinned 9-slot Minecraft Hotbar at the bottom of Inventory
                VStack(spacing: 5) {
                    HStack {
                        Text(world.hotbarSlots[world.hotbarSelection]?.displayName ?? "Empty Slot \(world.hotbarSelection + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("Tap slot below, then tap an item above")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                        if world.hotbarSlots[world.hotbarSelection] != nil {
                            Button("Clear") {
                                world.clearHotbarSlot(world.hotbarSelection)
                            }
                            .font(.caption2.bold())
                            .foregroundStyle(.yellow)
                        }
                    }
                    .padding(.horizontal, 12)

                    HStack(spacing: 4) {
                        ForEach(0..<9, id: \.self) { index in
                            let item = world.hotbarSlots[index]
                            Button {
                                world.selectHotbarSlot(index)
                            } label: {
                                MinecraftSlotTile(
                                    item: item,
                                    quantity: item.map { world.count(for: $0) } ?? 0,
                                    showQuantity: world.gameMode == .survival && item != nil,
                                    isSelected: world.hotbarSelection == index
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .padding(.vertical, 9)
                .background(Color(white: 0.18))
            }
            .navigationTitle("Inventory • \(world.gameMode.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var gearAndAchievementsList: some View {
        List {
            Section("Experience") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Level \(world.experienceLevel)").font(.headline)
                        Spacer()
                        Text("\(world.experiencePoints) XP").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    ProgressView(value: world.experienceProgress)
                    Text("Collect glowing XP orbs from ore and defeated mobs.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { world.showEnchantingSheet = true } label: {
                    Label("Open Enchanting Table", systemImage: "sparkles")
                }
            }

            Section("Active potion effects") {
                if world.activePotionEffects.isEmpty {
                    Text("Select a potion in your hotbar and press PLACE to drink it.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(PotionKind.allCases) { potion in
                        if let remaining = world.activePotionEffects[potion], remaining > 0 {
                            Label("\(potion.rawValue) · \(Int(remaining))s remaining", systemImage: potion.symbol)
                                .foregroundStyle(.green)
                        }
                    }
                }
                LabeledContent("Shield", value: world.isShieldRaised ? "Raised" : "Lowered")
            }

            Section("Currently equipped") {
                LabeledContent("Tool", value: "\(world.toolTier.rawValue) \(world.selectedTool.rawValue) · \(world.toolDurability)/\(world.toolTier.maxDurability)")
                LabeledContent("Helmet", value: "\(world.helmetTier.rawValue) · \(world.helmetDurability)")
                LabeledContent("Chestplate", value: "\(world.chestplateTier.rawValue) · \(world.chestplateDurability)")
                LabeledContent("Leggings", value: "\(world.leggingsTier.rawValue) · \(world.leggingsDurability)")
                LabeledContent("Boots", value: "\(world.bootsTier.rawValue) · \(world.bootsDurability)")
                LabeledContent("Armour protection", value: "\(world.effectiveArmorReduction)")
            }

            Section("Crafted equipment in bag") {
                let owned = EquipmentCraftCatalog.all.filter { world.equipmentCount(for: $0) > 0 }
                if owned.isEmpty {
                    Text("No spare equipment. Craft tools or armour below.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(owned) { recipe in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recipe.title).font(.subheadline.bold())
                                Text("Stack: \(world.equipmentCount(for: recipe))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Equip") { world.equipCraftedEquipment(recipe) }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }

            Section("Craft tools & armour") {
                ForEach(EquipmentCraftCatalog.all) { recipe in
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(recipe.title).font(.subheadline.bold())
                            Text(recipe.ingredients.map { "\($0.0.rawValue) ×\($0.1) (have \(world.count(for: $0.0)))" }.joined(separator: ", "))
                                .font(.caption).foregroundStyle(.secondary)
                            Text("Owned: \(world.equipmentCount(for: recipe))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button("Craft") { world.craftEquipment(recipe) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!world.canCraftEquipment(recipe))
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("Achievements · \(world.unlockedAchievements.count)/\(AchievementInfo.all.count)") {
                ForEach(AchievementInfo.all) { achievement in
                    HStack(spacing: 10) {
                        Image(systemName: achievement.symbol)
                            .foregroundStyle(world.unlockedAchievements.contains(achievement.id) ? .yellow : .secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(achievement.title).font(.subheadline.bold())
                            Text(achievement.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: world.unlockedAchievements.contains(achievement.id) ? "checkmark.seal.fill" : "lock.fill")
                            .foregroundStyle(world.unlockedAchievements.contains(achievement.id) ? .green : .secondary)
                    }
                }
            }
        }
    }
}

struct MinecraftSlotTile: View {
    let item: HotbarItem?
    let quantity: Int
    let showQuantity: Bool
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(red: 0.545, green: 0.545, blue: 0.545)
            if let item {
                Image(uiImage: item.previewImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity((showQuantity && quantity <= 0) ? 0.35 : 1.0)
            }
            if showQuantity && item != nil && quantity > 0 {
                Text("\(quantity)")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 1, x: 1, y: 1)
                    .padding(.trailing, 3)
                    .padding(.bottom, 2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(
            Rectangle()
                .stroke(isSelected ? Color.white : Color.black.opacity(0.45), lineWidth: isSelected ? 2.5 : 1)
        )
    }
}

struct EnchantingSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Your experience") {
                    LabeledContent("Level", value: "\(world.experienceLevel)")
                    LabeledContent("Total XP", value: "\(world.experiencePoints)")
                }
                Section("Available enchantments") {
                    ForEach(EnchantmentKind.allCases) { kind in
                        let level = world.enchantmentLevel(kind)
                        let cost = world.enchantmentCost(kind)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(kind.rawValue) \(level > 0 ? "\(level)" : "I")").font(.headline)
                                Spacer()
                                Text("Next cost: \(cost) levels").font(.caption).foregroundStyle(.secondary)
                            }
                            Text(kind.description).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Text("Max level III").font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Button(level >= kind.maximumLevel ? "MAXED" : "Enchant") {
                                    world.applyEnchantment(kind)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(!world.canEnchant(kind))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section("Active enchantments") {
                    let active = EnchantmentKind.allCases.filter { world.enchantmentLevel($0) > 0 }
                    if active.isEmpty {
                        Text("No enchantments yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(active) { kind in
                            LabeledContent(kind.rawValue, value: "Level \(world.enchantmentLevel(kind))")
                        }
                    }
                }
            }
            .navigationTitle("Enchanting Table")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - Crafting, Smelting & Food Sheet

struct CraftingSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Furnace Smelt Queue") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Queued: \(world.queuedSmeltCount)  •  Burn: \(String(format: "%.1fs", world.furnaceBurnRemaining))")
                                .font(.subheadline.bold())
                            ProgressView(value: world.furnaceSmeltProgress)
                        }
                        Spacer()
                        Button("Queue Smelt") {
                            world.queueFurnaceSmelt()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Section("Food Pouch & Farming") {
                    ForEach(FoodKind.allCases) { food in
                        HStack(spacing: 10) {
                            Image(uiImage: food.previewImage)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(food.rawValue) ×\(world.foodCount(for: food))")
                                    .font(.subheadline.bold())
                                Text(food.isEdible ? "Restores +\(food.hungerRestore) Food, +\(food.healthRestore) HP · Use PLACE on hotbar to eat" : (food.cookingResult == nil ? "Farming and breeding ingredient" : "Raw food • cook with CoalOre"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let _ = food.cookingResult {
                                Button("Cook") { world.cookFood(food) }
                                    .buttonStyle(.bordered)
                                    .disabled(world.foodCount(for: food) <= 0 || world.count(for: .coalOre) <= 0)
                            } else if food.isEdible {
                                Button("To Hotbar") {
                                    world.assignToHotbar(.food(food))
                                    dismiss()
                                }
                                .buttonStyle(.bordered)
                                .disabled(world.gameMode == .survival && world.foodCount(for: food) <= 0)
                            }
                        }
                    }
                    Button("Bake Bread (3 Wheat)") { world.bakeBread() }
                        .disabled(world.foodCount(for: .wheat) < 3)
                }

                Section("Craft, Smelt & Cook") {
                    ForEach(CraftCatalog.all) { recipe in
                        let craftable = world.canCraft(recipe)
                        HStack {
                            Image(uiImage: recipe.output.previewImage)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(recipe.title)
                                    .font(.subheadline.bold())
                                Text(recipe.ingredients.map { "\($0.0.rawValue) ×\($0.1) (have \(world.count(for: $0.0)))" }.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("Craft") { world.craft(recipe) }
                                .buttonStyle(.borderedProminent)
                                .disabled(!craftable)
                        }
                    }
                }
            }
            .navigationTitle("Craft, Smelt & Food")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct VillagerTradeSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let villager = world.activeVillagerID.flatMap({ world.villager(for: $0) }) {
                    Image(systemName: villager.profession.symbol)
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("\(villager.profession.rawValue) Villager")
                        .font(.title2.bold())
                    Text("Choose this villager's available trade.")
                        .foregroundStyle(.secondary)
                    let trade = world.villagerTradeDescription(for: villager.profession)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("You give: \(trade.cost)", systemImage: "arrow.up.circle")
                        Label("You receive: \(trade.reward)", systemImage: "arrow.down.circle")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                    Button {
                        world.completeVillagerTrade()
                    } label: {
                        Label("Complete Trade", systemImage: "arrow.left.arrow.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.system(size: 34))
                            .foregroundStyle(.secondary)
                        Text("Villager unavailable").font(.headline)
                        Text("The villager may have moved or left the loaded area.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("Villager Trading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

