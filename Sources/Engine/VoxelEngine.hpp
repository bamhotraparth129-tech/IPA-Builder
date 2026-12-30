#pragma once
// Minerva C++ game-mechanics core.
//
// This header is the single source of truth for gameplay rules that used to
// live in VoxelWorldController.swift / GameDefinitions.swift:
//   * block registry (ids match Swift BlockType.allCases order exactly)
//   * deterministic terrain generation (biome, height, ores, caves, structures)
//   * face-culled chunk meshing grouped by block type
//   * player + boat physics, survival timers
//   * block simulation ticks (falling, flowing water, crops, furnace)
//   * redstone power propagation, sensors, piston push sets, TNT cell sets
//   * mob steering/combat decisions, villager BFS pathing + schedules
//   * mining times, crafting/enchant/XP formulas, gear tables, treasure scan
//   * a budgeted, nearest-first chunk job scheduler (the freeze fix)
//
// The Swift layer keeps only platform glue: SceneKit nodes, gestures, sound,
// networking transport and SwiftUI state. It calls into this engine through
// MVMinervaEngine (MVMinervaEngine.mm) and applies the edits it returns.
//
// Threading contract: every public method is called with the engine mutex
// held by the bridge, OR on a single worker thread. World mutation methods
// (setBlock/tick/applyGeneratedChunk) must run under that mutex; chunk
// generation and meshing are pure reads of (dimension + seed + modified
// set snapshot) and are safe to run for several chunks in parallel.

#include <array>
#include <cstdint>
#include <functional>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace minerva {

// ---------------------------------------------------------------------------
// Block registry. Ids are 0=Air, then Swift BlockType.allCases order.
// Names are the Swift raw values, so saves/HUD are unchanged.
// ---------------------------------------------------------------------------
enum class BlockId : uint16_t {
    Air = 0,
    Grass, SnowGrass, Snow, Dirt, Sand, Clay, Ice, Water,
    Wood, SpruceLog, BirchLog, Leaves, Crop,
    Stone, Cobblestone, MossyCobble, StoneBricks, Bricks, Sandstone, Bedrock,
    CoalOre, IronOre, GoldOre, DiamondOre, EmeraldOre, RedstoneOre, QuartzOre,
    Planks, SprucePlanks, BirchPlanks, CraftingTable, Furnace, Bookshelf,
    Bed, Door, Chest, Wool, Glass,
    Torch, SoulTorch, RedstoneDust, Lever, Piston, TNT, Portal,
    PressurePlate, Repeater, RedstoneLamp, Button,
    SeaLantern, Prismarine, Amethyst, Netherrack, SoulSand, Glowstone, Magma,
    EndStone, Obsidian, EndCrystal
};
inline constexpr uint16_t kBlockCount = 59;

const char* blockName(BlockId id);                 // Swift rawValue, "" for Air
BlockId blockIdFromName(const std::string& name);  // Air for unknown/""
bool isTranslucent(BlockId id);
bool isPassable(BlockId id);
bool obeysGravity(BlockId id);
bool emitsLight(BlockId id);
bool isChunkMeshBlock(BlockId id, int y);          // y in 0..11, opaque, not door/bed
double miningHardness(BlockId id);                 // inf for bedrock

enum class Dimension : int { Overworld = 0, Hell = 1, Endgame = 2 };
enum class Biome : int { Plains, Desert, Forest, Highlands, Ocean, Beach, Swamp, Taiga, Jungle, Hell, Endgame };

struct Coord {
    int x = 0, y = 0, z = 0;
    bool operator==(const Coord& o) const { return x == o.x && y == o.y && z == o.z; }
    bool operator<(const Coord& o) const {
        if (x != o.x) return x < o.x;
        if (y != o.y) return y < o.y;
        return z < o.z;
    }
};
struct CoordHash {
    size_t operator()(const Coord& c) const noexcept {
        // splitmix-style mixing; matches the deterministic world hash family.
        uint64_t h = 0x9E3779B97F4A7C15ull;
        auto mix = [&](uint64_t v) { h ^= v + 0x9E3779B97F4A7C15ull + (h << 6) + (h >> 2); };
        mix(static_cast<uint32_t>(c.x)); mix(static_cast<uint32_t>(c.y)); mix(static_cast<uint32_t>(c.z));
        return static_cast<size_t>(h);
    }
};
struct ChunkCoord {
    int cx = 0, cz = 0;
    bool operator==(const ChunkCoord& o) const { return cx == o.cx && cz == o.cz; }
    bool operator<(const ChunkCoord& o) const { return cx != o.cx ? cx < o.cx : cz < o.cz; }
};
struct ChunkCoordHash {
    size_t operator()(const ChunkCoord& c) const noexcept {
        return (static_cast<size_t>(static_cast<uint32_t>(c.cx)) * 73856093u) ^
               (static_cast<size_t>(static_cast<uint32_t>(c.cz)) * 19349663u);
    }
};

