import SwiftUI
import SceneKit
import UIKit
import AVFoundation
import MultipeerConnectivity

// MARK: - Main Menu, Settings & Help

struct MinervaMainMenuView: View {
    @ObservedObject var world: VoxelWorldController
    let onPlay: () -> Void
    let onSettings: () -> Void
    let onHowToPlay: () -> Void
    @State private var showSinglePlayer = false
    @State private var showCreateWorld = false
    @State private var worldName = "My World"
    @State private var seedText = ""
    @State private var gameMode: GameMode = .creative
    @State private var targetSlot: Int = 1

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.035, green: 0.09, blue: 0.13), Color(red: 0.06, green: 0.19, blue: 0.17), Color(red: 0.025, green: 0.055, blue: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer(minLength: 24)
                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 58, weight: .black)).foregroundStyle(.green)
                Text("MINERVA").font(.system(size: 36, weight: .black, design: .rounded)).tracking(4).foregroundStyle(.white)
                Text("BUILD • EXPLORE • SURVIVE").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(.green)
                Spacer()
                Button { showSinglePlayer = true } label: {
                    Label("SINGLE PLAYER", systemImage: "person.fill").frame(maxWidth: .infinity).padding(.vertical, 16)
                }.buttonStyle(MinervaMenuButtonStyle(tint: .green))
                Button {
                    if !world.multiplayerEnabled { world.toggleMultiplayerLobby() }
                    onPlay()
                } label: {
                    Label("MULTIPLAYER", systemImage: "person.2.fill").frame(maxWidth: .infinity).padding(.vertical, 16)
                }.buttonStyle(MinervaMenuButtonStyle(tint: .purple))
                HStack(spacing: 12) {
                    Button(action: onSettings) { Label("SETTINGS", systemImage: "gearshape.fill").frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(MinervaMenuButtonStyle(tint: .gray))
                    Button(action: onHowToPlay) { Label("HOW TO PLAY", systemImage: "questionmark.circle.fill").frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(MinervaMenuButtonStyle(tint: .gray))
                }
                Text("MINERVA • VOXEL SANDBOX").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1.4).foregroundStyle(.white.opacity(0.35))
                Spacer(minLength: 24)
            }
            .padding(.horizontal, 24).frame(maxWidth: 520)
        }
        .sheet(isPresented: $showSinglePlayer) {
            NavigationStack {
                List {
                    Section("Your Worlds") {
                        ForEach(1...3, id: \.self) { slot in
                            Button {
                                world.selectWorldSlot(slot)
                                showSinglePlayer = false
                                onPlay()
                            } label: {
                                HStack {
                                    Image(systemName: "globe.americas.fill").foregroundStyle(.green)
                                    VStack(alignment: .leading) {
                                        Text(world.worldName(for: slot)).foregroundStyle(.primary)
                                        Text("World Slot \(slot)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if world.activeSlot == slot { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                }
                            }
                        }
                    }
                    Section {
                        Button { showCreateWorld = true } label: { Label("Create New World", systemImage: "plus.circle.fill") }
                    }
                }
                .navigationTitle("Single Player")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showSinglePlayer = false } } }
            }
            .sheet(isPresented: $showCreateWorld) {
                NavigationStack {
                    Form {
                        Section("World Identity") {
                            TextField("World name", text: $worldName)
                            TextField("Seed (leave blank for random)", text: $seedText).keyboardType(.numbersAndPunctuation)
                        }
                        Section("World Slot") {
                            Picker("Save location", selection: $targetSlot) {
                                ForEach(1...3, id: \.self) { slot in Text("World Slot \(slot)").tag(slot) }
                            }
                        }
                        Section("Game Mode") {
                            Picker("Mode", selection: $gameMode) {
                                ForEach(GameMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                            }
                        }
                        Section {
                            Text("Each save slot keeps its own world settings. Terrain generation currently uses the standard procedural world generator.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle("Create World")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showCreateWorld = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Create") {
                                world.createWorld(name: worldName, seedText: seedText, mode: gameMode, slot: targetSlot)
                                showCreateWorld = false
                                showSinglePlayer = false
                                onPlay()
                            }
                        }
                    }
                }
            }
        }
    }
}

