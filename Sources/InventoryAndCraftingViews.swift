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
    @State private var personalCraftGrid: [BlockType?] = Array(repeating: nil, count: 4)

    private let columns = Array(repeating: GridItem(.flexible(minimum: 24, maximum: 44), spacing: 3), count: 9)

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
            GeometryReader { proxy in
                let slot = min((proxy.size.width - 30) / 9, 38)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(spacing: 3) {
                            let armorSymbols = ["crown.fill", "shield.fill", "figure.stand", "shoe.fill"]
                            ForEach(0..<4, id: \.self) { index in
                                ZStack {
                                    Rectangle().fill(Color(red: 0.54, green: 0.54, blue: 0.54))
                                    Image(systemName: armorSymbols[index])
                                        .font(.system(size: slot * 0.34, weight: .regular))
                                        .foregroundStyle(Color(white: 0.72))
                                }
                                .frame(width: slot * 0.68, height: slot * 0.68)
                                .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
                                .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
                            }
                        }
                        ZStack {
                            Rectangle().fill(Color(red: 0.68, green: 0.68, blue: 0.68))
                            VStack(spacing: 0) {
                                Rectangle().fill(Color(red: 0.63, green: 0.43, blue: 0.29))
                                    .frame(width: slot * 0.62, height: slot * 0.62)
                                    .overlay(alignment: .top) { Rectangle().fill(Color(red: 0.25, green: 0.16, blue: 0.11)).frame(height: slot * 0.13) }
                                HStack(spacing: 0) {
                                    Rectangle().fill(Color(red: 0.22, green: 0.48, blue: 0.43)).frame(width: slot * 0.28)
                                    Rectangle().fill(Color(red: 0.18, green: 0.43, blue: 0.39)).frame(width: slot * 0.62, height: slot * 0.92)
                                    Rectangle().fill(Color(red: 0.22, green: 0.48, blue: 0.43)).frame(width: slot * 0.28)
                                }
                                HStack(spacing: slot * 0.08) {
                                    Rectangle().fill(Color(red: 0.20, green: 0.25, blue: 0.55)).frame(width: slot * 0.37, height: slot * 0.92)
                                    Rectangle().fill(Color(red: 0.20, green: 0.25, blue: 0.55)).frame(width: slot * 0.37, height: slot * 0.92)
                                }
                            }
                            .frame(height: slot * 2.75)
                        }
                        .frame(width: slot * 1.8, height: slot * 3.0)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Crafting").font(.system(size: 12, design: .monospaced))
                            HStack(spacing: 5) {
                                LazyVGrid(columns: [GridItem(.fixed(slot * 0.68), spacing: 2), GridItem(.fixed(slot * 0.68), spacing: 2)], spacing: 2) {
                                    ForEach(0..<4, id: \.self) { index in
                                        Button { personalCraftGrid[index] = nil } label: {
                                            ZStack {
                                                Rectangle().fill(Color(red: 0.54, green: 0.54, blue: 0.54))
                                                if let block = personalCraftGrid[index] {
                                                    Image(uiImage: block.previewImage).interpolation(.none).resizable().scaledToFit().padding(3)
                                                }
                                            }
                                            .frame(width: slot * 0.68, height: slot * 0.68)
                                            .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
                                            .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                        .dropDestination(for: String.self) { tokens, _ in
                                            guard let token = tokens.first, let item = HotbarItem(storageToken: token), let block = item.blockValue else { return false }
                                            personalCraftGrid[index] = block
                                            return true
                                        }
                                    }
                                }
                                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                                Button {
                                    let grid = [personalCraftGrid[0], personalCraftGrid[1], nil, personalCraftGrid[2], personalCraftGrid[3], nil, nil, nil, nil]
                                    if let recipe = CraftCatalog.all.first(where: { ClassicCraftingPatterns.matches(grid, recipe: $0) }), world.canCraft(recipe) {
                                        world.craft(recipe)
                                        personalCraftGrid = Array(repeating: nil, count: 4)
                                    }
                                } label: {
                                    ZStack {
                                        Rectangle().fill(Color(red: 0.54, green: 0.54, blue: 0.54))
                                        if let recipe = CraftCatalog.all.first(where: { ClassicCraftingPatterns.matches([personalCraftGrid[0], personalCraftGrid[1], nil, personalCraftGrid[2], personalCraftGrid[3], nil, nil, nil, nil], recipe: $0) }) {
                                            Image(uiImage: recipe.foodOutput?.previewImage ?? recipe.output.previewImage)
                                                .interpolation(.none).resizable().scaledToFit().padding(4)
                                        }
                                    }
                                    .frame(width: slot * 0.85, height: slot * 0.85)
                                    .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
                                    .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Inventory").font(.system(size: 15, design: .monospaced))
                    if selectedTab == .gear {
                        gearAndAchievementsList
                    } else {
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 9), spacing: 2) {
                                ForEach(gridItems.prefix(27)) { entry in
                                    Button { world.assignToHotbar(entry.item, slot: world.hotbarSelection) } label: {
                                        MinecraftSlotTile(item: entry.item, quantity: entry.count,
                                                          showQuantity: world.gameMode == .survival, isSelected: false)
                                    }
                                    .buttonStyle(.plain)
                                    .draggable(entry.item.storageToken)
                                }
                            }
                            .padding(2)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 9), spacing: 2) {
                            ForEach(0..<9, id: \.self) { index in
                                let item = world.hotbarSlots[index]
                                Button { world.selectHotbarSlot(index) } label: {
                                    MinecraftSlotTile(item: item, quantity: item.map { world.count(for: $0) } ?? 0,
                                                      showQuantity: world.gameMode == .survival && item != nil,
                                                      isSelected: world.hotbarSelection == index)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    HStack {
                        Button("Equipment & XP") { selectedTab = .gear }.font(.caption)
                        Spacer()
                        Text(world.gameMode.rawValue).font(.caption2.monospaced())
                    }
                }
                .padding(7)
                .background(Color(red: 0.77, green: 0.77, blue: 0.77))
                .overlay(Rectangle().stroke(Color.black.opacity(0.8), lineWidth: 2))
            }
            .background(Color(red: 0.77, green: 0.77, blue: 0.77))
            .navigationTitle("Inventory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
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

private enum ClassicCraftingPatterns {
    static func pattern(for recipe: CraftRecipe) -> [BlockType?] {
        let e: BlockType? = nil
        switch recipe.id {
        case "planks_oak": return [e,e,e,e,.wood,e,e,e,e]
        case "planks_spruce": return [e,e,e,e,.spruceLog,e,e,e,e]
        case "planks_birch": return [e,e,e,e,.birchLog,e,e,e,e]
        case "craft_table": return [.planks,.planks,e,.planks,.planks,e,e,e,e]
        case "furnace_block": return [.cobblestone,.cobblestone,.cobblestone,.cobblestone,e,.cobblestone,.cobblestone,.cobblestone,.cobblestone]
        case "bed_block": return [.wool,.wool,e,.planks,.planks,e,e,e,e]
        case "crop_seeds": return [e,.leaves,e,e,.dirt,e,e,e,e]
        case "door_block": return [.planks,.planks,e,.planks,e,e,.planks,e,e]
        case "chest_block": return [.planks,.planks,e,.planks,e,e,.planks,e,e]
        case "torches": return [e,.coalOre,e,e,.planks,e,e,e,e]
        case "soul_torches": return [e,.soulSand,e,e,.planks,e,e,e,e]
        case "stone_bricks": return [e,e,e,.stone,.stone,e,e,e,e]
        case "bricks": return [e,e,e,.clay,.clay,e,e,e,e]
        case "glass_pane": return [.sand,.sand,.coalOre,e,e,e,e,e,e]
        case "tnt_block": return [.sand,.sand,e,e,.redstoneOre,e,e,e,e]
        case "redstone_wire": return [e,e,e,e,.redstoneOre,e,e,e,e]
        case "lever_switch": return [e,.cobblestone,e,e,.planks,e,e,e,e]
        case "pressure_plate": return [e,e,e,.planks,.planks,e,e,e,e]
        case "redstone_repeater": return [e,.torch,e,.stone,.redstoneDust,.stone,e,e,e]
        case "redstone_lamp": return [e,.glowstone,e,.redstoneDust,e,e,e,e,e]
        case "redstone_button": return [e,e,e,.stone,.stone,e,.redstoneDust,e,e]
        case "piston_mech": return [.planks,e,e,.cobblestone,.redstoneDust,e,.cobblestone,e,e]
        case "portal_core": return [.obsidian,.obsidian,.obsidian,.obsidian,.endCrystal,e,e,e,e]
        case "bread_food": return [e,e,e,.leaves,.leaves,e,e,e,e]
        case "mutton_food": return [e,.wool,e,e,.coalOre,e,e,e,e]
        default:
            // Every catalog recipe has a deterministic shaped fallback. Ingredient order
            // follows the recipe definition and each required unit occupies one slot.
            var cells = Array<BlockType?>(repeating: nil, count: 9)
            var index = 0
            for (type, amount) in recipe.ingredients {
                for _ in 0..<amount where index < 9 { cells[index] = type; index += 1 }
            }
            return cells
        }
    }

    static func matches(_ grid: [BlockType?], recipe: CraftRecipe) -> Bool {
        guard grid.count == 9 else { return false }
        let pattern = pattern(for: recipe)
        let points = (0..<9).compactMap { i -> (Int, Int, BlockType)? in
            guard let type = pattern[i] else { return nil }
            return (i % 3, i / 3, type)
        }
        guard !points.isEmpty else { return false }
        let minX = points.map(\.0).min()!, maxX = points.map(\.0).max()!
        let minY = points.map(\.1).min()!, maxY = points.map(\.1).max()!
        let normalized = points.map { ($0.0 - minX, $0.1 - minY, $0.2) }
        for mirrored in [false, true] {
            let width = maxX - minX
            let transformed = normalized.map { (mirrored ? width - $0.0 : $0.0, $0.1, $0.2) }
            for oy in 0...(2 - (maxY - minY)) {
                for ox in 0...(2 - width) {
                    var candidate = Array<BlockType?>(repeating: nil, count: 9)
                    for (x, y, type) in transformed { candidate[(y + oy) * 3 + x + ox] = type }
                    if candidate == grid { return true }
                }
            }
        }
        return false
    }
}

struct CraftingSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss
    @State private var craftingGrid: [BlockType?] = Array(repeating: nil, count: 9)

    private let slotColor = Color(red: 0.54, green: 0.54, blue: 0.54)
    private var matchedRecipe: CraftRecipe? {
        CraftCatalog.all.first { ClassicCraftingPatterns.matches(craftingGrid, recipe: $0) }
    }
    private var inventoryBlocks: [BlockType] {
        BlockType.allCases.filter { world.gameMode == .creative || world.count(for: $0) > 0 }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let slot = min((proxy.size.width - 58) / 9, 38)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Crafting")
                            .font(.system(size: 19, weight: .regular, design: .monospaced))
                            .frame(maxWidth: .infinity)
                        HStack(alignment: .center, spacing: 10) {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(slot), spacing: 2), count: 3), spacing: 2) {
                                ForEach(0..<9, id: \.self) { index in
                                    craftingSlot(index, size: slot)
                                }
                            }
                            Image(systemName: "arrow.right")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(Color(white: 0.55))
                            Button {
                                if let recipe = matchedRecipe, world.canCraft(recipe) {
                                    world.craft(recipe)
                                    craftingGrid = Array(repeating: nil, count: 9)
                                }
                            } label: {
                                ZStack {
                                    Rectangle().fill(slotColor)
                                    if let recipe = matchedRecipe {
                                        Image(uiImage: recipe.foodOutput?.previewImage ?? recipe.output.previewImage)
                                            .interpolation(.none).resizable().scaledToFit().padding(5)
                                    }
                                }
                                .frame(width: slot * 1.35, height: slot * 1.35)
                                .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
                                .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(matchedRecipe == nil || !(matchedRecipe.map(world.canCraft) ?? false))
                        }
                        Text("Inventory")
                            .font(.system(size: 17, weight: .regular, design: .monospaced))
                            .padding(.top, 2)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 20), spacing: 2), count: 9), spacing: 2) {
                            ForEach(inventoryBlocks, id: \.self) { block in
                                Button { addToGrid(block) } label: {
                                    classicItemSlot(.block(block), count: world.count(for: block), size: slot)
                                }
                                .buttonStyle(.plain)
                                .draggable(HotbarItem.block(block).storageToken)
                            }
                        }
                        .padding(2)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 20), spacing: 2), count: 9), spacing: 2) {
                            ForEach(0..<9, id: \.self) { index in
                                Button { world.selectHotbarSlot(index) } label: {
                                    if let item = world.hotbarSlots[index] {
                                        classicItemSlot(item, count: world.count(for: item), size: slot)
                                    } else { emptySlot(size: slot) }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 4)
                        if let recipe = matchedRecipe {
                            Text(world.canCraft(recipe) ? "\(recipe.title)" : "Missing ingredients: \(recipe.title)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(world.canCraft(recipe) ? .primary : .secondary)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(Color(red: 0.77, green: 0.77, blue: 0.77))
                }
                .background(Color(red: 0.77, green: 0.77, blue: 0.77))
            }
            .navigationTitle("Crafting Table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func craftingSlot(_ index: Int, size: CGFloat) -> some View {
        Button {
            craftingGrid[index] = nil
        } label: {
            ZStack {
                Rectangle().fill(slotColor)
                if let block = craftingGrid[index] {
                    Image(uiImage: block.previewImage).interpolation(.none).resizable().scaledToFit().padding(4)
                }
            }
            .frame(width: size, height: size)
            .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
            .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { tokens, _ in
            guard let token = tokens.first, let item = HotbarItem(storageToken: token), let block = item.blockValue else { return false }
            craftingGrid[index] = block
            return true
        }
    }

    private func addToGrid(_ block: BlockType?) {
        guard let block, let index = craftingGrid.firstIndex(where: { $0 == nil }) else { return }
        craftingGrid[index] = block
    }

    private func emptySlot(size: CGFloat) -> some View {
        Rectangle().fill(slotColor).frame(height: size)
            .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
            .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
    }

    private func classicItemSlot(_ item: HotbarItem, count: Int, size: CGFloat) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(slotColor)
            Image(uiImage: item.previewImage).interpolation(.none).resizable().scaledToFit().padding(4)
            if world.gameMode == .survival {
                Text("\(count)").font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white).shadow(color: .black, radius: 1).padding(2)
            }
        }
        .frame(height: size)
        .overlay(Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 2).padding(1))
        .overlay(Rectangle().stroke(Color.black.opacity(0.65), lineWidth: 1))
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