// One block change. id == Air means "remove".
struct Edit {
    int x = 0, y = 0, z = 0;
    BlockId id = BlockId::Air;
};

// Deterministic RNG (splitmix64 stream). Replaces Swift Int.random / hash
// scatter so generation is identical on every thread and every load.
struct Rng {
    uint64_t state = 0;
    explicit Rng(uint64_t seed = 0) : state(seed) {}
    uint64_t next() {
        uint64_t z = (state += 0x9E3779B97F4A7C15ull);
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
        return z ^ (z >> 31);
    }
    int range(int lo, int hi) {  // inclusive, lo<=hi
        return lo + static_cast<int>(next() % static_cast<uint64_t>(hi - lo + 1));
    }
    float uniform(float lo, float hi) {
        const float t = static_cast<float>(next() >> 40) / static_cast<float>(1u << 24);
        return lo + t * (hi - lo);
    }
};
uint64_t hashCoords(int x, int y, int z);  // same constants Swift used
uint64_t hashChunk(int cx, int cz, uint64_t salt);

// ---------------------------------------------------------------------------
// Terrain (pure functions of x/z/dimension — no world state needed).
// ---------------------------------------------------------------------------
Biome biomeAt(int x, int z, Dimension dim);
int terrainHeight(int x, int z, Biome biome);
bool isCavePocket(int x, int y, int z, int surfaceHeight);
BlockId oreForCoordinate(int x, int y, int z);
BlockId blockTypeFor(Biome biome, Dimension dim, int x, int y, int z, int surfaceHeight);
// Terrain-only block at a cell (no structures/caves beyond isCavePocket).
// Used for ungenerated neighbours (border meshing, spawn height, physics).
// Seeded variants: (offX, offZ) shift the biome/height/cave fields and
// oreSalt re-rolls hash scatter, so each world seed yields different terrain.
BlockId terrainBlockAt(int x, int y, int z, Dimension dim);
BlockId terrainBlockAt(int x, int y, int z, Dimension dim, int offX, int offZ, int oreSalt);

// ---------------------------------------------------------------------------
// Chunk mesh: one group per block id, vertices at integer cell bounds
// (cell centre +/- 0.5, exactly like the previous Swift mesher).
// ---------------------------------------------------------------------------
struct MeshGroup {
    BlockId block = BlockId::Air;
    int face = 0;  // 0 = side, 1 = top (+Y), 2 = bottom (-Y): per-face textures
    std::vector<float> positions;  // xyz triples
    std::vector<float> normals;    // xyz triples
    std::vector<float> uvs;        // uv pairs
    std::vector<uint32_t> indices;
};
struct ChunkMesh {
    int cx = 0, cz = 0;
    std::vector<MeshGroup> groups;
    size_t faceCount() const;
};