struct MinervaMenuButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(.white)
            .background(tint.opacity(configuration.isPressed ? 0.55 : 0.78), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.18), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct MinervaSettingsView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss
    @State private var confirmWorldReset = false

    // Persistent client preferences. These are stored independently from world saves.
    @AppStorage("minerva.difficulty") private var difficulty = "Normal"
    @AppStorage("minerva.autoJump") private var autoJump = false
    @AppStorage("minerva.viewBobbing") private var viewBobbing = true
    @AppStorage("minerva.showCoordinates") private var showCoordinates = true
    @AppStorage("minerva.showSubtitles") private var showSubtitles = false
    @AppStorage("minerva.reducedMotion") private var reducedMotion = false
    @AppStorage("minerva.leftHanded") private var leftHanded = false
    @AppStorage("minerva.invertLook") private var invertLook = false
    @AppStorage("minerva.touchSensitivity") private var touchSensitivity = 1.0
    @AppStorage("minerva.uiScale") private var uiScale = 1.0
    @AppStorage("minerva.graphics") private var graphics = "Balanced"
    @AppStorage("minerva.clouds") private var clouds = true
    @AppStorage("minerva.particles") private var particles = true
    @AppStorage("minerva.fancyLeaves") private var fancyLeaves = true
    @AppStorage("minerva.screenShake") private var screenShake = true
    @AppStorage("minerva.musicVolume") private var musicVolume = 70.0
    @AppStorage("minerva.soundVolume") private var soundVolume = 80.0
    @AppStorage("minerva.ambientVolume") private var ambientVolume = 70.0
    @AppStorage("minerva.autosave") private var autosave = true
    @AppStorage("minerva.showFPS") private var showFPS = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Gameplay") {
                    Picker("Game mode", selection: Binding(get: { world.gameMode }, set: { world.setGameMode($0) })) {
                        ForEach(GameMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    Picker("Difficulty", selection: $difficulty) {
                        ForEach(["Peaceful", "Easy", "Normal", "Hard"], id: \.self) { Text($0) }
                    }
                    Toggle("Auto-jump preference", isOn: $autoJump)
                }
                Section("Video and Graphics") {
                    Picker("Graphics quality", selection: $graphics) {
                        ForEach(["Fast", "Balanced", "Fancy"], id: \.self) { Text($0) }
                    }
                    Toggle("Clouds", isOn: $clouds)
                    Toggle("Particles preference", isOn: $particles)
                    Toggle("Fancy foliage preference", isOn: $fancyLeaves)
                    Toggle("View bobbing preference", isOn: $viewBobbing)
                    Toggle("Screen shake", isOn: $screenShake)
                    Toggle("Show FPS counter", isOn: $showFPS)
                }
                Section("Controls") {
                    Button("Switch camera perspective") { world.toggleCameraMode() }
                    Text("Current camera: \(world.cameraMode.rawValue)").foregroundStyle(.secondary)
                    Toggle("Left-handed layout preference", isOn: $leftHanded)
                    Toggle("Invert look preference", isOn: $invertLook)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Touch look sensitivity"); Spacer(); Text("\(touchSensitivity, specifier: "%.1f")×").monospacedDigit().foregroundStyle(.secondary) }
                        Slider(value: $touchSensitivity, in: 0.4...2.0, step: 0.1, label: { Text("Touch look sensitivity") })
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Interface size"); Spacer(); Text("\(Int(uiScale * 100))%").monospacedDigit().foregroundStyle(.secondary) }
                        Slider(value: $uiScale, in: 0.75...1.25, step: 0.05, label: { Text("Interface size") })
                    }
                }
                Section("Audio") {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Music volume"); Spacer(); Text("\(Int(musicVolume))%").monospacedDigit().foregroundStyle(.secondary) }
                        Slider(value: $musicVolume, in: 0...100, step: 5, label: { Text("Music volume") })
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Sound effects volume"); Spacer(); Text("\(Int(soundVolume))%").monospacedDigit().foregroundStyle(.secondary) }
                        Slider(value: $soundVolume, in: 0...100, step: 5, label: { Text("Sound effects volume") })
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Ambient sounds volume"); Spacer(); Text("\(Int(ambientVolume))%").monospacedDigit().foregroundStyle(.secondary) }
                        Slider(value: $ambientVolume, in: 0...100, step: 5, label: { Text("Ambient sounds volume") })
                    }
                    Toggle("Subtitles preference", isOn: $showSubtitles)
                }
                Section("Application") {
                    Toggle("Autosave preference", isOn: $autosave)
                    Toggle("Multiplayer LAN", isOn: Binding(get: { world.multiplayerEnabled }, set: { _ in world.toggleMultiplayerLobby() }))
                }
                Section("Accessibility") {
                    Toggle("Show coordinates", isOn: $showCoordinates)
                    Toggle("Reduced motion preference", isOn: $reducedMotion)
                    Text("Preferences marked as such are saved now; options that need engine support are not yet applied to gameplay.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("Reset settings to defaults", role: .destructive) { resetPreferences() }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .confirmationDialog("Regenerate this world?", isPresented: $confirmWorldReset, titleVisibility: .visible) {
                Button("Regenerate World", role: .destructive) { world.regenerateNewWorld() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The current world and its saved changes in this dimension will be replaced.")
            }
        }
    }

    private func resetPreferences() {
        difficulty = "Normal"; autoJump = false; viewBobbing = true; showCoordinates = true
        showSubtitles = false; reducedMotion = false; leftHanded = false; invertLook = false
        touchSensitivity = 1.0; uiScale = 1.0; graphics = "Balanced"
        clouds = true; particles = true; fancyLeaves = true; screenShake = true
        musicVolume = 70; soundVolume = 80; ambientVolume = 70; autosave = true
        showFPS = false
    }
}


