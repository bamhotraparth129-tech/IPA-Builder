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
    @State private var showRecipeBook: Bool = false
    @State private var ghostRecipe: CraftRecipe? = nil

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
        return out.filter { !world.isInHotbar($0.item) }
    }

    private func ghost2x2Pattern(for recipe: CraftRecipe?) -> [BlockType?]? {
        guard let recipe else { return nil }
        let pat = ClassicCraftingPatterns.pattern(for: recipe)
        let pts = (0..<9).compactMap { i -> (Int, Int, BlockType)? in
            guard let t = pat[i] else { return nil }
            return (i % 3, i / 3, t)
        }
        guard !pts.isEmpty else { return nil }
        let minX = pts.map(\.0).min()!, maxX = pts.map(\.0).max()!
        let minY = pts.map(\.1).min()!, maxY = pts.map(\.1).max()!
        guard (maxX - minX) <= 1 && (maxY - minY) <= 1 else { return nil }
        var grid: [BlockType?] = [nil, nil, nil, nil]
        for (x, y, t) in pts {
            grid[(y - minY) * 2 + (x - minX)] = t
        }
        return grid
    }

    // Classic Minecraft panel colors
    private let panelFill = Color(red: 0.776, green: 0.776, blue: 0.776)     // #C6C6C6
    private let slotFill = Color(red: 0.545, green: 0.545, blue: 0.545)      // #8B8B8B
    private let bevelDark = Color(red: 0.216, green: 0.216, blue: 0.216)     // #373737
    private let bevelLight = Color.white                                     // #FFFFFF
    private let panelLabelColor = Color(red: 0.25, green: 0.25, blue: 0.25)  // #404040

    @ViewBuilder
    private func classicBeveledBox(size: CGFloat, fill: Color? = nil, isSelected: Bool = false) -> some View {
        ZStack {
            (fill ?? slotFill)
            Path { path in
                path.move(to: CGPoint(x: 0, y: size))
                path.addLine(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: size, y: 0))
            }
            .stroke(bevelDark, lineWidth: 1.5)
            Path { path in
                path.move(to: CGPoint(x: size, y: 0))
                path.addLine(to: CGPoint(x: size, y: size))
                path.addLine(to: CGPoint(x: 0, y: size))
            }
            .stroke(bevelLight, lineWidth: 1.5)
            if isSelected {
                Rectangle().stroke(Color.white, lineWidth: 2)
            }
        }
        .frame(width: size, height: size)
    }

    var body: some View {
        GeometryReader { proxy in
            let widthDivisor: CGFloat = showRecipeBook ? 16.5 : 9.2
            let maxSlotByW = (proxy.size.width - 48) / widthDivisor
            let maxSlotByH = (proxy.size.height - 52) / 9.0
            let slot = max(22, min(maxSlotByW, maxSlotByH, 36))
            let ghost2x2 = ghost2x2Pattern(for: ghostRecipe)
            let panelWidth = slot * 9 + 14
            let armorLabels = ["Helmet", "Chestplate", "Leggings", "Boots"]
            let currentEntries = Array(gridItems.prefix(27))

            ZStack {
                Color.black.opacity(0.62)
                    .ignoresSafeArea()

                VStack(spacing: 8) {
                    // Compact top controls outside the classic Minecraft panel
                    HStack {
                        Button(selectedTab == .gear ? "Back to Inventory" : "Equipment & XP") {
                            selectedTab = (selectedTab == .gear) ? .all : .gear
                        }
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))

                        Spacer()

                        Button("Done") {
                            world.returnAllFromCrafting(personalCraftGrid)
                            personalCraftGrid = Array(repeating: nil, count: 4)
                            dismiss()
                        }
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .frame(maxWidth: showRecipeBook ? min(proxy.size.width - 28, panelWidth * 1.9) : max(panelWidth, 320))

                    if selectedTab == .gear {
                        NavigationStack {
                            gearAndAchievementsList
                        }
                        .frame(maxWidth: 520, maxHeight: proxy.size.height - 64)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        HStack(alignment: .top, spacing: 6) {
                            if showRecipeBook {
                                ClassicRecipeBookPanel(
                                    world: world,
                                    slot: slot,
                                    selectedRecipe: $ghostRecipe,
                                    onSelectRecipe: { recipe in
                                        if let pat = ghost2x2Pattern(for: recipe), world.canCraft(recipe) {
                                            // Return any blocks currently in the 2x2 grid first
                                            world.returnAllFromCrafting(personalCraftGrid)
                                            var nextGrid: [BlockType?] = [nil, nil, nil, nil]
                                            for i in 0..<4 {
                                                if let needed = pat[i], world.takeOneForCrafting(needed) {
                                                    nextGrid[i] = needed
                                                }
                                            }
                                            personalCraftGrid = nextGrid
                                            ghostRecipe = nil
                                        } else {
                                            ghostRecipe = (ghostRecipe?.id == recipe.id) ? nil : recipe
                                        }
                                    }
                                )
                            }
                        // Classic Minecraft inventory window
                        VStack(alignment: .leading, spacing: slot * 0.22) {
                            // Top row: 4 armor slots | black player preview | shield offhand | 2x2 Crafting + arrow + output + recipe book
                            HStack(alignment: .top, spacing: 0) {
                                // Left: 4 armor slots stacked flush
                                VStack(spacing: 0) {
                                    ForEach(0..<4, id: \.self) { index in
                                        ZStack {
                                            classicBeveledBox(size: slot)
                                            Image(systemName: index == 0 ? "crown" : (index == 1 ? "tshirt" : (index == 2 ? "figure.stand" : "shoe")))
                                                .font(.system(size: slot * 0.42, weight: .regular))
                                                .foregroundStyle(Color(white: 0.36))
                                                .accessibilityLabel(armorLabels[index])
                                        }
                                    }
                                }

                                // Player preview box (black background, exact 4 * slot height)
                                ZStack {
                                    Color.black
                                    VStack(spacing: 0) {
                                        // Head
                                        Rectangle()
                                            .fill(Color(red: 0.63, green: 0.43, blue: 0.29))
                                            .frame(width: slot * 0.72, height: slot * 0.72)
                                            .overlay(alignment: .top) {
                                                Rectangle()
                                                    .fill(Color(red: 0.25, green: 0.16, blue: 0.11))
                                                    .frame(height: slot * 0.20)
                                            }
                                            .overlay(alignment: .center) {
                                                HStack(spacing: slot * 0.16) {
                                                    Rectangle().fill(Color.white).frame(width: slot * 0.14, height: slot * 0.10)
                                                        .overlay(alignment: .trailing) { Rectangle().fill(Color(red: 0.22, green: 0.24, blue: 0.62)).frame(width: slot * 0.07) }
                                                    Rectangle().fill(Color.white).frame(width: slot * 0.14, height: slot * 0.10)
                                                        .overlay(alignment: .leading) { Rectangle().fill(Color(red: 0.22, green: 0.24, blue: 0.62)).frame(width: slot * 0.07) }
                                                }
                                                .offset(y: slot * 0.06)
                                            }
                                        // Torso & arms
                                        HStack(spacing: 0) {
                                            VStack(spacing: 0) {
                                                Rectangle().fill(Color(red: 0.0, green: 0.68, blue: 0.68)).frame(width: slot * 0.32, height: slot * 0.36)
                                                Rectangle().fill(Color(red: 0.63, green: 0.43, blue: 0.29)).frame(width: slot * 0.32, height: slot * 0.72)
                                            }
                                            Rectangle().fill(Color(red: 0.0, green: 0.62, blue: 0.62)).frame(width: slot * 0.72, height: slot * 1.08)
                                            VStack(spacing: 0) {
                                                Rectangle().fill(Color(red: 0.0, green: 0.68, blue: 0.68)).frame(width: slot * 0.32, height: slot * 0.36)
                                                Rectangle().fill(Color(red: 0.63, green: 0.43, blue: 0.29)).frame(width: slot * 0.32, height: slot * 0.72)
                                            }
                                        }
                                        // Legs
                                        HStack(spacing: 0) {
                                            Rectangle().fill(Color(red: 0.20, green: 0.24, blue: 0.60)).frame(width: slot * 0.36, height: slot * 1.08)
                                            Rectangle().fill(Color(red: 0.17, green: 0.21, blue: 0.54)).frame(width: slot * 0.36, height: slot * 1.08)
                                        }
                                        .overlay(alignment: .bottom) {
                                            Rectangle().fill(Color(white: 0.25)).frame(height: slot * 0.14)
                                        }
                                    }
                                    .frame(height: slot * 3.1)
                                }
                                .frame(width: slot * 2.75, height: slot * 4)
                                .overlay(
                                    Rectangle()
                                        .stroke(bevelLight, lineWidth: 1.5)
                                )
                                .padding(.leading, 1)

                                // Off-hand shield slot pinned to bottom row next to player preview
                                VStack {
                                    Spacer(minLength: 0)
                                    ZStack {
                                        classicBeveledBox(size: slot)
                                        Image(systemName: "shield")
                                            .font(.system(size: slot * 0.42, weight: .regular))
                                            .foregroundStyle(Color(white: 0.36))
                                    }
                                }
                                .frame(height: slot * 4)
                                .padding(.leading, 1)

                                Spacer(minLength: slot * 0.25)

                                // Right: Crafting label + 2x2 grid + arrow + output + recipe book button
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Crafting")
                                        .font(.system(size: max(10, slot * 0.34), weight: .regular, design: .monospaced))
                                        .foregroundStyle(panelLabelColor)
                                        .padding(.top, slot * 0.12)

                                    HStack(alignment: .center, spacing: slot * 0.16) {
                                        VStack(spacing: 0) {
                                            ForEach(0..<2, id: \.self) { row in
                                                HStack(spacing: 0) {
                                                    ForEach(0..<2, id: \.self) { col in
                                                        let index = row * 2 + col
                                                        Button {
                                                            if let removed = personalCraftGrid[index] {
                                                                world.returnFromCrafting(removed)
                                                                personalCraftGrid[index] = nil
                                                            }
                                                        } label: {
                                                            ZStack {
                                                                classicBeveledBox(size: slot)
                                                                if let block = personalCraftGrid[index] {
                                                                    Image(uiImage: block.previewImage)
                                                                        .interpolation(.none)
                                                                        .resizable()
                                                                        .scaledToFit()
                                                                        .padding(slot * 0.22)
                                                                } else if let ghostBlock = ghost2x2?[index] {
                                                                    let hasIt = world.gameMode == .creative || world.count(for: ghostBlock) > 0
                                                                    Image(uiImage: ghostBlock.previewImage)
                                                                        .interpolation(.none)
                                                                        .resizable()
                                                                        .scaledToFit()
                                                                        .padding(slot * 0.22)
                                                                        .opacity(0.45)
                                                                        .overlay(
                                                                            Rectangle()
                                                                                .stroke(hasIt ? Color.green.opacity(0.75) : Color.red.opacity(0.75), lineWidth: 1.5)
                                                                        )
                                                                }
                                                            }
                                                            .frame(width: slot, height: slot)
                                                        }
                                                        .buttonStyle(.plain)
                                                        .dropDestination(for: String.self) { tokens, _ in
                                                            guard let token = tokens.first,
                                                                  let item = world.resolveDragItem(from: token),
                                                                  let block = item.blockValue,
                                                                  world.takeOneForCrafting(block) else { return false }
                                                            if let prev = personalCraftGrid[index] {
                                                                world.returnFromCrafting(prev)
                                                            }
                                                            personalCraftGrid[index] = block
                                                            ghostRecipe = nil
                                                            world.syncInventorySlots()
                                                            return true
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Image(systemName: "arrow.right")
                                            .font(.system(size: max(12, slot * 0.48), weight: .bold))
                                            .foregroundStyle(Color(red: 0.50, green: 0.50, blue: 0.50))

                                        let matched = CraftCatalog.all.first {
                                            ClassicCraftingPatterns.matches([personalCraftGrid[0], personalCraftGrid[1], nil, personalCraftGrid[2], personalCraftGrid[3], nil, nil, nil, nil], recipe: $0)
                                        }
                                        Button {
                                            if let recipe = matched {
                                                world.craftFromGrid(recipe)
                                                personalCraftGrid = Array(repeating: nil, count: 4)
                                                ghostRecipe = nil
                                            }
                                        } label: {
                                            ZStack {
                                                classicBeveledBox(size: slot)
                                                if let recipe = matched {
                                                    Image(uiImage: recipe.foodOutput?.previewImage ?? recipe.output.previewImage)
                                                        .interpolation(.none)
                                                        .resizable()
                                                        .scaledToFit()
                                                        .padding(slot * 0.22)
                                                }
                                            }
                                            .frame(width: slot, height: slot)
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    // Recipe book button below the 2x2 crafting grid (toggles Recipe Book panel)
                                    HStack(spacing: 4) {
                                        Button {
                                            showRecipeBook.toggle()
                                        } label: {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(showRecipeBook ? Color(red: 0.68, green: 0.82, blue: 0.68) : panelFill)
                                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.65), lineWidth: 1.5))
                                                Image(systemName: "book.closed.fill")
                                                    .font(.system(size: slot * 0.44, weight: .bold))
                                                    .foregroundStyle(Color(red: 0.22, green: 0.62, blue: 0.22))
                                            }
                                            .frame(width: slot * 1.05, height: slot * 0.88)
                                        }
                                        .buttonStyle(.plain)
                                        if let gr = ghostRecipe, ghost2x2 == nil {
                                            Text("3×3 Table")
                                                .font(.system(size: max(8, slot * 0.24), weight: .bold, design: .monospaced))
                                                .foregroundStyle(Color(red: 0.65, green: 0.16, blue: 0.16))
                                                .accessibilityLabel("\(gr.title) needs a crafting table")
                                        }
                                    }
                                    .padding(.top, slot * 0.22)
                                }
                            }
                            .frame(width: slot * 9)

                            // Main inventory: ALWAYS 3 rows x 9 columns (27 rearrangeable slots)
                            VStack(spacing: 0) {
                                ForEach(0..<3, id: \.self) { row in
                                    HStack(spacing: 0) {
                                        ForEach(0..<9, id: \.self) { col in
                                            let idx = row * 9 + col
                                            let item = world.inventorySlots.indices.contains(idx) ? world.inventorySlots[idx] : nil
                                            Button {
                                                if let item {
                                                    world.handleDrop(token: "inv:\(idx)", toHotbarSlot: world.hotbarSelection)
                                                }
                                            } label: {
                                                MinecraftSlotTile(item: item,
                                                                  quantity: item.map { world.count(for: $0) } ?? 0,
                                                                  showQuantity: world.gameMode == .survival && item != nil,
                                                                  isSelected: false)
                                                    .frame(width: slot, height: slot)
                                            }
                                            .buttonStyle(.plain)
                                            .draggable(item != nil ? "inv:\(idx)" : "")
                                            .dropDestination(for: String.self) { tokens, _ in
                                                guard let token = tokens.first, !token.isEmpty else { return false }
                                                world.handleDrop(token: token, toInventorySlot: idx)
                                                return true
                                            }
                                        }
                                    }
                                }
                            }

                            // Hotbar row: ALWAYS 1 row x 9 columns (rearrangeable & mutually exclusive)
                            HStack(spacing: 0) {
                                ForEach(0..<9, id: \.self) { index in
                                    let item = world.hotbarSlots[index]
                                    Button {
                                        if world.hotbarSelection == index && world.hotbarSlots[index] != nil {
                                            world.moveHotbarSlotToInventory(index)
                                        } else {
                                            world.selectHotbarSlot(index)
                                        }
                                    } label: {
                                        MinecraftSlotTile(item: item,
                                                          quantity: item.map { world.count(for: $0) } ?? 0,
                                                          showQuantity: world.gameMode == .survival && item != nil,
                                                          isSelected: world.hotbarSelection == index)
                                            .frame(width: slot, height: slot)
                                    }
                                    .buttonStyle(.plain)
                                    .draggable(item != nil ? "hot:\(index)" : "")
                                    .dropDestination(for: String.self) { tokens, _ in
                                        guard let token = tokens.first, !token.isEmpty else { return false }
                                        world.handleDrop(token: token, toHotbarSlot: index)
                                        return true
                                    }
                                }
                            }
                            .padding(.top, slot * 0.08)
                        }
                        .padding(7)
                        .background(panelFill)
                        .overlay(
                            ZStack {
                                Rectangle().stroke(Color.black.opacity(0.85), lineWidth: 2)
                                Rectangle().stroke(Color.white.opacity(0.85), lineWidth: 1.5).padding(2)
                            }
                        )
                        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .onAppear {
            world.syncInventorySlots()
        }
        .onDisappear {
            world.returnAllFromCrafting(personalCraftGrid)
            personalCraftGrid = Array(repeating: nil, count: 4)
            world.syncInventorySlots()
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
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity((showQuantity && quantity <= 0) ? 0.35 : 1.0)
            }
            if showQuantity && item != nil && quantity > 0 {
                Text("\(quantity)")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 1, x: 1, y: 1)
                    .padding(.trailing, 2)
                    .padding(.bottom, 1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(alignment: .topLeading) {
            VStack(spacing: 0) {
                Color(red: 0.216, green: 0.216, blue: 0.216).frame(height: 1.5)
                Spacer(minLength: 0)
            }
        }
        .overlay(alignment: .leading) {
            Color(red: 0.216, green: 0.216, blue: 0.216).frame(width: 1.5)
        }
        .overlay(alignment: .bottom) {
            Color.white.frame(height: 1.5)
        }
        .overlay(alignment: .trailing) {
            Color.white.frame(width: 1.5)
        }
        .overlay {
            if isSelected {
                Rectangle().stroke(Color.white, lineWidth: 2)
            }
        }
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
        case "door_block": return [.planks,.planks,e,.planks,.planks,e,.planks,.planks,e]
        case "chest_block": return [.planks,.planks,.planks,.planks,e,.planks,.planks,.planks,.planks]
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
        case "redstone_lamp": return [e,.glowstone,e,e,.redstoneDust,e,e,e,e]
        case "redstone_button": return [e,e,e,.stone,.stone,e,e,.redstoneDust,e]
        case "piston_mech": return [e,.planks,e,.cobblestone,.redstoneDust,.cobblestone,e,e,e]
        case "portal_core": return [.obsidian,e,.obsidian,e,.endCrystal,e,.obsidian,e,.obsidian]
        case "bread_food": return [e,e,e,.leaves,.leaves,e,e,e,e]
        case "mutton_food": return [e,.wool,e,e,.coalOre,e,e,e,e]
        default: return Array(repeating: nil, count: 9)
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

// MARK: - Classic Minecraft Recipe Book Panel (Shared by Inventory & Crafting Table)

private enum RecipeBookTab: Int, CaseIterable, Identifiable {
    case all = 0, equipment, building, food, redstone
    var id: Int { rawValue }
    var symbol: String {
        switch self {
        case .all: return "magnifyingglass"
        case .equipment: return "hammer.fill"
        case .building: return "cube.fill"
        case .food: return "fork.knife"
        case .redstone: return "bolt.fill"
        }
    }
}

private struct ClassicRecipeBookPanel: View {
    @ObservedObject var world: VoxelWorldController
    let slot: CGFloat
    @Binding var selectedRecipe: CraftRecipe?
    var onSelectRecipe: ((CraftRecipe) -> Void)? = nil

    @State private var activeTab: RecipeBookTab = .all
    @State private var searchText: String = ""
    @State private var craftableOnly: Bool = false
    @State private var currentPage: Int = 0

    private let panelOuter = Color(red: 0.776, green: 0.776, blue: 0.776)
    private let panelDark = Color(red: 0.23, green: 0.23, blue: 0.23)
    private let itemsPerPage = 20 // 5 cols x 4 rows

    private var filteredRecipes: [CraftRecipe] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return CraftCatalog.all.filter { recipe in
            if craftableOnly && !world.canCraft(recipe) { return false }
            if !q.isEmpty && !recipe.title.lowercased().contains(q) { return false }
            switch activeTab {
            case .all:
                return true
            case .equipment:
                return [.craftingTable, .furnace, .chest, .door, .bed].contains(recipe.output)
            case .building:
                return [.planks, .sprucePlanks, .birchPlanks, .stoneBricks, .bricks, .glass, .tnt, .torch, .soulTorch].contains(recipe.output)
            case .food:
                return recipe.foodOutput != nil
            case .redstone:
                return [.redstoneDust, .lever, .pressurePlate, .repeater, .redstoneLamp, .button, .piston].contains(recipe.output)
            }
        }
    }

    private var totalPages: Int {
        max(1, Int(ceil(Double(filteredRecipes.count) / Double(itemsPerPage))))
    }

    private var pageRecipes: [CraftRecipe] {
        let clamped = min(max(0, currentPage), totalPages - 1)
        let start = clamped * itemsPerPage
        let end = min(start + itemsPerPage, filteredRecipes.count)
        return start < end ? Array(filteredRecipes[start..<end]) : []
    }

    var body: some View {
        let cell = slot * 1.05
        let gridWidth = cell * 5 + 4 * 2

        HStack(alignment: .top, spacing: 0) {
            // Left vertical category tabs
            VStack(spacing: 3) {
                ForEach(RecipeBookTab.allCases) { tab in
                    let isActive = (activeTab == tab)
                    Button {
                        activeTab = tab
                        currentPage = 0
                    } label: {
                        Image(systemName: tab.symbol)
                            .font(.system(size: max(11, slot * 0.38), weight: .bold))
                            .foregroundStyle(isActive ? Color.yellow : Color.white.opacity(0.9))
                            .frame(width: slot * 1.05, height: slot * 1.15)
                            .background(isActive ? panelOuter : Color(red: 0.45, green: 0.45, blue: 0.45))
                            .overlay(
                                Rectangle().stroke(Color.black.opacity(0.8), lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)

            // Main dark recipe book panel
            VStack(spacing: 5) {
                // Search row + craftable-only toggle
                HStack(spacing: 4) {
                    HStack(spacing: 3) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: max(9, slot * 0.30)))
                            .foregroundStyle(.white.opacity(0.8))
                        TextField("Search...", text: $searchText)
                            .font(.system(size: max(9, slot * 0.30), design: .monospaced))
                            .foregroundStyle(.white)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.55))
                    .overlay(Rectangle().stroke(Color.white.opacity(0.55), lineWidth: 1))

                    Button {
                        craftableOnly.toggle()
                        currentPage = 0
                    } label: {
                        Image(systemName: craftableOnly ? "checkmark.square.fill" : "xmark")
                            .font(.system(size: max(10, slot * 0.34), weight: .black))
                            .foregroundStyle(craftableOnly ? Color.green : Color(red: 0.85, green: 0.28, blue: 0.28))
                            .frame(width: slot * 0.92, height: slot * 0.72)
                            .background(panelOuter)
                            .overlay(Rectangle().stroke(Color.black.opacity(0.75), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Toggle craftable recipes only")
                }
                .frame(width: gridWidth)

                // 5 cols x 4 rows recipe grid
                VStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { row in
                        HStack(spacing: 2) {
                            ForEach(0..<5, id: \.self) { col in
                                let idx = row * 5 + col
                                if idx < pageRecipes.count {
                                    let recipe = pageRecipes[idx]
                                    let canCraft = world.canCraft(recipe)
                                    let isSelected = (selectedRecipe?.id == recipe.id)
                                    Button {
                                        if let onSelectRecipe {
                                            onSelectRecipe(recipe)
                                        } else if isSelected {
                                            selectedRecipe = nil
                                        } else {
                                            selectedRecipe = recipe
                                        }
                                    } label: {
                                        ZStack {
                                            Color(red: 0.42, green: 0.42, blue: 0.42)
                                            Image(uiImage: recipe.foodOutput?.previewImage ?? recipe.output.previewImage)
                                                .interpolation(.none)
                                                .resizable()
                                                .scaledToFit()
                                                .padding(cell * 0.20)
                                        }
                                        .frame(width: cell, height: cell)
                                        .overlay(
                                            Rectangle().stroke(
                                                isSelected ? Color.white : (canCraft ? Color.green.opacity(0.85) : Color(red: 0.68, green: 0.16, blue: 0.16)),
                                                lineWidth: isSelected ? 2.5 : 2
                                            )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(recipe.title)
                                } else {
                                    Color.clear.frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
                .frame(width: gridWidth)

                // Pagination row (<  1/N  >)
                HStack(spacing: 12) {
                    Button {
                        if currentPage > 0 { currentPage -= 1 }
                    } label: {
                        Image(systemName: "arrowtriangle.left.fill")
                            .font(.system(size: max(10, slot * 0.34)))
                            .foregroundStyle(currentPage > 0 ? Color.white : Color.white.opacity(0.28))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentPage <= 0)

                    Text("\(min(currentPage + 1, totalPages))/\(totalPages)")
                        .font(.system(size: max(10, slot * 0.32), weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)

                    Button {
                        if currentPage + 1 < totalPages { currentPage += 1 }
                    } label: {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: max(10, slot * 0.34)))
                            .foregroundStyle(currentPage + 1 < totalPages ? Color.white : Color.white.opacity(0.28))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentPage + 1 >= totalPages)
                }
                .padding(.top, 2)
            }
            .padding(7)
            .background(panelDark)
            .overlay(
                ZStack {
                    Rectangle().stroke(panelOuter, lineWidth: 3)
                    Rectangle().stroke(Color.black.opacity(0.85), lineWidth: 1.5)
                }
            )
            .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 3)
        }
    }
}

struct CraftingSheetView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss
    @State private var craftingGrid: [BlockType?] = Array(repeating: nil, count: 9)
    @State private var showRecipeBook: Bool = false
    @State private var ghostRecipe: CraftRecipe? = nil

    private let panelFill = Color(red: 0.776, green: 0.776, blue: 0.776)     // #C6C6C6
    private let slotFill = Color(red: 0.545, green: 0.545, blue: 0.545)      // #8B8B8B
    private let bevelDark = Color(red: 0.216, green: 0.216, blue: 0.216)     // #373737
    private let bevelLight = Color.white
    private let labelColor = Color(red: 0.25, green: 0.25, blue: 0.25)

    private var matchedRecipe: CraftRecipe? {
        CraftCatalog.all.first { ClassicCraftingPatterns.matches(craftingGrid, recipe: $0) }
    }

    private var ghostPattern: [BlockType?]? {
        ghostRecipe.map { ClassicCraftingPatterns.pattern(for: $0) }
    }

    private var inventoryItems: [InventoryGridItem] {
        var out: [InventoryGridItem] = []
        let blocks = BlockType.allCases.filter { world.gameMode == .creative || world.count(for: $0) > 0 }
        for b in blocks {
            let item = HotbarItem.block(b)
            if !world.isInHotbar(item) {
                out.append(InventoryGridItem(item: item, count: world.count(for: b)))
            }
        }
        return out
    }

    @ViewBuilder
    private func beveledSlot(size: CGFloat) -> some View {
        ZStack {
            slotFill
            Path { path in
                path.move(to: CGPoint(x: 0, y: size))
                path.addLine(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: size, y: 0))
            }
            .stroke(bevelDark, lineWidth: 1.5)
            Path { path in
                path.move(to: CGPoint(x: size, y: 0))
                path.addLine(to: CGPoint(x: size, y: size))
                path.addLine(to: CGPoint(x: 0, y: size))
            }
            .stroke(bevelLight, lineWidth: 1.5)
        }
        .frame(width: size, height: size)
    }

    var body: some View {
        GeometryReader { proxy in
            let widthDivisor: CGFloat = showRecipeBook ? 16.5 : 9.2
            let maxSlotByW = (proxy.size.width - 48) / widthDivisor
            let maxSlotByH = (proxy.size.height - 52) / 9.2
            let slot = max(22, min(maxSlotByW, maxSlotByH, 36))
            let currentEntries = Array(inventoryItems.prefix(27))

            ZStack {
                Color.black.opacity(0.62)
                    .ignoresSafeArea()

                VStack(spacing: 8) {
                    // Compact Done control outside the classic Crafting Table panel
                    HStack {
                        if let recipe = matchedRecipe {
                            Text(world.canCraft(recipe) ? recipe.title : "Missing: \(recipe.title)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                        } else if let gr = ghostRecipe {
                            Text("Recipe: \(gr.title)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.yellow)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Spacer()
                        Button("Done") {
                            world.returnAllFromCrafting(craftingGrid)
                            craftingGrid = Array(repeating: nil, count: 9)
                            dismiss()
                        }
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .frame(maxWidth: showRecipeBook ? min(proxy.size.width - 28, slot * 17) : max(slot * 9 + 14, 320))

                    HStack(alignment: .top, spacing: 6) {
                        if showRecipeBook {
                            ClassicRecipeBookPanel(
                                world: world,
                                slot: slot,
                                selectedRecipe: $ghostRecipe,
                                onSelectRecipe: { recipe in
                                    if world.canCraft(recipe) {
                                        // Return any existing items in the 3x3 grid first
                                        world.returnAllFromCrafting(craftingGrid)
                                        let pat = ClassicCraftingPatterns.pattern(for: recipe)
                                        var nextGrid = Array<BlockType?>(repeating: nil, count: 9)
                                        for i in 0..<9 {
                                            if let needed = pat[i], world.takeOneForCrafting(needed) {
                                                nextGrid[i] = needed
                                            }
                                        }
                                        craftingGrid = nextGrid
                                        ghostRecipe = nil
                                    } else {
                                        ghostRecipe = (ghostRecipe?.id == recipe.id) ? nil : recipe
                                    }
                                }
                            )
                        }

                        // Classic Minecraft Crafting Table panel (matches reference photos 2 & 3)
                        VStack(alignment: .leading, spacing: slot * 0.16) {
                            HStack(alignment: .center, spacing: slot * 0.35) {
                                // Green recipe book toggle button on the left of 3x3 grid
                                Button {
                                    showRecipeBook.toggle()
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(showRecipeBook ? Color(red: 0.68, green: 0.82, blue: 0.68) : panelFill)
                                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.65), lineWidth: 1.5))
                                        Image(systemName: "book.closed.fill")
                                            .font(.system(size: slot * 0.44, weight: .bold))
                                            .foregroundStyle(Color(red: 0.22, green: 0.62, blue: 0.22))
                                    }
                                    .frame(width: slot * 1.05, height: slot * 0.88)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Crafting")
                                        .font(.system(size: max(10, slot * 0.34), weight: .regular, design: .monospaced))
                                        .foregroundStyle(labelColor)

                                    HStack(alignment: .center, spacing: slot * 0.35) {
                                        // 3x3 Crafting grid with ghost/imaginary recipe preview
                                        VStack(spacing: 0) {
                                            ForEach(0..<3, id: \.self) { row in
                                                HStack(spacing: 0) {
                                                    ForEach(0..<3, id: \.self) { col in
                                                        let index = row * 3 + col
                                                        craftingSlot(index, size: slot, ghost: ghostPattern?[index])
                                                    }
                                                }
                                            }
                                        }

                                        Image(systemName: "arrow.right")
                                            .font(.system(size: max(14, slot * 0.62), weight: .bold))
                                            .foregroundStyle(Color(red: 0.50, green: 0.50, blue: 0.50))

                                        // Output slot
                                        let previewRecipe = matchedRecipe ?? ghostRecipe
                                        let isGhostOutput = (matchedRecipe == nil && ghostRecipe != nil)
                                        Button {
                                            if let recipe = matchedRecipe {
                                                world.craftFromGrid(recipe)
                                                craftingGrid = Array(repeating: nil, count: 9)
                                                ghostRecipe = nil
                                            }
                                        } label: {
                                            ZStack {
                                                beveledSlot(size: slot * 1.25)
                                                if let recipe = previewRecipe {
                                                    Image(uiImage: recipe.foodOutput?.previewImage ?? recipe.output.previewImage)
                                                        .interpolation(.none)
                                                        .resizable()
                                                        .scaledToFit()
                                                        .padding(slot * 0.24)
                                                        .opacity(isGhostOutput ? 0.45 : 1.0)
                                                }
                                            }
                                            .frame(width: slot * 1.25, height: slot * 1.25)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(matchedRecipe == nil)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: slot * 9)

                            Text("Inventory")
                                .font(.system(size: max(10, slot * 0.34), weight: .regular, design: .monospaced))
                                .foregroundStyle(labelColor)
                                .padding(.top, 2)

                            // Main inventory: ALWAYS 3x9 (rearrangeable & mutually exclusive)
                            VStack(spacing: 0) {
                                ForEach(0..<3, id: \.self) { row in
                                    HStack(spacing: 0) {
                                        ForEach(0..<9, id: \.self) { col in
                                            let idx = row * 9 + col
                                            let item = world.inventorySlots.indices.contains(idx) ? world.inventorySlots[idx] : nil
                                            Button {
                                                if let b = item?.blockValue { addToGrid(b) }
                                            } label: {
                                                MinecraftSlotTile(item: item,
                                                                  quantity: item.map { world.count(for: $0) } ?? 0,
                                                                  showQuantity: world.gameMode == .survival && item != nil,
                                                                  isSelected: false)
                                                    .frame(width: slot, height: slot)
                                            }
                                            .buttonStyle(.plain)
                                            .draggable(item != nil ? "inv:\(idx)" : "")
                                            .dropDestination(for: String.self) { tokens, _ in
                                                guard let token = tokens.first, !token.isEmpty else { return false }
                                                world.handleDrop(token: token, toInventorySlot: idx)
                                                return true
                                            }
                                        }
                                    }
                                }
                            }

                            // Hotbar row: ALWAYS 1x9 (rearrangeable & mutually exclusive)
                            HStack(spacing: 0) {
                                ForEach(0..<9, id: \.self) { index in
                                    let item = world.hotbarSlots[index]
                                    Button {
                                        if let b = item?.blockValue {
                                            addToGrid(b)
                                        } else {
                                            world.selectHotbarSlot(index)
                                        }
                                    } label: {
                                        MinecraftSlotTile(item: item,
                                                          quantity: item.map { world.count(for: $0) } ?? 0,
                                                          showQuantity: world.gameMode == .survival && item != nil,
                                                          isSelected: world.hotbarSelection == index)
                                            .frame(width: slot, height: slot)
                                    }
                                    .buttonStyle(.plain)
                                    .draggable(item != nil ? "hot:\(index)" : "")
                                    .dropDestination(for: String.self) { tokens, _ in
                                        guard let token = tokens.first, !token.isEmpty else { return false }
                                        world.handleDrop(token: token, toHotbarSlot: index)
                                        return true
                                    }
                                }
                            }
                            .padding(.top, slot * 0.08)
                        }
                        .padding(7)
                        .background(panelFill)
                        .overlay(
                            ZStack {
                                Rectangle().stroke(Color.black.opacity(0.85), lineWidth: 2)
                                Rectangle().stroke(Color.white.opacity(0.85), lineWidth: 1.5).padding(2)
                            }
                        )
                        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .onAppear {
            world.syncInventorySlots()
        }
        .onDisappear {
            world.returnAllFromCrafting(craftingGrid)
            craftingGrid = Array(repeating: nil, count: 9)
            world.syncInventorySlots()
        }
    }

    @ViewBuilder private func craftingSlot(_ index: Int, size: CGFloat, ghost: BlockType?) -> some View {
        Button {
            if let removed = craftingGrid[index] {
                world.returnFromCrafting(removed)
                craftingGrid[index] = nil
            }
        } label: {
            ZStack {
                beveledSlot(size: size)
                if let block = craftingGrid[index] {
                    Image(uiImage: block.previewImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.20)
                } else if let ghostBlock = ghost {
                    let hasIt = world.gameMode == .creative || world.count(for: ghostBlock) > 0
                    Image(uiImage: ghostBlock.previewImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.20)
                        .opacity(0.45)
                        .overlay(
                            Rectangle()
                                .stroke(hasIt ? Color.green.opacity(0.75) : Color.red.opacity(0.75), lineWidth: 1.5)
                        )
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { tokens, _ in
            guard let token = tokens.first,
                  let item = world.resolveDragItem(from: token),
                  let block = item.blockValue,
                  world.takeOneForCrafting(block) else { return false }
            if let prev = craftingGrid[index] {
                world.returnFromCrafting(prev)
            }
            craftingGrid[index] = block
            ghostRecipe = nil
            world.syncInventorySlots()
            return true
        }
    }

    private func addToGrid(_ block: BlockType?) {
        guard let block,
              let index = craftingGrid.firstIndex(where: { $0 == nil }),
              world.takeOneForCrafting(block) else { return }
        craftingGrid[index] = block
        ghostRecipe = nil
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