// ---------------------------------------------------------------------------
// Minecraft-style 16x16x16 vertical chunk section + VisGraph face connectivity.
// Direction indices: 0=+X, 1=-X, 2=+Y, 3=-Y, 4=+Z, 5=-Z.
// Bit (entry * 6 + exit) of visMask is 1 when air/translucent flood-fill can
// flow from section face `entry` to section face `exit`.
// ---------------------------------------------------------------------------
struct ChunkSectionCoord {
    int cx = 0, sy = 0, cz = 0;
    bool operator==(const ChunkSectionCoord& o) const {
        return cx == o.cx && sy == o.sy && cz == o.cz;
    }
    bool operator<(const ChunkSectionCoord& o) const {
        if (cx != o.cx) return cx < o.cx;
        if (sy != o.sy) return sy < o.sy;
        return cz < o.cz;
    }
};
struct ChunkSectionCoordHash {
    size_t operator()(const ChunkSectionCoord& c) const noexcept {
        return (static_cast<size_t>(static_cast<uint32_t>(c.cx)) * 73856093u) ^
               (static_cast<size_t>(static_cast<uint32_t>(c.sy)) * 19349663u) ^
               (static_cast<size_t>(static_cast<uint32_t>(c.cz)) * 83492791u);
    }
};
struct ChunkSectionMesh {
    int cx = 0, sy = 0, cz = 0;
    uint64_t visMask = 0;
    std::vector<MeshGroup> groups;
    size_t faceCount() const;
};
struct SectionVisibilityInput {
    int cx = 0, sy = 0, cz = 0;
    uint64_t visMask = 0;
};
inline constexpr uint64_t kVisAllMask = (1ull << 36) - 1ull;

// ---------------------------------------------------------------------------
// Player / boat physics (ported from the render-loop code in Swift).
// playerPos convention is preserved: y is the eye point, feet = y - 1.65.
// ---------------------------------------------------------------------------
struct PlayerStepInput {
    float x = 0, y = 0, z = 0;          // eye position
    float vy = 0;
    bool hasFallStart = false;
    float fallStartY = 0;
    float yaw = 0, pitch = 0;
    float moveStrafe = 0, moveForward = 0;  // SwiftUI moveInput components
    float dt = 0.016f;
    bool creative = true;
    bool sprinting = false;
    float stamina = 100;
    int hunger = 20;
    bool hasSpeedPotion = false;
    bool dolphinNear = false;
    bool autoJump = false;
    float jumpVelocity = 0;             // >0 requests a jump this step
};
struct PlayerStepOutput {
    float x = 0, y = 0, z = 0, vy = 0;
    bool hasFallStart = false;
    float fallStartY = 0;
    bool headSubmerged = false;
    bool inWater = false;
    int landedFallDamage = 0;
    bool magmaHazard = false;           // standing on magma (Swift times the burn)
    bool onGround = false;
};

struct BoatStepInput {
    float x = 0, y = 0, z = 0, yaw = 0, speed = 0;
    float steer = 0, forward = 0, dt = 0.016f;
    float timeSeconds = 0;
};
struct BoatStepOutput {
    float x = 0, y = 0, z = 0, yaw = 0, speed = 0;
    float travelled = 0;                // distance this step
    bool supported = false;
};

// ---------------------------------------------------------------------------
// Survival timers (oxygen / stamina / hunger / regen / starvation).
// ---------------------------------------------------------------------------
struct SurvivalState {
    int health = 20, hunger = 20, oxygen = 10;
    float stamina = 100;
    float staminaRecoveryDelay = 0;
    float oxygenTickTimer = 0, drowningTimer = 0;
    float regenerationTickTimer = 0, naturalRegenerationTimer = 0, starvationTimer = 0;
    float hungerDrainTimer = 0;
};
struct SurvivalInput {
    float dt = 0;
    bool survival = false;
    bool headSubmerged = false;
    bool moving = false, canSprint = false;
    bool hasWaterBreathing = false, hasRegeneration = false;
    bool snowstorm = false;
    bool overworld = true;
    bool shouldDrainHunger = false;     // computed by caller cadence (Swift: 5.5s/9s)
};
struct SurvivalEvent { int damage = 0; const char* reason = ""; };

// ---------------------------------------------------------------------------
// Furnace.
// ---------------------------------------------------------------------------
struct FurnaceState {
    double burnRemaining = 0, smeltProgress = 0;
    int queued = 0;
};
struct FurnaceStep { bool consumedCoal = false; int smelted = 0; };

// ---------------------------------------------------------------------------
// Mobs. Swift owns the SCNNode for every mob; the engine owns the decision:
// target selection, yaw, speeds, attack/explosion events, hp changes.
// See mobStep() — snapshots go in, decisions come out, nodes stay in Swift.
// ---------------------------------------------------------------------------
enum class MobKind : int {
    Sheep, Pig, Cow, Chicken, Wolf, Fox, Bear, Fish, Dolphin, Turtle,
    Guardian, Villager, Slime, Zombie, Skeleton, Creeper, Enderman,
    EnderDragon, IronGolem, Spider, Blaze
};
MobKind mobKindFromName(const std::string& name);
const char* mobKindName(MobKind k);
bool mobIsHostile(MobKind k);