struct MinervaPauseMenuView: View {
    let onResume: () -> Void
    let onWorldSettings: () -> Void
    let onReloadChunks: () -> Void
    let onMainMenu: () -> Void
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Button(action: onResume) { Label("Resume Game", systemImage: "play.fill").frame(maxWidth: .infinity).padding() }
                    .buttonStyle(.borderedProminent)
                Button(action: onWorldSettings) { Label("World Settings", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity).padding() }
                    .buttonStyle(.bordered)
                Button(action: onReloadChunks) { Label("Reload Chunks (F3+A)", systemImage: "arrow.clockwise").frame(maxWidth: .infinity).padding() }
                    .buttonStyle(.bordered)
                Button(action: onMainMenu) { Label("Main Menu", systemImage: "house.fill").frame(maxWidth: .infinity).padding() }
                    .buttonStyle(.bordered)
            }
            .padding()
            .navigationTitle("Game Paused")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct MinervaWorldSettingsView: View {
    @ObservedObject var world: VoxelWorldController
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var renderDistance: Int
    @AppStorage private var dayCycle: Bool
    @AppStorage private var weatherCycle: Bool
    @AppStorage private var mobSpawning: Bool
    @AppStorage private var keepInventory: Bool

    init(world: VoxelWorldController) {
        self.world = world
        let suffix = String(world.activeSlot)
        _renderDistance = AppStorage(wrappedValue: 2, "minerva.world.\(suffix).renderDistance")
        _dayCycle = AppStorage(wrappedValue: true, "minerva.world.\(suffix).dayCycle")
        _weatherCycle = AppStorage(wrappedValue: true, "minerva.world.\(suffix).weatherCycle")
        _mobSpawning = AppStorage(wrappedValue: true, "minerva.world.\(suffix).mobSpawning")
        _keepInventory = AppStorage(wrappedValue: false, "minerva.world.\(suffix).keepInventory")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("World") {
                    HStack {
                        Text("Render distance")
                        Spacer()
                        Text("\(renderDistance) chunks").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { Double(renderDistance) },
                        set: { renderDistance = Int($0.rounded()) }
                    ), in: 2...6, step: 1) {
                        Text("Render distance")
                    } minimumValueLabel: {
                        Text("2").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("6").font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Day / night cycle", isOn: $dayCycle)
                    Toggle("Weather cycle", isOn: $weatherCycle)
                }
                Section("Gameplay") {
                    Toggle("Mob spawning", isOn: $mobSpawning)
                    Toggle("Keep inventory", isOn: $keepInventory)
                }
                Section("About these settings") {
                    Text("Render distance changes the number of terrain chunks streamed around the player. Day/night and weather cycles control their respective world cycles. Mob spawning controls hostile and passive ambient mobs; villagers remain. Keep inventory preserves your carried inventory when you are defeated.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("World Settings")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .onAppear { renderDistance = min(6, max(2, renderDistance)); applyRules() }
            .onChange(of: renderDistance) { _ in world.setWorldRenderDistance(renderDistance) }
            .onChange(of: dayCycle) { _ in applyRules() }
            .onChange(of: weatherCycle) { _ in applyRules() }
            .onChange(of: mobSpawning) { _ in world.setWorldMobSpawning(mobSpawning) }
        }
    }

    private func applyRules() { world.applyWorldRules(dayCycle: dayCycle, weatherCycle: weatherCycle); world.setWorldRenderDistance(renderDistance); world.setWorldMobSpawning(mobSpawning) }
}

struct HoldRepeatActionButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
    @State private var repeatTimer: Timer?
    @State private var pressed = false

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(tint.opacity(pressed ? 1.0 : 0.78), in: RoundedRectangle(cornerRadius: 10))
            .onLongPressGesture(minimumDuration: 0, pressing: { down in
                if down && !pressed {
                    pressed = true
                    action()
                    repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { _ in action() }
                } else if !down && pressed {
                    pressed = false
                    repeatTimer?.invalidate()
                    repeatTimer = nil
                }
            }, perform: {})
            .onDisappear { repeatTimer?.invalidate(); repeatTimer = nil; pressed = false }
    }
}