struct MobState {
    MobKind kind = MobKind::Sheep;
    float x = 0, y = 0, z = 0, yaw = 0;
    int hp = 10;
    float wanderTimer = 1, attackCooldown = 1.5f, velocityY = 0;
    float knockbackX = 0, knockbackZ = 0;
    bool isTamed = false, isSitting = false, isGuarding = false;
    bool petGuardMoving = false;
    bool isBaby = false, isElderGuardian = false;
    float ageTimer = 0, petRegenTimer = 0, loveTimer = 0, breedCooldown = 0;
    float raidDamageCooldown = 0;
    float creeperFuseRemaining = 1.45f;
    bool creeperPrimed = false;
    int dragonPhase = 0;  // 0 circling, 1 diving, 2 perching
    float dragonPhaseTimer = 4, dragonHealTimer = 0;
    bool isSleeping = false;
    bool hasGuard = false;
    float guardX = 0, guardY = 0, guardZ = 0;
    bool hasHome = false, hasWork = false;
    float homeX = 0, homeY = 0, homeZ = 0, workX = 0, workY = 0, workZ = 0;
    uint32_t idHash = 0;  // stable per-mob hash (Swift used UUID hashValue)
};
struct MobContext {
    float playerX = 0, playerY = 0, playerZ = 0, playerYaw = 0;
    bool isNight = false;
    bool dolphinGuideActive = false;
    bool hasTreasureTarget = false;
    float treasureX = 0, treasureZ = 0;
    float timeSeconds = 0;
    bool hasNearbyEndCrystal = false;  // filled by caller (needs block scan around each dragon)
};
struct MobEvent {
    enum Type { Arrow, DamageMob, ExplodeCreeper, DamagePlayer, HealMob, TeleportToPlayer } type = Arrow;
    int mobIndex = -1;      // shooter / actor
    int otherIndex = -1;    // victim for DamageMob
    float fromX = 0, fromY = 0, fromZ = 0, toX = 0, toY = 0, toZ = 0;
    bool fiery = false;
    int damage = 0;
};
struct MobStepResult {
    int miningFatigueForPlayer = 0;     // >0: elder guardian nearby
    std::vector<MobEvent> events;
};

// ---------------------------------------------------------------------------
// Tools / gear / mining / crafting / enchanting (pure rule tables).
// ---------------------------------------------------------------------------
enum class ToolKind : int { Pickaxe, Axe, Shovel, Sword, FishingRod };
enum class GearTier : int { Wood, Iron, Diamond };
double toolSpeedBonus(ToolKind tool, BlockId block);
int toolAttackDamage(ToolKind tool);
int gearMaxDurability(GearTier tier);
int gearAttackDamage(GearTier tier);
int gearArmorPoints(GearTier tier);
// Seconds-equivalent mining power (Swift's miningPower formula). +inf in creative.
double miningPower(BlockId block, ToolKind tool, GearTier tier, int toolDurability,
                   int efficiencyLevel, bool hasHaste, bool underwater,
                   bool miningFatigue, bool creative);
int totalXPRequired(int level);
int enchantmentCost(int baseCost, int currentLevel);
bool canAffordAll(const std::vector<std::pair<BlockId, int>>& cost,
                  const std::function<int(BlockId)>& countOf);
// Generic leaf-decay scan (ported): returns cells to remove around a break.
std::vector<Coord> decayedLeavesAround(const std::function<BlockId(int,int,int)>& at, Coord broken);

// ---------------------------------------------------------------------------
// Engine: world state + generation + meshing + simulation ticks.
// ---------------------------------------------------------------------------
class Engine {
public:
    static constexpr int kChunkSize = 16;
    static constexpr int kMinY = -64;
    static constexpr int kMaxY = 315;
    static constexpr int kWorldHeight = kMaxY - kMinY + 1;
    static constexpr int kChunkRadius = 1;