struct MinervaHowToPlayView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Movement") {
                    Label("Use the on-screen directional controls to move.", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("Use JUMP to jump and the camera control to change perspective.", systemImage: "arrow.up.circle")
                }
                Section("Building & Items") {
                    Label("Tap ... on the hotbar (or the bag icon) to open the Minecraft-style Inventory.", systemImage: "square.grid.3x3.fill")
                    Label("Tap any hotbar slot to select a block, food, or potion.", systemImage: "hand.tap.fill")
                    Label("Tap PLACE to place blocks, interact with chests/doors/beds, or eat food & drink potions.", systemImage: "plus.square.fill")
                    Label("Aim at a block and hold BREAK to keep mining until it breaks or you release.", systemImage: "hammer.fill")
                }
                Section("Survival & World") {
                    Label("Manage health, hunger, equipment and resources.", systemImage: "heart.fill")
                    Label("Use the top controls for crafting, inventory, weather, dimensions and world options.", systemImage: "slider.horizontal.3")
                }
            }
            .navigationTitle("How to Play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - HUD & Game UI

struct VoxelGameView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var world = VoxelWorldController()
    @State private var isShowingMainMenu = true
    @State private var isShowingSettings = false
    @State private var isShowingHowToPlay = false
    @State private var isShowingPauseMenu = false
    @State private var isShowingWorldSettings = false
    @AppStorage("minerva.showCoordinates") private var showCoordinates = true
    @AppStorage("minerva.showFPS") private var showFPS = false

    var body: some View {
        Group {
            ZStack {
            // The SCNView stays mounted at all times; the main menu is an
            // overlay on top of it. Tearing the view down on Pause (and
            // recreating it on Play) froze the game.
            VoxelSceneView(controller: world)
                .ignoresSafeArea()

            if isShowingMainMenu {
                MinervaMainMenuView(
                    world: world,
                    onPlay: {
                        world.ensureWorldLoadedForPlay()
                        world.resumeGame()
                        isShowingMainMenu = false
                    },
                    onSettings: { isShowingSettings = true },
                    onHowToPlay: { isShowingHowToPlay = true }
                )
            } else {

            // Shown while the save is decoded / the world streams in on
            // background queues (the old code froze on a blank screen here).
            if world.isWorldLoading {
                MinervaDirtLoadingScreen(
                    stage: world.worldLoadStage,
                    progress: world.worldLoadProgress
                )
                .zIndex(100)
                .transition(.opacity)
            } else {

            Image(systemName: "plus")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.75), radius: 2)
                .allowsHitTesting(false)

            VStack(spacing: 7) {
                // Fixed top bar (Minecraft-style): Pause, Inventory, Craft plus optional XYZ / FPS HUD badges.
                HStack(alignment: .top, spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            world.pauseGame()
                            isShowingPauseMenu = true
                        } label: {
                            Image(systemName: "pause.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(8)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .accessibilityLabel("Pause")

                        Button { world.showInventorySheet = true } label: {
                            Image(systemName: "backpack.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(8)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }

                    Spacer(minLength: 8)

                    if showCoordinates || showFPS {
                        VStack(alignment: .trailing, spacing: 3) {
                            if showCoordinates {
                                Text(world.coordsText)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                            }
                            if showFPS {
                                Text("\(world.currentFPS) FPS · \(world.visibleSectionCount)/\(world.totalSectionCount) sec")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 18)
                .frame(height: 58, alignment: .top)

                // Fixed-height status area: content changes never shift layout.
                VStack(spacing: 4) {
                    Text(world.statusMessage)
                        .font(.caption2.bold())
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 14)

                    if let bossHealth = world.bossHealthFraction {
                        VStack(spacing: 3) {
                            Text(world.bossHealthLabel).font(.caption2.bold()).foregroundStyle(.purple)
                            ProgressView(value: bossHealth).tint(.purple).frame(maxWidth: 210)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.48), in: Capsule())
                    }

                    if !world.activePotionEffects.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(PotionKind.allCases) { effect in
                                if let remaining = world.activePotionEffects[effect], remaining > 0 {
                                    PotionEffectBadge(
                                        title: effect.rawValue,
                                        seconds: Int(remaining),
                                        symbol: effect.symbol
                                    )
                                }
                            }
                        }
                    }

                    if world.isUnderwater && world.gameMode == .survival {
                        HStack(spacing: 4) {
                            Image(systemName: "water.waves").foregroundStyle(.cyan)
                            ForEach(0..<10, id: \.self) { index in
                                Image(systemName: index < world.oxygen ? "bubble.left.fill" : "bubble.left")
                                    .font(.caption2)
                                    .foregroundStyle(index < world.oxygen ? .cyan : .white.opacity(0.35))
                            }
                        }
                    }
                    if world.miningProgress > 0 {
                        ProgressView(value: world.miningProgress)
                            .tint(.yellow)
                            .frame(width: 120)
                            .frame(height: 14)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.vertical, 6)
                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 12))
                .clipped()

                Spacer()

                ZStack(alignment: .bottomLeading) {
                    VirtualJoystick { vector in
                        world.setMoveInput(forward: Float(-vector.dy), strafe: Float(vector.dx))
                    }
                    .frame(width: 116, height: 116)
                    .padding(.leading, 10)
                    .padding(.bottom, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottomTrailing) {
                    // Minecraft-style action column only: Boat, Place, Break, Jump.
                    VStack(spacing: 7) {
                        HStack(spacing: 7) {
                            Button {
                                world.performPlaceAction()
                            } label: {
                                Label("PLACE", systemImage: "plus.square.fill")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(.green.opacity(0.82), in: RoundedRectangle(cornerRadius: 10))
                            }
                            HoldRepeatActionButton(title: "BREAK", systemImage: "hammer.fill", tint: .red) {
                                world.activeTool = .breakBlock
                                world.performCrosshairAction()
                            }
                        }
                        Button { world.jump() } label: {
                            Text("JUMP")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .frame(maxWidth: 205, alignment: .trailing)
                    .padding(.trailing, 8)
                }
                .frame(maxWidth: .infinity)

                // Minecraft-style survival HUD: hearts, XP level and hunger directly above the centered 9-slot hotbar + "..." inventory button.
                VStack(spacing: 4) {
                    if let held = world.selectedHotbarItem {
                        Text(held.displayName)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.9), radius: 1, x: 1, y: 1)
                    }

                    if world.gameMode == .survival {
                        MinecraftHealthHungerBar(health: world.health, hunger: world.hunger, level: world.experienceLevel)
                            .frame(maxWidth: 430)
                    } else {
                        Text("\(world.experienceLevel)  •  CREATIVE")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white.opacity(0.9))
                    }

                    HStack(spacing: 2) {
                        ForEach(0..<9, id: \.self) { index in
                            let slotItem = world.hotbarSlots[index]
                            HotbarSlotButton(
                                item: slotItem,
                                quantity: slotItem.map { world.count(for: $0) } ?? 0,
                                showQuantity: world.gameMode == .survival && slotItem != nil,
                                isSelected: world.hotbarSelection == index,
                                onSelect: { world.selectHotbarSlot(index) }
                            )
                            .frame(width: 42, height: 42)
                        }

                        Button {
                            world.showInventorySheet = true
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .black))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(Color(red: 0.28, green: 0.28, blue: 0.28), in: RoundedRectangle(cornerRadius: 2))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2)
                                        .stroke(Color.black.opacity(0.8), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open Inventory")
                    }
                    .padding(3)
                    .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.55), lineWidth: 1))
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            }
            }
        }
        }
        .sheet(isPresented: $isShowingSettings) {
            MinervaSettingsView(world: world)
        }
        .sheet(isPresented: $isShowingWorldSettings) {
            MinervaWorldSettingsView(world: world)
        }
        .sheet(isPresented: $isShowingPauseMenu, onDismiss: {
            if !isShowingMainMenu { world.resumeGame() }
        }) {
            MinervaPauseMenuView(
                onResume: { isShowingPauseMenu = false; world.resumeGame() },
                onWorldSettings: { isShowingPauseMenu = false; isShowingWorldSettings = true },
                onReloadChunks: { isShowingPauseMenu = false; world.resumeGame(); world.reloadVisibleChunks() },
                onMainMenu: { isShowingPauseMenu = false; isShowingMainMenu = true }
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $isShowingHowToPlay) {
            MinervaHowToPlayView()
        }
        .fullScreenCover(isPresented: $world.showCraftSheet, onDismiss: {
            world.resumeGame()
        }) {
            CraftingSheetView(world: world)
                .onAppear { world.pauseGame() }
        }
        .fullScreenCover(isPresented: $world.showInventorySheet, onDismiss: {
            world.resumeGame()
        }) {
            InventorySheetView(world: world)
                .onAppear { world.pauseGame() }
        }
        .sheet(isPresented: $world.showEnchantingSheet) {
            EnchantingSheetView(world: world)
        }
        .sheet(isPresented: $world.showChestSheet) {
            Group {
                if let chestKey = world.activeChestKey {
                    ChestStorageSheetView(world: world, chestKey: chestKey)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "shippingbox")
                            .font(.largeTitle)
                        Text("Chest unavailable")
                            .font(.headline)
                        Text("The selected chest is no longer available.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
            }
        }
        .sheet(isPresented: $world.showVillagerTradeSheet) {
            VillagerTradeSheetView(world: world)
        }
        .sheet(isPresented: $world.showBrewingSheet) {
            BrewingSheetView(world: world)
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                if !isShowingMainMenu { world.resumeGame() }
            case .inactive, .background:
                world.pauseGame()
            @unknown default:
                world.pauseGame()
            }
        }
    }
}


/// Kept separate from VoxelGameView so Swift's type checker does not have to
/// infer the entire block-palette button as part of the already-large HUD view.

private struct MinecraftHealthHungerBar: View {
    let health: Int
    let hunger: Int
    let level: Int

    var body: some View {
        HStack(alignment: .center) {
            HStack(spacing: 2) {
                ForEach(0..<10, id: \.self) { index in
                    let value = health - index * 2
                    Image(systemName: value >= 2 ? "heart.fill" : (value == 1 ? "heart.lefthalf.fill" : "heart"))
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(value > 0 ? Color.red : Color.white.opacity(0.55))
                        .shadow(color: .black.opacity(0.85), radius: 1, x: 1, y: 1)
                }
            }
            Spacer(minLength: 4)
            if level > 0 {
                Text("\(level)")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(Color(red: 0.48, green: 0.98, blue: 0.30))
                    .shadow(color: .black, radius: 1, x: 1, y: 1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 1) {
                ForEach(0..<10, id: \.self) { index in
                    let value = hunger - index * 2
                    Text("🍗")
                        .font(.system(size: 13))
                        .opacity(value >= 2 ? 1 : (value == 1 ? 0.55 : 0.22))
                        .shadow(color: .black.opacity(0.85), radius: 1, x: 1, y: 1)
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Health \(health) of 20. Hunger \(hunger) of 20. Level \(level).")
    }
}

private struct HotbarSlotButton: View {
    let item: HotbarItem?
    let quantity: Int
    let showQuantity: Bool
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .bottomTrailing) {
                isSelected ? Color(red: 0.58, green: 0.58, blue: 0.58) : Color(red: 0.28, green: 0.28, blue: 0.28)
                if let item {
                    Image(uiImage: item.previewImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity((showQuantity && quantity <= 0) ? 0.35 : 1.0)
                }
                if showQuantity && item != nil && quantity > 0 {
                    Text(String(quantity))
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(Color.white)
                        .shadow(color: .black, radius: 1, x: 1, y: 1)
                        .padding(.trailing, 2)
                        .padding(.bottom, 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(isSelected ? Color.white : Color.black.opacity(0.8), lineWidth: isSelected ? 2.5 : 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 1, x: 1, y: 1)
        }
        .buttonStyle(.plain)
    }
}

struct VirtualJoystick: View {
    let onChange: (CGVector) -> Void
    @State private var knobOffset: CGSize = .zero
    @State private var active = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radius = side * 0.36
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.42))
                    .overlay(Circle().stroke(Color.white.opacity(0.52), lineWidth: 2))
                    .frame(width: side, height: side)
                Circle()
                    .fill(Color.white.opacity(active ? 0.82 : 0.62))
                    .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 2))
                    .frame(width: side * 0.40, height: side * 0.40)
                    .offset(knobOffset)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    active = true
                    let dx = value.location.x - proxy.size.width / 2
                    let dy = value.location.y - proxy.size.height / 2
                    let length = hypot(dx, dy)
                    let scale = length > radius ? radius / max(length, 0.001) : 1
                    let x = dx * scale
                    let y = dy * scale
                    knobOffset = CGSize(width: x, height: y)
                    onChange(CGVector(dx: max(-1, min(1, x / radius)), dy: max(-1, min(1, y / radius))))
                }
                .onEnded { _ in
                    active = false
                    knobOffset = .zero
                    onChange(.zero)
                })
            .onDisappear { onChange(.zero) }
        }
        .accessibilityLabel("Movement joystick")
    }
}