    void reset(Dimension dim);
    void reset(Dimension dim, uint64_t seed);  // seeded world generation
    void setSeed(uint64_t seed);
    uint64_t seed() const { return seed_; }
    Dimension dimension() const { return dimension_; }

    // --- world storage -----------------------------------------------------
    BlockId blockAt(int x, int y, int z) const;       // edits/generated, else terrain fallback
    BlockId storedBlockAt(int x, int y, int z) const; // edits/generated only, Air if absent
    bool isPlayerModified(int x, int y, int z) const;
    void setBlock(int x, int y, int z, BlockId id, bool playerModified);
    void applyEdits(const std::vector<Edit>& edits, bool playerModified);
    void seedSavedEdits(const std::vector<Edit>& edits);  // loaded save blocks
    int highestSolidY(int x, int z) const;
    Coord safeSpawnCoord(int targetX, int targetY, int targetZ, bool hasCustom) const;
    std::vector<Edit> modifiedEdits() const;          // player delta for saving

    // --- generation & meshing (safe on worker threads) ---------------------
    // Deterministic edits for one chunk. Does not mutate the world; the caller
    // applies them with applyEdits(..., false). Player-modified cells win.
    std::vector<Edit> generateChunkEdits(int cx, int cz, Dimension dim) const;
    // Face-culled mesh. Neighbouring columns come from blockAt(), so borders
    // are correct even before neighbour chunks are generated.
    ChunkMesh buildChunkMesh(int cx, int cz) const;
    // Minecraft-style 16x16x16 section meshes with precomputed 6x6 face-portal
    // connectivity (VisGraph). Empty sections are omitted.
    std::vector<ChunkSectionMesh> buildChunkSectionMeshes(int cx, int cz) const;
    // Computes the 36-bit face-to-face air/translucent connectivity mask for a
    // single 16x16x16 section (used for cave / flood-fill occlusion culling).
    uint64_t computeSectionVisMask(int cx, int sy, int cz) const;
    // Combined flood-fill cave culling + 3D camera frustum culling. Starts at
    // the camera's 16x16x16 section, floods through open portals without
    // backtracking, and discards sections outside the camera view frustum.
    static std::vector<ChunkSectionCoord> visibleSections(
        float eyeX, float eyeY, float eyeZ,
        float fwdX, float fwdY, float fwdZ,
        float cosHalfFov, float viewDistance,
        const std::vector<SectionVisibilityInput>& loadedSections);
    // Legacy scaffold behaviour kept for the old bridge test calls.
    std::vector<Edit> generateTestChunkEdits(int cx, int cz) const;

    // --- simulation ticks (budgeted; active-cell sets, no full scans) ------
    std::vector<Edit> stepFallingBlocks(int budget = 256);
    std::vector<Edit> stepFlowingWater(int budget = 256);
    struct CropChange { Coord at; int stage; bool hydrated; };
    std::vector<CropChange> stepCropGrowth(bool rain, bool snowstorm, bool overworld);
    void setCropStage(Coord c, int stage) { crops_[c] = stage; }
    bool isCropHydrated(Coord crop) const;
    FurnaceStep tickFurnace(FurnaceState& st, bool coalAvailable, double dt);

    // --- physics / survival -------------------------------------------------
    PlayerStepOutput stepPlayer(const PlayerStepInput& in,
                                const std::set<Coord>& openDoors) const;
    BoatStepOutput stepBoat(const BoatStepInput& in) const;
    SurvivalEvent tickSurvival(SurvivalState& st, const SurvivalInput& in) const;

    // --- redstone ------------------------------------------------------------
    std::set<Coord> poweredCoords(const std::set<Coord>& sources) const;
    std::set<Coord> pressedPressurePlates(const std::array<float,3>& playerPos,
                                          const std::vector<std::array<float,3>>& mobPositions) const;
    std::vector<Edit> pistonPushEdits(Coord piston, int dx, int dy, int dz) const;
    std::vector<Coord> tntCells(Coord center) const;
    void noteBlockForSimulation(Coord c, BlockId id);  // keeps active sets fresh on edits