struct MoveHoldButton: View {
    let systemImage: String
    let onPress: () -> Void
    let onRelease: () -> Void

    @State private var isPressed = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(isPressed ? Color.white.opacity(0.35) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25), lineWidth: 1))
            // Long-press (duration 0) fires reliably on touch-down/up for
            // hold-to-move buttons; DragGesture could miss a stationary hold.
            .onLongPressGesture(minimumDuration: 0, pressing: { pressing in
                if pressing {
                    if !isPressed { isPressed = true; onPress() }
                } else {
                    isPressed = false; onRelease()
                }
            }, perform: {})
    }
}



private struct PotionEffectBadge: View {
    let title: String
    let seconds: Int
    let symbol: String

    var body: some View {
        let durationText = String(seconds) + "s"
        let labelText = title + " " + durationText
        return Label(labelText, systemImage: symbol)
            .font(.caption2.bold())
            .foregroundStyle(.purple)
    }
}

@main
struct VoxelCraftApp: App {
    var body: some Scene {
        WindowGroup {
            VoxelGameView()
        }
    }
}


// MARK: - Classic Minecraft Dirt Loading Screen

private struct MinervaDirtTileBackground: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 32
            let colors: [Color] = [
                Color(red: 0.14, green: 0.10, blue: 0.07),
                Color(red: 0.18, green: 0.12, blue: 0.08),
                Color(red: 0.11, green: 0.08, blue: 0.05),
                Color(red: 0.21, green: 0.15, blue: 0.10),
                Color(red: 0.15, green: 0.11, blue: 0.07),
            ]
            let cols = Int(ceil(size.width / tile)) + 1
            let rows = Int(ceil(size.height / tile)) + 1
            let sub: CGFloat = tile / 4
            for r in 0..<rows {
                for c in 0..<cols {
                    for sr in 0..<4 {
                        for sc in 0..<4 {
                            let hash = abs((c * 73856093) ^ (r * 19349663) ^ (sc * 83492791) ^ (sr * 2971215073))
                            let color = colors[hash % colors.count]
                            let rect = CGRect(
                                x: CGFloat(c) * tile + CGFloat(sc) * sub,
                                y: CGFloat(r) * tile + CGFloat(sr) * sub,
                                width: sub + 0.5,
                                height: sub + 0.5
                            )
                            context.fill(Path(rect), with: .color(color))
                        }
                    }
                }
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
    }
}

private struct MinervaDirtLoadingScreen: View {
    let stage: String
    let progress: Double

    var body: some View {
        ZStack {
            // Cached tiled dark dirt-block pixel background (matching classic Minecraft)
            MinervaDirtTileBackground()

            Color.black.opacity(0.28)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                Text("Loading level")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                Spacer().frame(height: 16)

                Text(stage)
                    .font(.system(size: 13, weight: .regular, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.95))
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                // Classic flat green progress bar on gray track
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color(red: 0.48, green: 0.48, blue: 0.48))
                        .frame(width: 220, height: 6)
                    Rectangle()
                        .fill(Color(red: 0.34, green: 0.90, blue: 0.25))
                        .frame(width: max(4, 220 * min(1.0, max(0.0, progress))), height: 6)
                        .animation(.linear(duration: 0.12), value: progress)
                }
            }
        }
    }
}