    struct ArrowState { float x=0,y=0,z=0,vx=0,vy=0,vz=0,life=3; };
    struct ArrowStep { float x=0,y=0,z=0,vx=0,vy=0,vz=0,life=0; bool hitSolid=false,hitPlayer=false,expired=false; };
    ArrowStep stepArrow(ArrowState& a, float playerX, float playerY, float playerZ, float dt) const;

    // --- pending generation side-effects (drained by the bridge) -------------
    void notePendingSpawn(const MobState& m) { pendingSpawns_.push_back(m); }
    void notePendingChestLoot(Coord c, const std::vector<std::pair<BlockId,int>>& loot) {
        pendingChestLoot_[c] = loot;
    }
    std::vector<MobState> drainPendingSpawns() { auto v = pendingSpawns_; pendingSpawns_.clear(); return v; }
    std::unordered_map<Coord, std::vector<std::pair<BlockId,int>>, CoordHash> drainPendingChestLoot() {
        auto v = pendingChestLoot_; pendingChestLoot_.clear(); return v;
    }
    // Crop stages written during generation (village farm plots).
    std::unordered_map<Coord,int,CoordHash> drainGeneratedCropStages() {
        auto v = generatedCrops_; generatedCrops_.clear(); return v;
    }

    // --- mobs / villagers ------------------------------------------------------
    MobStepResult mobStep(std::vector<MobState>& mobs, float dt, const MobContext& ctx,
                          Rng& rng) const;
    // Villager BFS (search radius 20, 700-cell cap — same limits as Swift).
    std::vector<std::array<float,3>> villagerPath(float sx, float sy, float sz,
                                                  float tx, float ty, float tz) const;
    // Nearest bed / workstation for a villager (bounded 33x7x33 scan done by caller data).
    std::optional<Coord> nearestBlockOfType(BlockId wanted, float px, float py, float pz) const;
    MobKind professionBlockToKindHint();  // (kept tiny: see cpp)
    // Treasure compass: best chest candidate near the player.
    std::optional<Coord> scanForTreasure(float px, float py, float pz) const;

private:
    Dimension dimension_ = Dimension::Overworld;
    uint64_t seed_ = 0;  // 0 = legacy unseeded terrain; real worlds store a random seed
    int seedOffX_ = 0, seedOffZ_ = 0, seedSalt_ = 0;
    std::unordered_map<Coord, BlockId, CoordHash> blocks_;
    std::unordered_set<Coord, CoordHash> modified_;
    std::unordered_set<Coord, CoordHash> fallingActive_, waterActive_;
    std::unordered_set<Coord, CoordHash> pressurePlates_;
    mutable std::unordered_map<Coord, int, CoordHash> crops_;
    mutable std::vector<MobState> pendingSpawns_;
    mutable std::unordered_map<Coord, std::vector<std::pair<BlockId,int>>, CoordHash> pendingChestLoot_;
    mutable std::unordered_map<Coord, int, CoordHash> generatedCrops_;
    int cropGrowthCycle_ = 0;
    void rebuildSimulationHintsFrom(const std::vector<Edit>& edits);
    bool villagerCellWalkable(int cx, int cz, int fromY, int& floorYOut) const;
};

// ---------------------------------------------------------------------------
// Budgeted chunk scheduler — the freeze fix at the engine level.
// Jobs are nearest-first; takeJobs() never returns more than `maxJobs`, and
// a generation counter invalidates stale work after teleports/dimension
// changes. Workers call generateChunkEdits/buildChunkMesh off the main
// thread; the main thread only installs finished meshes (1 per frame).
// ---------------------------------------------------------------------------
class ChunkScheduler {
public:
    struct Job { int cx = 0, cz = 0; float distSq = 0; };
    void retarget(int playerChunkX, int playerChunkZ, int radius,
                  const std::set<ChunkCoord>& alreadyLoaded);
    void invalidateAll() { queue_.clear(); queued_.clear(); ++generation_; }
    uint64_t generation() const { return generation_; }
    // Pop up to maxJobs nearest jobs admitted under `generation`.
    std::vector<Job> takeJobs(int maxJobs);
    bool empty() const { return queue_.empty(); }
    size_t pending() const { return queue_.size(); }
private:
    std::vector<Job> queue_;
    std::set<ChunkCoord> queued_;
    uint64_t generation_ = 1;
};

}  // namespace minerva
