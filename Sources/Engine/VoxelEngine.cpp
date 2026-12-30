#include "VoxelEngine.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>

namespace minerva {
namespace {

constexpr double kInf = std::numeric_limits<double>::infinity();

// Swift's abs((x &* 73856093) ^ ...) pattern: 32-bit wrapping multiply-xor.
inline int32_t wrapMul(int32_t a, int32_t b) {
    return static_cast<int32_t>(static_cast<uint32_t>(a) * static_cast<uint32_t>(b));
}
inline int wrand3(int x, int y, int z) {  // returns 0..99 like Swift's % 100 hashes
    uint32_t h = static_cast<uint32_t>(wrapMul(x, 73856093))
               ^ static_cast<uint32_t>(wrapMul(y, 19349663))
               ^ static_cast<uint32_t>(wrapMul(z, 83492791));
    return static_cast<int>(h % 100u);
}
// Seeded variant: salt (derived from the world seed) re-rolls the scatter so
// a new-seed world has different ores/features, not just shifted terrain.
inline int wrand3Seeded(int x, int y, int z, int salt) {
    return wrand3(x + salt * 1013904223, y + salt * 1664525, z - salt * 22695477);
}
inline bool inSet(BlockId id, std::initializer_list<BlockId> ids) {
    for (BlockId b : ids) if (b == id) return true;
    return false;
}
inline float lerpF(float a, float b, float t) { return a + (b - a) * t; }
inline float dist2d(float ax, float az, float bx, float bz) {
    const float dx = ax - bx, dz = az - bz;
    return std::sqrt(dx * dx + dz * dz);
}
inline float dist3d(float ax, float ay, float az, float bx, float by, float bz) {
    const float dx = ax - bx, dy = ay - by, dz = az - bz;
    return std::sqrt(dx * dx + dy * dy + dz * dz);
}
inline float yawToward(float dx, float dz) { return std::atan2(-dx, -dz); }

}  // namespace

// ---------------------------------------------------------------------------
// Block registry (order = Swift BlockType.allCases; names = Swift rawValues).
// ---------------------------------------------------------------------------
const char* blockName(BlockId id) {
    switch (id) {
        case BlockId::Air: return "";
        case BlockId::Grass: return "Grass";
        case BlockId::SnowGrass: return "SnowGrass";
        case BlockId::Snow: return "Snow";
        case BlockId::Dirt: return "Dirt";
        case BlockId::Sand: return "Sand";
        case BlockId::Clay: return "Clay";
        case BlockId::Ice: return "Ice";
        case BlockId::Water: return "Water";
        case BlockId::Wood: return "OakLog";
        case BlockId::SpruceLog: return "SpruceLog";
        case BlockId::BirchLog: return "BirchLog";
        case BlockId::Leaves: return "Leaves";
        case BlockId::Crop: return "Crop";
        case BlockId::Stone: return "Stone";
        case BlockId::Cobblestone: return "Cobble";
        case BlockId::MossyCobble: return "MossCobble";
        case BlockId::StoneBricks: return "StoneBrick";
        case BlockId::Bricks: return "Bricks";
        case BlockId::Sandstone: return "Sandstone";
        case BlockId::Bedrock: return "Bedrock";
        case BlockId::CoalOre: return "CoalOre";
        case BlockId::IronOre: return "IronOre";
        case BlockId::GoldOre: return "GoldOre";
        case BlockId::DiamondOre: return "DiamondOre";
        case BlockId::EmeraldOre: return "EmeraldOre";
        case BlockId::RedstoneOre: return "RedstoneOre";
        case BlockId::QuartzOre: return "QuartzOre";
        case BlockId::Planks: return "OakPlanks";
        case BlockId::SprucePlanks: return "SprucePlank";
        case BlockId::BirchPlanks: return "BirchPlank";
        case BlockId::CraftingTable: return "CraftTable";
        case BlockId::Furnace: return "Furnace";
        case BlockId::Bookshelf: return "Bookshelf";
        case BlockId::Bed: return "Bed";
        case BlockId::Door: return "Door";
        case BlockId::Chest: return "Chest";
        case BlockId::Wool: return "Wool";
        case BlockId::Glass: return "Glass";
        case BlockId::Torch: return "Torch";
        case BlockId::SoulTorch: return "SoulTorch";
        case BlockId::RedstoneDust: return "Redstone";
        case BlockId::Lever: return "Lever";
        case BlockId::Piston: return "Piston";
        case BlockId::TNT: return "TNT";
        case BlockId::Portal: return "Portal";
        case BlockId::PressurePlate: return "PressurePlate";
        case BlockId::Repeater: return "Repeater";
        case BlockId::RedstoneLamp: return "RedstoneLamp";
        case BlockId::Button: return "Button";
        case BlockId::SeaLantern: return "SeaLantern";
        case BlockId::Prismarine: return "Prismarine";
        case BlockId::Amethyst: return "Amethyst";
        case BlockId::Netherrack: return "Netherrack";
        case BlockId::SoulSand: return "SoulSand";
        case BlockId::Glowstone: return "Glowstone";
        case BlockId::Magma: return "Magma";
        case BlockId::EndStone: return "EndStone";
        case BlockId::Obsidian: return "Obsidian";
        case BlockId::EndCrystal: return "Crystal";
    }
    return "";
}

BlockId blockIdFromName(const std::string& name) {
    if (name.empty()) return BlockId::Air;
    for (uint16_t i = 1; i <= kBlockCount; ++i) {
        const BlockId id = static_cast<BlockId>(i);
        if (name == blockName(id)) return id;
    }
    return BlockId::Air;
}

bool isTranslucent(BlockId id) {
    return inSet(id, {BlockId::Glass, BlockId::Water, BlockId::Ice, BlockId::Torch,
                      BlockId::SoulTorch, BlockId::RedstoneDust, BlockId::Lever,
                      BlockId::PressurePlate, BlockId::Repeater, BlockId::Button,
                      BlockId::Crop, BlockId::Portal, BlockId::EndCrystal});
}
bool isPassable(BlockId id) {
    return id == BlockId::Air ||
           inSet(id, {BlockId::Water, BlockId::Torch, BlockId::SoulTorch, BlockId::RedstoneDust,
                      BlockId::Lever, BlockId::PressurePlate, BlockId::Repeater, BlockId::Button,
                      BlockId::Crop, BlockId::Portal});
}
bool obeysGravity(BlockId id) { return id == BlockId::Sand || id == BlockId::Snow; }
bool emitsLight(BlockId id) {
    return inSet(id, {BlockId::Torch, BlockId::SoulTorch, BlockId::Glowstone, BlockId::Magma,
                      BlockId::SeaLantern, BlockId::EndCrystal, BlockId::Portal,
                      BlockId::RedstoneDust, BlockId::Furnace, BlockId::RedstoneLamp});
}
bool isChunkMeshBlock(BlockId id, int y) {
    return y >= -64 && y <= 315 && id != BlockId::Air && !isTranslucent(id) &&
           id != BlockId::Door && id != BlockId::Bed;
}
double miningHardness(BlockId id) {
    if (id == BlockId::Bedrock) return kInf;
    if (id == BlockId::Obsidian) return 8.0;
    if (inSet(id, {BlockId::Stone, BlockId::Cobblestone, BlockId::MossyCobble,
                   BlockId::StoneBricks, BlockId::Furnace})) return 3.2;
    if (inSet(id, {BlockId::IronOre, BlockId::GoldOre, BlockId::DiamondOre, BlockId::EmeraldOre,
                   BlockId::RedstoneOre, BlockId::QuartzOre, BlockId::CoalOre})) return 3.8;
    if (inSet(id, {BlockId::Wood, BlockId::SpruceLog, BlockId::BirchLog, BlockId::Planks,
                   BlockId::SprucePlanks, BlockId::BirchPlanks, BlockId::CraftingTable,
                   BlockId::Bookshelf, BlockId::Chest, BlockId::Door})) return 2.0;
    if (inSet(id, {BlockId::Sand, BlockId::Dirt, BlockId::Grass, BlockId::SnowGrass,
                   BlockId::Snow, BlockId::Clay, BlockId::SoulSand, BlockId::Netherrack})) return 0.8;
    if (inSet(id, {BlockId::Leaves, BlockId::Wool, BlockId::Crop, BlockId::Torch,
                   BlockId::SoulTorch, BlockId::RedstoneDust, BlockId::Lever, BlockId::PressurePlate,
                   BlockId::Repeater, BlockId::Button, BlockId::Glass, BlockId::Water,
                   BlockId::Ice})) return 0.35;
    return 1.5;
}

uint64_t hashCoords(int x, int y, int z) {
    uint64_t h = static_cast<uint32_t>(wrapMul(x, 73856093))
               ^ (static_cast<uint64_t>(static_cast<uint32_t>(wrapMul(y, 19349663))) << 21)
               ^ (static_cast<uint64_t>(static_cast<uint32_t>(wrapMul(z, 83492791))) << 42);
    h ^= h >> 29; h *= 0xBF58476D1CE4E5B9ull; h ^= h >> 32;
    return h;
}
uint64_t hashChunk(int cx, int cz, uint64_t salt) {
    return hashCoords(cx, 0, cz) ^ (salt + 0x9E3779B97F4A7C15ull);
}

// ---------------------------------------------------------------------------
// Terrain generation (ported formulas from GameDefinitions/VoxelWorldController).
// ---------------------------------------------------------------------------
Biome biomeAt(int x, int z, Dimension dim) {
    if (dim == Dimension::Hell) return Biome::Hell;
    if (dim == Dimension::Endgame) return Biome::Endgame;

    // Large, coherent biome regions. A jittered Voronoi map gives each region
    // one biome identity instead of mixing several high-frequency noise masks.
    // Region centers are deterministic and independent of chunk generation order.
    constexpr int region = 224;
    constexpr int half = region / 2;
    auto mix = [](uint32_t v) {
        v ^= v >> 16; v *= 0x7feb352du;
        v ^= v >> 15; v *= 0x846ca68bu;
        v ^= v >> 16; return v;
    };
    auto cellHash = [&](int gx, int gz) {
        const uint32_t a = mix(static_cast<uint32_t>(gx) ^ 0x9e3779b9u);
        const uint32_t b = mix(static_cast<uint32_t>(gz) ^ 0x85ebca6bu);
        return mix(a ^ (b + 0x27d4eb2du));
    };
    int bestX = 0, bestZ = 0;
    uint64_t bestDistance = UINT64_MAX;
    uint32_t bestHash = 0;
    const int cellX = static_cast<int>(std::floor(static_cast<double>(x) / region));
    const int cellZ = static_cast<int>(std::floor(static_cast<double>(z) / region));
    for (int dz = -1; dz <= 1; ++dz) for (int dx = -1; dx <= 1; ++dx) {
        const int gx = cellX + dx, gz = cellZ + dz;
        const uint32_t h = cellHash(gx, gz);
        const int sx = gx * region + half + static_cast<int>(h % 97u) - 48;
        const int sz = gz * region + half + static_cast<int>((h >> 8) % 97u) - 48;
        const int64_t ddx = static_cast<int64_t>(x) - sx;
        const int64_t ddz = static_cast<int64_t>(z) - sz;
        const uint64_t d = static_cast<uint64_t>(ddx * ddx + ddz * ddz);
        if (d < bestDistance) { bestDistance = d; bestX = sx; bestZ = sz; bestHash = h; }
    }
    (void)bestX; (void)bestZ;
    // Weighted distribution: temperate biomes are common; ocean and jungle are rarer.
    const uint32_t biomeRoll = bestHash % 100u;
    if (biomeRoll < 8) return Biome::Ocean;
    if (biomeRoll < 13) return Biome::Beach;
    if (biomeRoll < 24) return Biome::Desert;
    if (biomeRoll < 35) return Biome::Taiga;
    if (biomeRoll < 44) return Biome::Jungle;
    if (biomeRoll < 54) return Biome::Highlands;
    if (biomeRoll < 63) return Biome::Swamp;
    if (biomeRoll < 79) return Biome::Forest;
    return Biome::Plains;
}

int terrainHeight(int x, int z, Biome biome) {
    if (biome == Biome::Hell) {
        const int h = static_cast<int>(std::round(67.0 + std::abs(std::sin(x * 0.027 - z * 0.019)) * 3.8));
        return std::max(61, std::min(78, h));
    }
    if (biome == Biome::Endgame) {
        const int h = static_cast<int>(std::round(67.0 + std::cos(x * 0.017) * std::cos(z * 0.017) * 2.5));
        return std::max(61, std::min(78, h));
    }
    // Match the Swift terrain profile blend: broad sampling smooths biome
    // boundaries without flattening hills and valleys inside each biome.
    const double fx = x, fz = z;
    const double broad = std::sin(fx * 0.22) * std::cos(fz * 0.22) * 1.8
                       + std::sin((fx + fz) * 0.11) * 1.2;
    const double rolling = std::sin(fx * 0.028 + fz * 0.014) * 1.15;
    double weightedBase = 0.0, weightedAmplitude = 0.0, totalWeight = 0.0;
    for (int dz = -48; dz <= 48; dz += 24) {
        for (int dx = -48; dx <= 48; dx += 24) {
            const Biome sample = biomeAt(x + dx, z + dz, Dimension::Overworld);
            double base = 67.0, amplitude = 0.75;
            switch (sample) {
                case Biome::Ocean: base = 64; amplitude = 0.25; break;
                case Biome::Beach: base = 65; amplitude = 0.28; break;
                case Biome::Swamp: base = 65; amplitude = 0.30; break;
                case Biome::Taiga: base = 67; amplitude = 0.55; break;
                case Biome::Jungle: base = 67; amplitude = 0.55; break;
                case Biome::Plains: base = 67; amplitude = 0.45; break;
                case Biome::Desert: base = 67; amplitude = 0.50; break;
                case Biome::Forest: base = 67; amplitude = 0.55; break;
                case Biome::Highlands: base = 67; amplitude = 0.65; break;
                case Biome::Hell: base = 67; amplitude = 0.90; break;
                case Biome::Endgame: base = 67; amplitude = 0.75; break;
            }
            const double distance2 = static_cast<double>(dx * dx + dz * dz);
            const double weight = 1.0 / (1.0 + distance2 / 1800.0);
            weightedBase += base * weight;
            weightedAmplitude += amplitude * weight;
            totalWeight += weight;
        }
    }
    const double blendedBase = weightedBase / totalWeight;
    const double blendedAmplitude = weightedAmplitude / totalWeight;
    const int raw = static_cast<int>(std::round(blendedBase + broad * blendedAmplitude
                                                + rolling * 0.25));
    return std::max(63, std::min(70, raw));
}

bool isCavePocket(int x, int y, int z, int surfaceHeight) {
    if (y <= -60 || y >= surfaceHeight - 3) return false;
    // Multi-scale 3D density field creates connected caverns and winding tunnels.
    const double broad = std::sin(x * 0.055 + y * 0.041) * std::cos(z * 0.052 - y * 0.037);
    const double tunnelA = std::sin(x * 0.105 + z * 0.071 + std::sin(y * 0.045) * 1.8);
    const double tunnelB = std::cos(z * 0.097 - y * 0.083 + std::cos(x * 0.039) * 1.5);
    const double branch = std::sin((x + z) * 0.061 - y * 0.052);
    const bool cavern = broad > 0.69 && tunnelA > -0.18;
    const bool windingTunnel = (std::abs(tunnelA) < 0.105 && tunnelB > -0.30) ||
                               (std::abs(tunnelB) < 0.095 && branch > -0.22);
    return cavern || windingTunnel;
}

namespace {
BlockId oreForCoordinateSeeded(int x, int y, int z, int salt) {
    const int h = wrand3Seeded(x, y, z, salt);
    const int cellX = x >> 2, cellY = y >> 1, cellZ = z >> 2;
    const int vein = wrand3Seeded(cellX, cellY, cellZ, salt);
    const int shape = (x & 3) + (z & 3) + (y & 1) + vein % 3;
    if (shape % 5 == 0) return BlockId::Stone;
    // Distinct depth bands (world surface is around Y=67).
    if (y >= 25 && y <= 90 && vein < 24) return BlockId::CoalOre;
    if (y >= -18 && y <= 75 && vein >= 24 && vein < 43) return BlockId::IronOre;
    if (y >= -35 && y <= 38 && vein >= 43 && vein < 53) return BlockId::GoldOre;
    if (y >= -58 && y <= -18 && vein >= 53 && vein < 66) return BlockId::RedstoneOre;
    if (y >= -64 && y <= -38 && vein >= 66 && vein < 74) return BlockId::DiamondOre;
    if (y >= -64 && y <= -30 && vein == 74) return BlockId::EmeraldOre;
    // Small coordinate-based fallback veins prevent overly empty bands.
    if (y >= -64 && y <= -42 && h < 3) return BlockId::DiamondOre;
    if (y >= -35 && y <= 10 && h < 4) return BlockId::GoldOre;
    if (y >= -12 && y <= 45 && h < 6) return BlockId::IronOre;
    if (y >= 15 && h < 8) return BlockId::CoalOre;
    return BlockId::Stone;
}
BlockId blockTypeForSeeded(Biome biome, Dimension dim, int x, int y, int z, int surfaceHeight, int salt) {
    if (y < -64 || y > 315) return BlockId::Air;
    if (y == -64) return BlockId::Bedrock;
    if (y >= -63 && y <= -60) { const int bh = std::abs(wrand3Seeded(x, y, z, salt)); if (bh % (y + 66) == 0) return BlockId::Bedrock; }
    if (dim == Dimension::Hell) {
        const int h = wrand3Seeded(x, y, z, salt);
        if (y == 1) return BlockId::Magma;
        if (y == surfaceHeight) {
            if (h < 18) return BlockId::SoulSand;
            if (h < 26) return BlockId::Magma;
            return BlockId::Netherrack;
        }
        if (h < 6) return BlockId::QuartzOre;
        if (h < 11) return BlockId::Glowstone;
        return BlockId::Netherrack;
    }
    if (dim == Dimension::Endgame) {
        if (y == surfaceHeight - 1 && std::abs((x + z) % 7) == 0) return BlockId::Obsidian;
        return BlockId::EndStone;
    }
    switch (biome) {
        case Biome::Desert:
            if (y == surfaceHeight || y == surfaceHeight - 1) return BlockId::Sand;
            if (y == surfaceHeight - 2) return BlockId::Sandstone;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Highlands:
            if (y == surfaceHeight) return y >= 7 ? BlockId::Snow : BlockId::Stone;
            if (y == surfaceHeight - 1 && y >= 7) return BlockId::SnowGrass;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Ocean:
        case Biome::Beach:
            if (y == surfaceHeight) return BlockId::Sand;
            if (y >= surfaceHeight - 1) return BlockId::Sandstone;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Swamp:
            if (y == surfaceHeight) return BlockId::Grass;
            if (y >= surfaceHeight - 2) return BlockId::Clay;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Taiga:
            if (y == surfaceHeight) return BlockId::SnowGrass;
            if (y == surfaceHeight - 1) return BlockId::Dirt;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Jungle:
        case Biome::Plains:
        case Biome::Forest:
            if (y == surfaceHeight) return BlockId::Grass;
            if (y >= surfaceHeight - 2) return BlockId::Dirt;
            return oreForCoordinateSeeded(x, y, z, salt);
        case Biome::Hell:
        case Biome::Endgame:
            return BlockId::Stone;
    }
    return BlockId::Stone;
}
}  // namespace

BlockId oreForCoordinate(int x, int y, int z) { return oreForCoordinateSeeded(x, y, z, 0); }
BlockId blockTypeFor(Biome biome, Dimension dim, int x, int y, int z, int surfaceHeight) {
    return blockTypeForSeeded(biome, dim, x, y, z, surfaceHeight, 0);
}

BlockId terrainBlockAt(int x, int y, int z, Dimension dim) {
    return terrainBlockAt(x, y, z, dim, 0, 0, 0);
}
BlockId terrainBlockAt(int x, int y, int z, Dimension dim, int offX, int offZ, int oreSalt) {
    if (y < -64 || y > 315) return BlockId::Air;
    const int bedrockHash = std::abs(wrapMul(x + offX, 73856093) ^ wrapMul(y, 19349663) ^ wrapMul(z + offZ, 83492791));
    if (y == -64 || (y >= -63 && y <= -60 && bedrockHash % (y + 66) == 0)) return BlockId::Bedrock;
    const Biome biome = biomeAt(x, z, dim);
    const int h = terrainHeight(x + offX, z + offZ, biome);
    if (y > h) {
        // Ocean water column (same rule as chunk generation).
        if (dim == Dimension::Overworld && biome == Biome::Ocean && h <= 2) {
            const int oceanHash = std::abs(wrapMul(x + offX, 73856093) ^ wrapMul(z + offZ, 19349663));
            const int waterDepth = 4 + oceanHash % 3;
            if (y >= h + 1 && y <= h + waterDepth) return BlockId::Water;
        }
        return BlockId::Air;
    }
    if (isCavePocket(x + offX, y, z + offZ, h)) return BlockId::Air;
    return blockTypeForSeeded(biome, dim, x + offX, y, z + offZ, h, oreSalt);
}

size_t ChunkMesh::faceCount() const {
    size_t n = 0;
    for (const auto& g : groups) n += g.indices.size() / 6;
    return n;
}

// ---------------------------------------------------------------------------
// Engine world storage.
// ---------------------------------------------------------------------------
void Engine::setSeed(uint64_t seed) {
    seed_ = seed;  // 0 = legacy unseeded terrain (offsets/salt all zero)
    if (seed == 0) { seedOffX_ = 0; seedOffZ_ = 0; seedSalt_ = 0; return; }
    Rng rng(seed_ ^ 0xA0761D6478BD642Full);
    seedOffX_ = static_cast<int>(rng.next() % 200001u) - 100000;
    seedOffZ_ = static_cast<int>(rng.next() % 200001u) - 100000;
    seedSalt_ = static_cast<int>(rng.next() % 100000u) + 1;
}

void Engine::reset(Dimension dim) { reset(dim, 0); }

void Engine::reset(Dimension dim, uint64_t seed) {
    dimension_ = dim;
    setSeed(seed);
    // Each dimension gets its own field offset from the same slot seed, so
    // Overworld/Hell/End of one world differ from each other but a given
    // world's seed always regenerates identically.
    const int dimSalt = dim == Dimension::Hell ? 7919 : (dim == Dimension::Endgame ? 104729 : 0);
    if (dimSalt != 0 && seed_ != 0) {
        Rng rng(seed_ ^ (0x9E3779B97F4A7C15ull + static_cast<uint64_t>(dimSalt)));
        seedOffX_ += static_cast<int>(rng.next() % 200001u) - 100000;
        seedOffZ_ += static_cast<int>(rng.next() % 200001u) - 100000;
        seedSalt_ += static_cast<int>(rng.next() % 100000u);
    }
    blocks_.clear();
    modified_.clear();
    fallingActive_.clear();
    waterActive_.clear();
    pressurePlates_.clear();
    crops_.clear();
    cropGrowthCycle_ = 0;
    pendingSpawns_.clear();
    pendingChestLoot_.clear();
}

BlockId Engine::storedBlockAt(int x, int y, int z) const {
    const auto it = blocks_.find(Coord{x, y, z});
    return it == blocks_.end() ? BlockId::Air : it->second;
}
BlockId Engine::blockAt(int x, int y, int z) const {
    const Coord c{x, y, z};
    const auto it = blocks_.find(c);
    if (it != blocks_.end()) return it->second;
    if (modified_.find(c) != modified_.end()) return BlockId::Air;
    // Ungenerated area: deterministic terrain only (structures appear once
    // their owning chunk has been generated and applied).
    return terrainBlockAt(x, y, z, dimension_, seedOffX_, seedOffZ_, seedSalt_);
}
bool Engine::isPlayerModified(int x, int y, int z) const {
    return modified_.find(Coord{x, y, z}) != modified_.end();
}

void Engine::noteBlockForSimulation(Coord c, BlockId id) {
    if (obeysGravity(id)) fallingActive_.insert(c);
    else fallingActive_.erase(c);
    if (id == BlockId::Water) waterActive_.insert(c);
    else waterActive_.erase(c);
    if (id == BlockId::PressurePlate) pressurePlates_.insert(c);
    else pressurePlates_.erase(c);
    if (id == BlockId::Crop && crops_.find(c) == crops_.end()) crops_[c] = 0;
    if (id != BlockId::Crop) crops_.erase(c);
}

void Engine::setBlock(int x, int y, int z, BlockId id, bool playerModified) {
    const Coord c{x, y, z};
    if (id == BlockId::Air) blocks_.erase(c);
    else blocks_[c] = id;
    if (playerModified) modified_.insert(c);
    noteBlockForSimulation(c, id);
    // Neighbours may become active (block below removed, etc.).
    const Coord nb[6] = {{x+1,y,z},{x-1,y,z},{x,y+1,z},{x,y-1,z},{x,y,z+1},{x,y,z-1}};
    for (const Coord& n : nb) {
        const BlockId nid = storedBlockAt(n.x, n.y, n.z);
        if (nid != BlockId::Air) noteBlockForSimulation(n, nid);
    }
}

void Engine::rebuildSimulationHintsFrom(const std::vector<Edit>& edits) {
    for (const Edit& e : edits) noteBlockForSimulation(Coord{e.x, e.y, e.z}, e.id);
}

void Engine::applyEdits(const std::vector<Edit>& edits, bool playerModified) {
    for (const Edit& e : edits) {
        if (!playerModified && isPlayerModified(e.x, e.y, e.z)) continue;
        setBlock(e.x, e.y, e.z, e.id, playerModified);
    }
}

void Engine::seedSavedEdits(const std::vector<Edit>& edits) {
    // Saved blocks are player-modified deltas on top of generated terrain.
    modified_.clear();
    applyEdits(edits, true);
}

std::vector<Edit> Engine::modifiedEdits() const {
    std::vector<Edit> out;
    out.reserve(modified_.size());
    for (const Coord& c : modified_) {
        const BlockId id = storedBlockAt(c.x, c.y, c.z);
        if (id != BlockId::Air) out.push_back(Edit{c.x, c.y, c.z, id});
    }
    return out;
}

int Engine::highestSolidY(int x, int z) const {
    for (int y = 315; y >= -64; --y) {
        const BlockId b = blockAt(x, y, z);
        if (b != BlockId::Air && !isPassable(b)) return y;
    }
    return 1;
}

Coord Engine::safeSpawnCoord(int targetX, int targetY, int targetZ, bool hasCustom) const {
    auto isClearHeadroom = [&](int x, int floorY, int z) {
        const BlockId floorB = blockAt(x, floorY, z);
        if (floorB == BlockId::Air || isPassable(floorB) || floorB == BlockId::Magma) return false;
        const BlockId feetB = blockAt(x, floorY + 1, z);
        const BlockId headB = blockAt(x, floorY + 2, z);
        const bool feetOk = feetB == BlockId::Air || (isPassable(feetB) && feetB != BlockId::Water && feetB != BlockId::Portal);
        const bool headOk = headB == BlockId::Air || (isPassable(headB) && headB != BlockId::Water && headB != BlockId::Portal);
        return feetOk && headOk;
    };

    if (hasCustom) {
        // Bed spawn: prefer standing on/next to the bed with 2 blocks of headroom (never on the roof).
        if (isClearHeadroom(targetX, targetY, targetZ)) {
            return Coord{targetX, targetY, targetZ};
        }
        const int dx[5] = {0, 1, -1, 0, 0};
        const int dz[5] = {0, 0, 0, 1, -1};
        for (int i = 0; i < 5; ++i) {
            for (int dy = -1; dy <= 1; ++dy) {
                const int cx = targetX + dx[i], cy = targetY + dy, cz = targetZ + dz[i];
                if (cy >= -64 && cy <= 315 && isClearHeadroom(cx, cy, cz)) return Coord{cx, cy, cz};
            }
        }
        for (int y = 315; y >= -64; --y) {
            if (isClearHeadroom(targetX, y, targetZ)) return Coord{targetX, y, targetZ};
        }
        return Coord{targetX, highestSolidY(targetX, targetZ), targetZ};
    }

    // Default spawn: find nearest dry non-leaf surface column with 2-block headroom.
    std::vector<std::pair<int, int>> offsets;
    offsets.reserve(33 * 33);
    for (int dx = -16; dx <= 16; ++dx)
        for (int dz = -16; dz <= 16; ++dz)
            if (dx * dx + dz * dz <= 16 * 16) offsets.push_back({dx, dz});
    std::sort(offsets.begin(), offsets.end(), [](const auto& a, const auto& b) {
        const int da = a.first * a.first + a.second * a.second;
        const int db = b.first * b.first + b.second * b.second;
        return da != db ? da < db : (a.first != b.first ? a.first < b.first : a.second < b.second);
    });

    for (const auto& off : offsets) {
        const int cx = targetX + off.first, cz = targetZ + off.second;
        const int topY = highestSolidY(cx, cz);
        const BlockId topB = blockAt(cx, topY, cz);
        if (topB != BlockId::Leaves && isClearHeadroom(cx, topY, cz)) {
            return Coord{cx, topY, cz};
        }
    }
    for (const auto& off : offsets) {
        const int cx = targetX + off.first, cz = targetZ + off.second;
        for (int y = 315; y >= -64; --y) {
            if (isClearHeadroom(cx, y, cz)) return Coord{cx, y, cz};
        }
    }
    // Pure ocean fallback: spawn at water surface instead of the ocean floor.
    int surfaceY = highestSolidY(targetX, targetZ);
    for (int y = 315; y >= -64; --y) {
        if (blockAt(targetX, y, targetZ) != BlockId::Air) { surfaceY = y; break; }
    }
    return Coord{targetX, surfaceY, targetZ};
}

// ---------------------------------------------------------------------------
// Chunk generation. Builds into a local map, then emits edits. Runs on a
// worker thread: it only reads blocks_/modified_ (bridge holds the mutex
// for the snapshot decision, generation itself is pure + local).
// ---------------------------------------------------------------------------
void oceanLoot(Engine const* eng, int x, int y, int z, int seed, bool rich);

namespace {

struct GenBuilder {
    Engine const* eng;
    Dimension dim;
    std::unordered_map<Coord, BlockId, CoordHash> local;
    std::unordered_map<Coord, int, CoordHash>* cropStagesOut = nullptr;

    BlockId at(int x, int y, int z) const {
        const auto it = local.find(Coord{x, y, z});
        if (it != local.end()) return it->second;
        return eng->storedBlockAt(x, y, z);
    }
    bool modified(int x, int y, int z) const { return eng->isPlayerModified(x, y, z); }
    // Terrain/forced placement (Swift setGeneratedBlock: y>0, not modified).
    void put(int x, int y, int z, BlockId id) {
        if (y < -64 || y > 315 || modified(x, y, z)) return;
        local[Coord{x, y, z}] = id;
    }
    // Structure placement used by the Swift place* helpers (markModified:false):
    // overwrites generated cells, never player-modified cells.
    void place(int x, int y, int z, BlockId id) {
        if (y < -64 || y > 315 || modified(x, y, z)) return;
        local[Coord{x, y, z}] = id;
    }
    void placeIfFreeOrWater(int x, int y, int z, BlockId id) {
        if (y < -64 || y > 315 || modified(x, y, z)) return;
        const BlockId cur = at(x, y, z);
        if (cur == BlockId::Air || cur == BlockId::Water) local[Coord{x, y, z}] = id;
    }
    void clear(int x, int y, int z) {
        if (modified(x, y, z)) return;
        local[Coord{x, y, z}] = BlockId::Air;
    }
    void clearVolume(int x0, int x1, int y0, int y1, int z0, int z1) {
        for (int x = x0; x <= x1; ++x)
            for (int y = y0; y <= y1; ++y)
                for (int z = z0; z <= z1; ++z) {
                    if (y < -64 || y > 315 || modified(x, y, z)) continue;
                    local[Coord{x, y, z}] = BlockId::Air;
                }
    }
};

void placeTree(GenBuilder& g, int bx, int by, int bz, BlockId logType) {
    for (int dy = 0; dy < 4; ++dy) g.place(bx, by + dy, bz, logType);
    const int cy = by + 4;
    for (int dx = -2; dx <= 2; ++dx)
        for (int dy = -1; dy <= 2; ++dy)
            for (int dz = -2; dz <= 2; ++dz) {
                if (dx*dx + dy*dy + dz*dz > 6) continue;
                if (g.at(bx+dx, cy+dy, bz+dz) == BlockId::Air)
                    g.place(bx+dx, cy+dy, bz+dz, BlockId::Leaves);
            }
}

void placeVillageHut(GenBuilder& g, int bx, int by, int bz) {
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            g.place(bx+dx, by, bz+dz, BlockId::Cobblestone);
            g.place(bx+dx, by+3, bz+dz, BlockId::Planks);
            const bool edge = dx == 0 || dx == 4 || dz == 0 || dz == 4;
            if (edge && !(dx == 2 && dz == 0)) {
                g.place(bx+dx, by+1, bz+dz, BlockId::Wood);
                g.place(bx+dx, by+2, bz+dz, BlockId::Planks);
            }
        }
    g.place(bx+2, by+1, bz, BlockId::Door);
    g.place(bx+1, by+1, bz+2, BlockId::Bed);
    g.place(bx+3, by+1, bz+2, BlockId::CraftingTable);
    g.place(bx+3, by+1, bz+3, BlockId::Furnace);
    for (int dx = 1; dx <= 3; ++dx) {
        const int x = bx+dx, y = by+1, z = bz+5;
        g.place(x, y, z, BlockId::Crop);
        if (g.cropStagesOut) (*g.cropStagesOut)[Coord{x, y, z}] = 2;
    }
    for (int step = 1; step <= 3; ++step) {
        const int x = bx+2, y = by-1, z = bz-step;
        if (g.at(x, y, z) == BlockId::Air) g.place(x, y, z, BlockId::Cobblestone);
    }
}

void placeTaigaCabin(GenBuilder& g, int bx, int by, int bz) {
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            g.place(bx+dx, by, bz+dz, BlockId::SprucePlanks);
            if (dx == 0 || dx == 4 || dz == 0 || dz == 4) {
                g.place(bx+dx, by+1, bz+dz, BlockId::SpruceLog);
                g.place(bx+dx, by+2, bz+dz, BlockId::SprucePlanks);
            }
        }
    g.place(bx+2, by+1, bz+2, BlockId::Furnace);
    g.place(bx+1, by+1, bz+2, BlockId::Chest);
}

void placeJungleTemple(GenBuilder& g, int bx, int by, int bz) {
    for (int dx = 0; dx <= 5; ++dx)
        for (int dz = 0; dz <= 5; ++dz) {
            const bool edge = dx == 0 || dx == 5 || dz == 0 || dz == 5;
            if (edge || (dx == 2 && dz == 2) || (dx == 3 && dz == 3))
                g.place(bx+dx, by, bz+dz, BlockId::MossyCobble);
            if (edge && (dx + dz) % 3 != 0)
                g.place(bx+dx, by+1, bz+dz, BlockId::StoneBricks);
        }
    g.place(bx+2, by+1, bz+2, BlockId::Chest);
    g.place(bx+3, by+1, bz+3, BlockId::Chest);
}

void placeSwampHut(GenBuilder& g, int bx, int by, int bz) {
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            const bool edge = dx == 0 || dx == 4 || dz == 0 || dz == 4;
            if (edge || (dx == 2 && dz == 2)) g.place(bx+dx, by, bz+dz, BlockId::Wood);
            if (edge) g.place(bx+dx, by+1, bz+dz, BlockId::Planks);
        }
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            if (dx == 0 || dx == 4 || dz == 0 || dz == 4)
                g.place(bx+dx, by+2, bz+dz, BlockId::SprucePlanks);
        }
    g.place(bx+2, by+1, bz+2, BlockId::Chest);
}

void placeBeachCamp(GenBuilder& g, int bx, int by, int bz) {
    g.place(bx, by, bz, BlockId::Planks);
    g.place(bx+1, by, bz, BlockId::Planks);
    g.place(bx, by+1, bz, BlockId::Torch);
    g.place(bx+2, by, bz+1, BlockId::Chest);
    g.place(bx-1, by, bz+1, BlockId::Wood);
}

void placeEndPillar(GenBuilder& g, int bx, int by, int bz) {
    for (int dy = 0; dy < 3; ++dy) g.place(bx, by+dy, bz, BlockId::Obsidian);
    g.place(bx, by+3, bz, BlockId::EndCrystal);
}

void placeAbandonedMineshaft(GenBuilder& g, int cx, int cz, int seed) {
    (void)seed;
    const int x0 = cx - 3, z0 = cz - 3;
    const int baseY = -18 - (std::abs(seed) % 12);
    g.clearVolume(x0, x0+6, baseY, baseY+4, z0, z0+6);
    for (int dx = 0; dx <= 6; ++dx)
        for (int dz = 0; dz <= 6; ++dz) {
            g.put(x0+dx, baseY-1, z0+dz, BlockId::Cobblestone);
            if (dx == 0 || dx == 6 || dz == 0 || dz == 6)
                for (int dy = 0; dy <= 2; ++dy) {
                    if (dy == 0 || dy == 2 || dx == 0 || dx == 6)
                        g.put(x0+dx, baseY+dy, z0+dz, BlockId::Planks);
                }
        }
    for (int dx : {0, 6})
        for (int dz : {0, 6})
            for (int dy = 0; dy <= 3; ++dy) g.put(x0+dx, baseY+dy, z0+dz, BlockId::Wood);
    g.put(cx, baseY, cz, BlockId::Chest);
    g.put(cx-2, baseY, cz, BlockId::Torch);
    g.put(cx+2, baseY, cz, BlockId::Torch);
    if (seed % 2 == 0) g.put(cx, baseY, cz+2, BlockId::Furnace);
}

void placeAmethystGeode(GenBuilder& g, int cx, int cz, int seed, int surfaceY) {
    // Geodes must be underground, with a substantial roof of terrain above them.
    if (surfaceY < 12) return;
    const int centerY = -10 - (std::abs(seed) % 18);
    for (int dx = -3; dx <= 3; ++dx)
        for (int dy = -3; dy <= 3; ++dy)
            for (int dz = -3; dz <= 3; ++dz) {
                const int dist = dx*dx + dy*dy + dz*dz;
                if (dist > 9) continue;
                const int x = cx+dx, y = centerY+dy, z = cz+dz;
                if (y < -64 || y > 315 || g.modified(x, y, z)) continue;
                if (dist >= 5) g.put(x, y, z, BlockId::Amethyst);
                else g.clear(x, y, z);
            }
    const int offs[4][3] = {{0,0,0},{1,0,0},{-1,0,0},{0,1,0}};
    for (auto& o : offs) g.put(cx+o[0], centerY+o[1], cz+o[2], BlockId::SeaLantern);
}

void placeDungeon(GenBuilder& g, int cx, int cz, int seed) {
    const int x0 = cx - 2, z0 = cz - 2;
    const int baseY = -12 - (std::abs(seed) % 17);
    g.clearVolume(x0, x0+4, baseY, baseY+3, z0, z0+4);
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            g.put(x0+dx, baseY-1, z0+dz, BlockId::StoneBricks);
            if (dx == 0 || dx == 4 || dz == 0 || dz == 4)
                for (int y = baseY; y <= baseY+2; ++y) {
                    const BlockId wall =
                        (seed + dx*7 + dz*11 + y) % 4 == 0 ? BlockId::MossyCobble : BlockId::Cobblestone;
                    g.put(x0+dx, y, z0+dz, wall);
                }
        }
    g.put(cx, baseY, cz, BlockId::RedstoneLamp);
    g.put(cx-1, baseY, cz+1, BlockId::Chest);
    if (seed % 2 == 0) g.put(cx+1, baseY, cz-1, BlockId::Chest);
    g.put(cx, baseY+1, z0, BlockId::Torch);
}

void placeRuinedPortal(GenBuilder& g, int cx, int baseY, int cz, int seed) {
    const int frame[10][2] = {{-2,0},{-2,1},{-2,2},{-1,3},{0,3},{1,3},{2,2},{2,1},{2,0},{1,0}};
    for (auto& f : frame) {
        const int dx = f[0], dy = f[1];
        g.put(cx+dx, baseY+dy, cz, (seed + dx + dy) % 4 == 0 ? BlockId::Netherrack : BlockId::Obsidian);
    }
    for (int dx = -2; dx <= 2; ++dx)
        if ((seed + dx) % 2 == 0) g.put(cx+dx, baseY-1, cz, BlockId::Magma);
    g.put(cx, baseY, cz+1, BlockId::Chest);
    g.put(cx-1, baseY, cz-1, BlockId::Netherrack);
}

void placeDesertWell(GenBuilder& g, int cx, int baseY, int cz) {
    for (int dx = -2; dx <= 2; ++dx)
        for (int dz = -2; dz <= 2; ++dz)
            if (std::abs(dx) == 2 || std::abs(dz) == 2)
                g.put(cx+dx, baseY, cz+dz, BlockId::Sandstone);
    g.put(cx, baseY, cz, BlockId::Water);
    const int c[4][2] = {{-1,-1},{-1,1},{1,-1},{1,1}};
    for (auto& p : c) g.put(cx+p[0], baseY+1, cz+p[1], BlockId::Sandstone);
    g.put(cx, baseY+2, cz, BlockId::Sandstone);
}

void placeJungleShrine(GenBuilder& g, int cx, int baseY, int cz, int seed) {
    for (int dx = -2; dx <= 2; ++dx)
        for (int dz = -2; dz <= 2; ++dz) {
            const bool edge = std::abs(dx) == 2 || std::abs(dz) == 2;
            g.put(cx+dx, baseY, cz+dz, edge ? BlockId::MossyCobble : BlockId::StoneBricks);
            if (edge && (dx + dz + seed) % 3 != 0) g.put(cx+dx, baseY+1, cz+dz, BlockId::StoneBricks);
        }
    g.put(cx, baseY+1, cz, BlockId::Chest);
    g.put(cx, baseY+2, cz, BlockId::Glowstone);
    g.put(cx-1, baseY+1, cz, BlockId::Torch);
}

void placeUndergroundFossil(GenBuilder& g, int cx, int cz, int seed) {
    const int y = -20 - (std::abs(seed) % 10);
    for (int segment = 0; segment <= 5; ++segment) {
        const int offset = segment - 2;
        const int x = cx + offset, yy = y + (segment % 2), zz = cz + ((segment % 3) - 1);
        if (g.modified(x, yy, zz)) continue;
        g.put(x, yy, zz, BlockId::Sandstone);
        if (segment % 2 == 0) g.put(x, yy+1, zz, BlockId::Sandstone);
    }
    if (seed % 3 == 0) g.put(cx, y, cz+2, BlockId::Chest);
}

void placeShipwreck(GenBuilder& g, Engine* eng, int bx, int by, int bz, int seed) {
    for (int dx = 0; dx <= 6; ++dx)
        for (int dz = 0; dz <= 8; ++dz) {
            const bool edge = dx == 0 || dx == 6 || dz == 0 || dz == 8;
            const bool keel = dx == 3 && dz >= 1 && dz <= 7;
            if (edge || keel)
                g.placeIfFreeOrWater(bx+dx, by, bz+dz,
                                     (seed + dx + dz) % 4 == 0 ? BlockId::SpruceLog : BlockId::SprucePlanks);
            if ((dx == 0 || dx == 6) && dz >= 2 && dz <= 6 && (dz + seed) % 3 != 0)
                g.place(bx+dx, by+1, bz+dz, BlockId::Wood);
        }
    for (int dx = 1; dx <= 5; ++dx)
        for (int dz = 1; dz <= 7; ++dz) {
            if ((dx + dz + seed) % 5 == 0) continue;
            g.placeIfFreeOrWater(bx+dx, by+1, bz+dz, BlockId::SprucePlanks);
        }
    for (int dy = 1; dy <= 4; ++dy) g.place(bx+3, by+1+dy, bz+4, BlockId::SpruceLog);
    g.place(bx+2, by+2, bz+3, BlockId::Chest);
    g.place(bx+4, by+2, bz+5, BlockId::Chest);
    oceanLoot(eng, bx+2, by+2, bz+3, seed, false);
    oceanLoot(eng, bx+4, by+2, bz+5, seed + 1, false);
    const int holes[3][2] = {{0,3},{6,5},{2,8}};
    for (auto& h : holes)
        if ((seed + h[0]*7 + h[1]) % 2 == 0) g.clear(bx+h[0], by, bz+h[1]);
}

void placeCoralGarden(GenBuilder& g, int bx, int by, int bz, int seed) {
    const BlockId colors[4] = {BlockId::Amethyst, BlockId::SeaLantern, BlockId::Glass, BlockId::Glowstone};
    for (int cluster = 0; cluster < 5; ++cluster) {
        const int cx = bx + ((seed >> (cluster + 1)) & 3) + (cluster % 2);
        const int cz = bz + ((seed >> (cluster + 3)) & 3) + (cluster % 3);
        const int stemHeight = 1 + ((seed >> (cluster + 2)) & 1);
        for (int dy = 0; dy <= stemHeight; ++dy)
            g.placeIfFreeOrWater(cx, by+dy, cz, colors[(seed + cluster + dy) % 4]);
        const int nb[4][2] = {{-1,0},{1,0},{0,-1},{0,1}};
        for (auto& o : nb)
            if ((seed + cluster + o[0] - o[1]) % 2 == 0)
                g.placeIfFreeOrWater(cx+o[0], by+stemHeight, cz+o[1], colors[(cluster + 1) % 4]);
    }
    for (int offset = 0; offset < 4; ++offset) {
        const int kx = bx + 1 + offset, kz = bz + 6;
        const int height = 2 + ((seed >> offset) & 1);
        for (int dy = 1; dy <= height; ++dy) g.placeIfFreeOrWater(kx, by+dy, kz, BlockId::Leaves);
    }
}

void placeOceanMonument(GenBuilder& g, Engine* eng, int bx, int by, int bz) {
    for (int dx = 0; dx <= 6; ++dx)
        for (int dz = 0; dz <= 6; ++dz) {
            const bool perimeter = dx == 0 || dx == 6 || dz == 0 || dz == 6;
            g.place(bx+dx, by, bz+dz, BlockId::StoneBricks);
            if (perimeter)
                for (int dy = 1; dy <= 3; ++dy) g.place(bx+dx, by+dy, bz+dz, BlockId::MossyCobble);
        }
    const int corners[4][2] = {{1,1},{1,5},{5,1},{5,5}};
    for (auto& c : corners) g.place(bx+c[0], by+2, bz+c[1], BlockId::SeaLantern);
    g.place(bx+3, by+1, bz+3, BlockId::Chest);
    oceanLoot(eng, bx+3, by+1, bz+3, std::abs(bx * 31 + bz * 17), true);
    if (eng) {
        MobState elder;
        elder.kind = MobKind::Guardian;
        elder.x = bx + 3 + 0.5f; elder.y = by + 2 + 0.35f; elder.z = bz + 3 + 0.5f;
        elder.hp = 80; elder.wanderTimer = 2.0f; elder.attackCooldown = 1.8f;
        elder.isElderGuardian = true;
        eng->notePendingSpawn(elder);
    }
    g.clear(bx+3, by+1, bz);
    g.clear(bx+3, by+2, bz);
}

void placeCrystalCavern(GenBuilder& g, Engine* eng, int bx, int bz, int seed) {
    const int floorY = 0;
    for (int dx = 0; dx <= 4; ++dx)
        for (int dz = 0; dz <= 4; ++dz) {
            g.place(bx+dx, floorY, bz+dz, BlockId::StoneBricks);
            const bool perimeter = dx == 0 || dx == 4 || dz == 0 || dz == 4;
            for (int dy = 1; dy <= 2; ++dy) {
                if (perimeter)
                    g.place(bx+dx, floorY+dy, bz+dz,
                            (seed + dx + dz + dy) % 3 == 0 ? BlockId::Prismarine : BlockId::MossyCobble);
                else
                    g.clear(bx+dx, floorY+dy, bz+dz);
            }
        }
    for (int dz = -2; dz <= 0; ++dz)
        for (int dy = 1; dy <= 2; ++dy) g.clear(bx+2, floorY+dy, bz+dz);
    g.clear(bx+2, 3, bz+2);
    const int crystals[5][3] = {{1,1,1},{3,1,1},{1,1,3},{3,1,3},{2,2,2}};
    for (auto& c : crystals)
        g.place(bx+c[0], floorY+c[1], bz+c[2],
                (seed + c[0] + c[2]) % 3 == 0 ? BlockId::SeaLantern : BlockId::Amethyst);
    g.place(bx+2, floorY+1, bz+2, BlockId::Chest);
    oceanLoot(eng, bx+2, floorY+1, bz+2, seed, false);
}

void placeOceanRuin(GenBuilder& g, Engine* eng, int bx, int by, int bz) {
    for (int dx = 0; dx <= 3; ++dx)
        for (int dz = 0; dz <= 3; ++dz) {
            if (!(dx == 0 || dx == 3 || dz == 0 || dz == 3)) continue;
            g.placeIfFreeOrWater(bx+dx, by, bz+dz,
                                 (dx + dz) % 2 == 0 ? BlockId::MossyCobble : BlockId::StoneBricks);
        }
    const int seed = std::abs(bx * 31 + bz * 17);
    if (g.at(bx+1, by, bz+1) == BlockId::Air || g.at(bx+1, by, bz+1) == BlockId::Water) {
        g.place(bx+1, by, bz+1, BlockId::Chest);
        oceanLoot(eng, bx+1, by, bz+1, seed, false);
    }
    const int broken[3][2] = {{1,3},{2,0},{3,2}};
    for (auto& b : broken)
        if (std::abs((seed + b[0] * 7 + b[1]) % 3) == 0) g.clear(bx+b[0], by, bz+b[1]);
}

}  // namespace

void oceanLoot(Engine const* eng, int x, int y, int z, int seed, bool rich) {
    if (!eng) return;
    std::vector<std::pair<BlockId, int>> loot;
    loot.push_back({BlockId::Prismarine, rich ? 5 + seed % 5 : 1 + seed % 3});
    loot.push_back({BlockId::IronOre, rich ? 3 + (seed >> 2) % 4 : 1 + (seed >> 2) % 3});
    loot.push_back({BlockId::CoalOre, 2 + (seed >> 4) % 4});
    if (rich) {
        loot.push_back({BlockId::SeaLantern, 2 + (seed >> 5) % 3});
        loot.push_back({BlockId::GoldOre, 1 + (seed >> 6) % 3});
    } else if (seed % 4 == 0) {
        loot.push_back({BlockId::Amethyst, 1 + (seed >> 3) % 2});
    }
    if (seed % 11 == 0) loot.push_back({BlockId::EmeraldOre, 1});
    const_cast<Engine*>(eng)->notePendingChestLoot(Coord{x, y, z}, loot);
}

std::vector<Edit> Engine::generateChunkEdits(int cx, int cz, Dimension dim) const {
    const int minX = cx * kChunkSize, minZ = cz * kChunkSize;
    GenBuilder g;
    g.eng = this;
    g.dim = dim;
    // Crop stages discovered during generation (village farm plots) are
    // recorded into a pending map drained by the bridge.
    std::unordered_map<Coord, int, CoordHash> foundCrops;
    g.cropStagesOut = &foundCrops;

    for (int x = minX; x < minX + kChunkSize; ++x) {
        for (int z = minZ; z < minZ + kChunkSize; ++z) {
            const Biome biome = biomeAt(x, z, dim);
            const int height = terrainHeight(x + seedOffX_, z + seedOffZ_, biome);
            for (int y = -64; y <= height; ++y) {
                if (isPlayerModified(x, y, z)) continue;
                if (isCavePocket(x + seedOffX_, y, z + seedOffZ_, height)) continue;
                const BlockId b = blockTypeForSeeded(biome, dim, x + seedOffX_, y, z + seedOffZ_, height, seedSalt_);
                if (!isPlayerModified(x, y, z)) g.local[Coord{x, y, z}] = b;
            }
            if (dim == Dimension::Overworld && biome == Biome::Ocean && height <= 65) {
                const int oceanHash = std::abs(wrapMul(x + seedOffX_, 73856093) ^ wrapMul(z + seedOffZ_, 19349663));
                const int waterDepth = 4 + oceanHash % 3;
                for (int wy = height + 1; wy <= height + waterDepth; ++wy) {
                    const Coord c{x, wy, z};
                    if (blocks_.find(c) == blocks_.end() && !isPlayerModified(x, wy, z))
                        g.local[c] = BlockId::Water;
                }
            }
            const int hash = std::abs(wrapMul(x + seedOffX_, 374761393) ^ wrapMul(z + seedOffZ_, 668265263) ^ wrapMul(seedSalt_, -2048144777));
            const bool nearOrigin = (std::abs(x) <= 2 && std::abs(z) <= 4) || (std::abs(x) <= 2 && z >= 4 && z <= 8);
            if (!nearOrigin) {
                switch (biome) {
                    case Biome::Forest:
                        if (height >= 3 && hash % 14 == 0) placeTree(g, x, height + 1, z, hash % 3 == 0 ? BlockId::BirchLog : BlockId::Wood);
                        break;
                    case Biome::Plains:
                        if (height >= 3 && hash % 48 == 0) placeTree(g, x, height + 1, z, BlockId::Wood);
                        break;
                    case Biome::Highlands:
                        if (height >= 5 && hash % 24 == 0) placeTree(g, x, height + 1, z, BlockId::SpruceLog);
                        break;
                    case Biome::Taiga:
                        if (height >= 3 && hash % 13 == 0) placeTree(g, x, height + 1, z, BlockId::SpruceLog);
                        if (hash % 37 == 0 && height >= 3) g.place(x, height + 1, z, BlockId::Snow);
                        break;
                    case Biome::Jungle:
                        if (height >= 3 && hash % 9 == 0) placeTree(g, x, height + 1, z, BlockId::Wood);
                        if (hash % 23 == 0 && height >= 3) g.place(x, height + 1, z, BlockId::Leaves);
                        break;
                    case Biome::Swamp:
                        if (height >= 2 && hash % 21 == 0) placeTree(g, x, height + 1, z, BlockId::Wood);
                        break;
                    case Biome::Beach:
                        break;
                    case Biome::Hell:
                        if (height >= 4 && hash % 29 == 0) g.place(x, height + 1, z, BlockId::Glowstone);
                        break;
                    case Biome::Endgame:
                        if (height >= 3 && hash % 31 == 0) placeEndPillar(g, x, height + 1, z);
                        break;
                    case Biome::Desert:
                    case Biome::Ocean:
                        break;
                }
                if (biome == Biome::Ocean && height <= 65) {
                    const int localX = ((x % kChunkSize) + kChunkSize) % kChunkSize;
                    const int localZ = ((z % kChunkSize) + kChunkSize) % kChunkSize;
                    if (localX >= 2 && localX <= 4 && localZ >= 2 && localZ <= 4) {
                        if (hash % 173 == 0) placeOceanRuin(g, const_cast<Engine*>(this), x, height + 1, z);
                        else if (hash % 251 == 0) placeShipwreck(g, const_cast<Engine*>(this), x, height + 1, z, hash);
                        else if (hash % 137 == 0) placeCoralGarden(g, x, height + 1, z, hash);
                        else if (hash % 401 == 0) placeOceanMonument(g, const_cast<Engine*>(this), x, height + 1, z);
                        else if (hash % 307 == 0) placeCrystalCavern(g, const_cast<Engine*>(this), x, z, hash);
                    }
                }
            }
        }
    }

    if (dim == Dimension::Overworld) {
        const int structureSeed =
            std::abs(wrapMul(cx + seedOffX_, 92837111) ^ wrapMul(cz + seedOffZ_, 689287499) ^ 0x45D9F3B ^ wrapMul(seedSalt_, -1028477379));
        const int centerX = minX + 8;
        const int centerZ = minZ + 8;
        const Biome structureBiome = biomeAt(centerX, centerZ, Dimension::Overworld);
        auto groundAt = [&](int gx, int gz) {
            for (int y = 315; y >= -64; --y) {
                const BlockId b = g.at(gx, y, gz);
                if (b != BlockId::Air && !isPassable(b)) return y;
            }
            return terrainHeight(gx + seedOffX_, gz + seedOffZ_, biomeAt(gx, gz, dim));
        };
        if (structureSeed % 23 == 0) placeAmethystGeode(g, centerX, centerZ, structureSeed, groundAt(centerX, centerZ));
        else if (structureSeed % 37 == 0) placeRuinedPortal(g, centerX, groundAt(centerX, centerZ) + 1, centerZ, structureSeed);
        // Villages are intentionally rare and are the only source of surface
        // houses/chests. A village uses the local biome's building palette.
        else if (structureBiome != Biome::Ocean && structureSeed % 97 == 0) {
            const int y = groundAt(centerX, centerZ) + 1;
            auto house = [&](int ox, int oz, BlockId wall, BlockId roof) {
                const int bx = centerX + ox, bz = centerZ + oz;
                for (int dx = 0; dx <= 4; ++dx) for (int dz = 0; dz <= 4; ++dz) {
                    g.place(bx + dx, y, bz + dz, wall);
                    g.place(bx + dx, y + 3, bz + dz, roof);
                    const bool edge = dx == 0 || dx == 4 || dz == 0 || dz == 4;
                    if (edge && !(dx == 2 && dz == 0)) {
                        g.place(bx + dx, y + 1, bz + dz, wall);
                        g.place(bx + dx, y + 2, bz + dz, roof);
                    }
                }
                g.place(bx + 2, y + 1, bz, BlockId::Door);
                g.place(bx + 1, y + 1, bz + 2, BlockId::Bed);
                g.place(bx + 3, y + 1, bz + 2, BlockId::CraftingTable);
                g.place(bx + 3, y + 1, bz + 3, BlockId::Furnace);
                // Distinct silhouettes by biome, not just different wall colors.
                if (structureBiome == Biome::Taiga || structureBiome == Biome::Highlands) {
                    for (int dx = 0; dx <= 4; ++dx) {
                        const int ridgeY = y + 3 + std::min(dx, 4 - dx);
                        for (int dz = 0; dz <= 4; ++dz)
                            g.place(bx + dx, ridgeY, bz + dz, BlockId::SprucePlanks);
                    }
                    g.place(bx + 2, y + 5, bz + 2, BlockId::SpruceLog);
                } else if (structureBiome == Biome::Jungle || structureBiome == Biome::Swamp || structureBiome == Biome::Beach) {
                    for (int dx : {0, 4}) for (int dz : {0, 4})
                        for (int support = 1; support <= 2; ++support)
                            g.place(bx + dx, y - support, bz + dz, BlockId::Wood);
                    for (int dx = -1; dx <= 5; ++dx) for (int dz = -1; dz <= 5; ++dz)
                        if (dx == -1 || dx == 5 || dz == -1 || dz == 5 || (dx + dz) % 3 == 0)
                            g.place(bx + dx, y + 4, bz + dz, BlockId::Leaves);
                } else if (structureBiome == Biome::Forest) {
                    for (int dx : {0, 4}) for (int dz : {0, 4})
                        for (int h = 1; h <= 3; ++h) g.place(bx + dx, y + h, bz + dz, BlockId::Wood);
                } else if (structureBiome == Biome::Desert) {
                    for (int dx = -1; dx <= 5; ++dx) for (int dz = -1; dz <= 5; ++dz)
                        if (dx == -1 || dx == 5 || dz == -1 || dz == 5)
                            g.place(bx + dx, y + 4, bz + dz, BlockId::Sandstone);
                }
            };
            BlockId wall = BlockId::Cobblestone, roof = BlockId::Planks;
            if (structureBiome == Biome::Desert) { wall = BlockId::Sandstone; roof = BlockId::Sand; }
            else if (structureBiome == Biome::Taiga || structureBiome == Biome::Highlands) { wall = BlockId::SprucePlanks; roof = BlockId::SpruceLog; }
            else if (structureBiome == Biome::Jungle || structureBiome == Biome::Swamp || structureBiome == Biome::Beach) { wall = BlockId::Wood; roof = BlockId::Leaves; }
            else if (structureBiome == Biome::Forest) { wall = BlockId::Wood; roof = BlockId::Planks; }
            house(-5, -5, wall, roof);
            house(2, -5, wall, roof);
            house(-2, 2, wall, roof);
            for (int dx = 4; dx <= 6; ++dx) for (int dz = 3; dz <= 5; ++dz) {
                const Coord crop{centerX + dx, y + 1, centerZ + dz};
                g.place(crop.x, crop.y, crop.z, BlockId::Crop);
                if (g.cropStagesOut) (*g.cropStagesOut)[crop] = 2;
            }
            g.place(centerX + 5, y + 1, centerZ + 4, BlockId::Water);
            g.place(centerX, y + 1, centerZ + 4, BlockId::Chest);
        }

        // Independent deterministic rolls: underground structures remain present
        // at their requested frequencies. Surface dungeon rooms stay removed.
        const int dungeonRoll = std::abs(wrapMul(structureSeed, 31) ^ 0x13579B);
        const int mineshaftRoll = std::abs(wrapMul(structureSeed, 47) ^ 0x2468AD);
        const int fossilRoll = std::abs(wrapMul(structureSeed, 59) ^ 0x5A17C3);
        const int templeRoll = std::abs(wrapMul(structureSeed, 71) ^ 0x71C9E5);
        if (dungeonRoll % 14 == 0) placeDungeon(g, centerX, centerZ, structureSeed);
        if (mineshaftRoll % 20 == 0) placeAbandonedMineshaft(g, centerX, centerZ, structureSeed);
        if (fossilRoll % 14 == 0) placeUndergroundFossil(g, centerX, centerZ, structureSeed);
        if (structureBiome == Biome::Jungle && templeRoll % 20 == 0)
            placeJungleTemple(g, centerX - 2, groundAt(centerX, centerZ) + 1, centerZ - 2);
    }

    if (cx == 0 && cz == 0) {
        int portalGround = 1;
        for (int y = 315; y >= -64; --y) {
            const BlockId b = g.at(2, y, 4);
            if (b != BlockId::Air && !isPassable(b)) { portalGround = y; break; }
        }
        g.place(2, portalGround + 1, 4, BlockId::Portal);
    }

    for (const auto& kv : foundCrops) { crops_[kv.first] = kv.second; generatedCrops_[kv.first] = kv.second; }

    std::vector<Edit> out;
    out.reserve(g.local.size());
    for (const auto& kv : g.local) {
        if (isPlayerModified(kv.first.x, kv.first.y, kv.first.z)) continue;
        out.push_back(Edit{kv.first.x, kv.first.y, kv.first.z, kv.second});
    }
    return out;
}

std::vector<Edit> Engine::generateTestChunkEdits(int cx, int cz) const {
    // Legacy scaffold: flat 16x16x3 test slab in the old 16-wide addressing,
    // kept only so the original bridge smoke-test call still answers.
    std::vector<Edit> out;
    for (int x = 0; x < 16; ++x)
        for (int z = 0; z < 16; ++z) {
            out.push_back(Edit{cx * 16 + x, 0, cz * 16 + z, BlockId::Stone});
            out.push_back(Edit{cx * 16 + x, 1, cz * 16 + z, BlockId::Dirt});
            out.push_back(Edit{cx * 16 + x, 2, cz * 16 + z, BlockId::Grass});
        }
    return out;
}

// ---------------------------------------------------------------------------
// Meshing: visible faces only, grouped by block id (one SCNGeometry per
// group in Swift — a handful of nodes per chunk instead of one per voxel).
// ---------------------------------------------------------------------------
ChunkMesh Engine::buildChunkMesh(int cx, int cz) const {
    static const int kDirs[6][3] = {{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}};
    // Outward CCW winding with upright UVs (Top-Left, Bottom-Left, Bottom-Right, Top-Right),
    // matching SceneKit's SCNBox texture orientation (v=0 at top of UIImage, v=1 at bottom).
    static const float kCorners[6][4][3] = {
        {{1,1,1},{1,0,1},{1,0,0},{1,1,0}},  // +X
        {{0,1,0},{0,0,0},{0,0,1},{0,1,1}},  // -X
        {{0,1,0},{0,1,1},{1,1,1},{1,1,0}},  // +Y
        {{0,0,1},{0,0,0},{1,0,0},{1,0,1}},  // -Y
        {{0,1,1},{0,0,1},{1,0,1},{1,1,1}},  // +Z
        {{1,1,0},{1,0,0},{0,0,0},{0,1,0}}   // -Z
    };
    static const float kUVs[4][2] = {{0,0},{0,1},{1,1},{1,0}};

    ChunkMesh mesh;
    mesh.cx = cx; mesh.cz = cz;
    // Groups are per (block, face-kind): side / top / bottom get different
    // textures (grass top, dirt bottom, log end grain, ...).
    std::unordered_map<uint32_t, size_t> groupIndex;
    auto groupFor = [&](BlockId id, int faceKind) -> MeshGroup& {
        const uint32_t key = static_cast<uint32_t>(id) * 3u + static_cast<uint32_t>(faceKind);
        const auto it = groupIndex.find(key);
        if (it != groupIndex.end()) return mesh.groups[it->second];
        const size_t idx = mesh.groups.size();
        groupIndex[key] = idx;
        mesh.groups.push_back(MeshGroup{});
        mesh.groups.back().block = id;
        mesh.groups.back().face = faceKind;
        return mesh.groups.back();
    };

    const int minX = cx * kChunkSize, minZ = cz * kChunkSize;
    for (int y = -64; y <= 315; ++y)
        for (int z = minZ; z < minZ + kChunkSize; ++z)
            for (int x = minX; x < minX + kChunkSize; ++x) {
                const BlockId id = blockAt(x, y, z);
                if (!isChunkMeshBlock(id, y)) continue;
                for (int f = 0; f < 6; ++f) {
                    const BlockId nb = blockAt(x + kDirs[f][0], y + kDirs[f][1], z + kDirs[f][2]);
                    if (nb != BlockId::Air && !isTranslucent(nb) && nb != BlockId::Door && nb != BlockId::Bed) continue;
                    const int faceKind = f == 2 ? 1 : (f == 3 ? 2 : 0);  // +Y top, -Y bottom
                    MeshGroup& grp = groupFor(id, faceKind);
                    const uint32_t base = static_cast<uint32_t>(grp.positions.size() / 3);
                    for (int c = 0; c < 4; ++c) {
                        grp.positions.push_back(x + kCorners[f][c][0]);
                        grp.positions.push_back(y + kCorners[f][c][1]);
                        grp.positions.push_back(z + kCorners[f][c][2]);
                        grp.normals.push_back(static_cast<float>(kDirs[f][0]));
                        grp.normals.push_back(static_cast<float>(kDirs[f][1]));
                        grp.normals.push_back(static_cast<float>(kDirs[f][2]));
                        grp.uvs.push_back(kUVs[c][0]);
                        grp.uvs.push_back(kUVs[c][1]);
                    }
                    grp.indices.push_back(base);
                    grp.indices.push_back(base + 1);
                    grp.indices.push_back(base + 2);
                    grp.indices.push_back(base);
                    grp.indices.push_back(base + 2);
                    grp.indices.push_back(base + 3);
                }
            }
    std::sort(mesh.groups.begin(), mesh.groups.end(),
              [](const MeshGroup& a, const MeshGroup& b) {
                  const uint32_t ka = static_cast<uint32_t>(a.block) * 3u + static_cast<uint32_t>(a.face);
                  const uint32_t kb = static_cast<uint32_t>(b.block) * 3u + static_cast<uint32_t>(b.face);
                  return ka < kb;
              });
    return mesh;
}

// ---------------------------------------------------------------------------
// Minecraft-style 16x16x16 section meshing + VisGraph + Frustum + Cave BFS
// ---------------------------------------------------------------------------
size_t ChunkSectionMesh::faceCount() const {
    size_t total = 0;
    for (const auto& g : groups) total += g.indices.size() / 6;
    return total;
}

namespace {
inline bool isVisTransparent(BlockId id) {
    return id == BlockId::Air || isTranslucent(id) || isPassable(id) ||
           id == BlockId::Door || id == BlockId::Bed;
}
inline int oppositeFaceDir(int f) {
    // 0:+X <-> 1:-X, 2:+Y <-> 3:-Y, 4:+Z <-> 5:-Z
    return f ^ 1;
}
inline int sectionFloorDiv16(int v) {
    return v >= 0 ? (v / 16) : ((v - 15) / 16);
}
}  // namespace

uint64_t Engine::computeSectionVisMask(int cx, int sy, int cz) const {
    const int minX = cx * kChunkSize;
    const int minY = sy * kChunkSize;
    const int minZ = cz * kChunkSize;

    // Outside vertical build limits: treat as completely open air.
    if (minY > kMaxY) return kVisAllMask;
    if (minY + kChunkSize - 1 < kMinY) return 0;

    // Pack passability of all 16*16*16 = 4096 voxels in the section.
    uint8_t open[4096];
    int openCount = 0;
    for (int ly = 0; ly < 16; ++ly) {
        const int wy = minY + ly;
        for (int lz = 0; lz < 16; ++lz) {
            const int wz = minZ + lz;
            for (int lx = 0; lx < 16; ++lx) {
                const int idx = (ly << 8) | (lz << 4) | lx;
                if (wy < kMinY) {
                    open[idx] = 0;
                } else if (wy > kMaxY) {
                    open[idx] = 1;
                    ++openCount;
                } else {
                    const bool isOpen = isVisTransparent(blockAt(minX + lx, wy, wz));
                    open[idx] = isOpen ? 1 : 0;
                    openCount += isOpen ? 1 : 0;
                }
            }
        }
    }
    if (openCount == 0) return 0;
    if (openCount == 4096) return kVisAllMask;

    uint8_t visited[4096] = {};
    uint16_t queue[4096];
    uint64_t visMask = 0;

    for (int start = 0; start < 4096; ++start) {
        if (!open[start] || visited[start]) continue;
        // Only start flood-fill from boundary voxels or interior pockets
        const int sLx = start & 15;
        const int sLz = (start >> 4) & 15;
        const int sLy = (start >> 8) & 15;
        if (sLx != 0 && sLx != 15 && sLy != 0 && sLy != 15 && sLz != 0 && sLz != 15) continue;

        uint8_t facesReached = 0;
        int qHead = 0, qTail = 0;
        visited[start] = 1;
        queue[qTail++] = static_cast<uint16_t>(start);

        while (qHead < qTail) {
            const int cur = queue[qHead++];
            const int lx = cur & 15;
            const int lz = (cur >> 4) & 15;
            const int ly = (cur >> 8) & 15;

            if (lx == 15) facesReached |= (1u << 0);  // +X
            if (lx == 0)  facesReached |= (1u << 1);  // -X
            if (ly == 15) facesReached |= (1u << 2);  // +Y
            if (ly == 0)  facesReached |= (1u << 3);  // -Y
            if (lz == 15) facesReached |= (1u << 4);  // +Z
            if (lz == 0)  facesReached |= (1u << 5);  // -Z

            if (lx < 15) { int n = cur + 1;   if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
            if (lx > 0)  { int n = cur - 1;   if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
            if (lz < 15) { int n = cur + 16;  if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
            if (lz > 0)  { int n = cur - 16;  if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
            if (ly < 15) { int n = cur + 256; if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
            if (ly > 0)  { int n = cur - 256; if (open[n] && !visited[n]) { visited[n] = 1; queue[qTail++] = static_cast<uint16_t>(n); } }
        }

        // Connect every pair of faces reached by this connected air component.
        for (int a = 0; a < 6; ++a) {
            if (!(facesReached & (1u << a))) continue;
            for (int b = 0; b < 6; ++b) {
                if (facesReached & (1u << b)) {
                    visMask |= (1ull << (a * 6 + b));
                }
            }
        }
        if (visMask == kVisAllMask) return kVisAllMask;
    }
    return visMask;
}

std::vector<ChunkSectionMesh> Engine::buildChunkSectionMeshes(int cx, int cz) const {
    static const int kDirs[6][3] = {{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}};
    static const float kCorners[6][4][3] = {
        {{1,1,1},{1,0,1},{1,0,0},{1,1,0}},  // +X
        {{0,1,0},{0,0,0},{0,0,1},{0,1,1}},  // -X
        {{0,1,0},{0,1,1},{1,1,1},{1,1,0}},  // +Y
        {{0,0,1},{0,0,0},{1,0,0},{1,0,1}},  // -Y
        {{0,1,1},{0,0,1},{1,0,1},{1,1,1}},  // +Z
        {{1,1,0},{1,0,0},{0,0,0},{0,1,0}}   // -Z
    };
    static const float kUVs[4][2] = {{0,0},{0,1},{1,1},{1,0}};

    const int minX = cx * kChunkSize;
    const int minZ = cz * kChunkSize;
    const int minSY = sectionFloorDiv16(kMinY);  // -4
    const int maxSY = sectionFloorDiv16(kMaxY);  // 19

    std::vector<ChunkSectionMesh> out;
    for (int sy = minSY; sy <= maxSY; ++sy) {
        const int yStart = std::max(kMinY, sy * kChunkSize);
        const int yEnd = std::min(kMaxY, sy * kChunkSize + kChunkSize - 1);

        ChunkSectionMesh sec;
        sec.cx = cx;
        sec.sy = sy;
        sec.cz = cz;
        std::unordered_map<uint32_t, size_t> groupIndex;
        auto groupFor = [&](BlockId id, int faceKind) -> MeshGroup& {
            const uint32_t key = static_cast<uint32_t>(id) * 3u + static_cast<uint32_t>(faceKind);
            const auto it = groupIndex.find(key);
            if (it != groupIndex.end()) return sec.groups[it->second];
            const size_t idx = sec.groups.size();
            groupIndex[key] = idx;
            sec.groups.push_back(MeshGroup{});
            sec.groups.back().block = id;
            sec.groups.back().face = faceKind;
            return sec.groups.back();
        };

        for (int y = yStart; y <= yEnd; ++y) {
            for (int z = minZ; z < minZ + kChunkSize; ++z) {
                for (int x = minX; x < minX + kChunkSize; ++x) {
                    const BlockId id = blockAt(x, y, z);
                    if (!isChunkMeshBlock(id, y)) continue;
                    for (int f = 0; f < 6; ++f) {
                        const BlockId nb = blockAt(x + kDirs[f][0], y + kDirs[f][1], z + kDirs[f][2]);
                        if (nb != BlockId::Air && !isTranslucent(nb) && nb != BlockId::Door && nb != BlockId::Bed) continue;
                        const int faceKind = f == 2 ? 1 : (f == 3 ? 2 : 0);
                        MeshGroup& grp = groupFor(id, faceKind);
                        const uint32_t base = static_cast<uint32_t>(grp.positions.size() / 3);
                        for (int c = 0; c < 4; ++c) {
                            grp.positions.push_back(x + kCorners[f][c][0]);
                            grp.positions.push_back(y + kCorners[f][c][1]);
                            grp.positions.push_back(z + kCorners[f][c][2]);
                            grp.normals.push_back(static_cast<float>(kDirs[f][0]));
                            grp.normals.push_back(static_cast<float>(kDirs[f][1]));
                            grp.normals.push_back(static_cast<float>(kDirs[f][2]));
                            grp.uvs.push_back(kUVs[c][0]);
                            grp.uvs.push_back(kUVs[c][1]);
                        }
                        grp.indices.push_back(base);
                        grp.indices.push_back(base + 1);
                        grp.indices.push_back(base + 2);
                        grp.indices.push_back(base);
                        grp.indices.push_back(base + 2);
                        grp.indices.push_back(base + 3);
                    }
                }
            }
        }
        if (sec.groups.empty()) continue;

        std::sort(sec.groups.begin(), sec.groups.end(),
                  [](const MeshGroup& a, const MeshGroup& b) {
                      const uint32_t ka = static_cast<uint32_t>(a.block) * 3u + static_cast<uint32_t>(a.face);
                      const uint32_t kb = static_cast<uint32_t>(b.block) * 3u + static_cast<uint32_t>(b.face);
                      return ka < kb;
                  });
        sec.visMask = computeSectionVisMask(cx, sy, cz);
        out.push_back(std::move(sec));
    }
    return out;
}

std::vector<ChunkSectionCoord> Engine::visibleSections(
    float eyeX, float eyeY, float eyeZ,
    float fwdX, float fwdY, float fwdZ,
    float cosHalfFov, float viewDistance,
    const std::vector<SectionVisibilityInput>& loadedSections) {
    static const int kDirs[6][3] = {{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}};
    // Half-diagonal of a 16x16x16 cube = 8 * sqrt(3) ≈ 13.86
    constexpr float kSectionRadius = 13.86f;

    if (loadedSections.empty()) return {};

    // Normalize camera forward vector
    const float fLen = std::sqrt(fwdX * fwdX + fwdY * fwdY + fwdZ * fwdZ);
    if (fLen > 1e-5f) {
        fwdX /= fLen; fwdY /= fLen; fwdZ /= fLen;
    } else {
        fwdX = 0.0f; fwdY = 0.0f; fwdZ = -1.0f;
    }

    // Track loaded chunk columns and section visibility masks
    std::unordered_map<ChunkCoord, bool, ChunkCoordHash> loadedColumns;
    std::unordered_map<ChunkSectionCoord, uint64_t, ChunkSectionCoordHash> visMap;
    visMap.reserve(loadedSections.size());
    for (const auto& s : loadedSections) {
        visMap[ChunkSectionCoord{s.cx, s.sy, s.cz}] = s.visMask;
        loadedColumns[ChunkCoord{s.cx, s.cz}] = true;
    }

    const int minSY = sectionFloorDiv16(kMinY);
    const int maxSY = sectionFloorDiv16(kMaxY) + 1;  // allow sky bridging one section above terrain
    const float maxDist = viewDistance + kSectionRadius;
    const float maxDistSq = maxDist * maxDist;

    auto inFrustum = [&](const ChunkSectionCoord& sc) -> bool {
        const float cx = sc.cx * 16.0f + 8.0f;
        const float cy = sc.sy * 16.0f + 8.0f;
        const float cz = sc.cz * 16.0f + 8.0f;
        const float dx = cx - eyeX;
        const float dy = cy - eyeY;
        const float dz = cz - eyeZ;
        const float distSq = dx * dx + dy * dy + dz * dz;
        // Always keep the section right around the player visible
        if (distSq <= kSectionRadius * kSectionRadius) return true;
        if (distSq > maxDistSq) return false;
        const float dist = std::sqrt(distSq);
        const float dot = (dx * fwdX + dy * fwdY + dz * fwdZ) / dist;
        // Expand angular acceptance by the section bounding sphere's subtended angle
        const float sinSphere = std::min(1.0f, kSectionRadius / dist);
        const float cosAccept = std::cos(std::min(static_cast<float>(M_PI),
            std::acos(std::max(-1.0f, std::min(1.0f, cosHalfFov))) + std::asin(sinSphere)));
        return dot >= cosAccept;
    };

    const ChunkSectionCoord start{
        sectionFloorDiv16(static_cast<int>(std::floor(eyeX))),
        std::max(minSY, std::min(maxSY, sectionFloorDiv16(static_cast<int>(std::floor(eyeY))))),
        sectionFloorDiv16(static_cast<int>(std::floor(eyeZ)))
    };

    struct BfsNode {
        ChunkSectionCoord coord;
        int entryFace;   // -1 for starting section
        uint8_t dirMask; // bitmask of directions already traveled from start (prevents backtracking)
    };

    std::unordered_set<ChunkSectionCoord, ChunkSectionCoordHash> visited;
    visited.reserve(loadedSections.size() * 2);
    std::vector<BfsNode> queue;
    queue.reserve(loadedSections.size() * 2);
    std::vector<ChunkSectionCoord> result;
    result.reserve(loadedSections.size());

    visited.insert(start);
    queue.push_back(BfsNode{start, -1, 0});

    size_t head = 0;
    while (head < queue.size()) {
        const BfsNode cur = queue[head++];
        const auto it = visMap.find(cur.coord);
        const bool hasMesh = (it != visMap.end());
        // Empty sections above/around terrain are open sky air (kVisAllMask)
        const uint64_t mask = hasMesh ? it->second : kVisAllMask;

        if (hasMesh) {
            result.push_back(cur.coord);
        }

        for (int dir = 0; dir < 6; ++dir) {
            // Do not backtrack opposite to a direction we already marched along
            if (cur.dirMask & (1u << oppositeFaceDir(dir))) continue;
            // Water/sight can only exit through `dir` if connected to `entryFace`
            if (cur.entryFace != -1 && !(mask & (1ull << (cur.entryFace * 6 + dir)))) continue;

            const ChunkSectionCoord nb{
                cur.coord.cx + kDirs[dir][0],
                cur.coord.sy + kDirs[dir][1],
                cur.coord.cz + kDirs[dir][2]
            };
            if (nb.sy < minSY || nb.sy > maxSY) continue;
            if (loadedColumns.find(ChunkCoord{nb.cx, nb.cz}) == loadedColumns.end()) continue;
            if (visited.count(nb)) continue;
            if (!inFrustum(nb)) continue;

            visited.insert(nb);
            queue.push_back(BfsNode{nb, oppositeFaceDir(dir), static_cast<uint8_t>(cur.dirMask | (1u << dir))});
        }
    }
    return result;
}

// ---------------------------------------------------------------------------
// Player physics (ported from the Swift render loop).
// ---------------------------------------------------------------------------
namespace {
bool collidesHorizontal(const Engine& eng, float x, float z, float radius,
                        int minY, int maxY, const std::set<Coord>& openDoors) {
    const int minX = static_cast<int>(std::floor(x - radius));
    const int maxX = static_cast<int>(std::floor(x + radius));
    const int minZ = static_cast<int>(std::floor(z - radius));
    const int maxZ = static_cast<int>(std::floor(z + radius));
    for (int bx = minX; bx <= maxX; ++bx)
        for (int by = minY; by <= maxY; ++by)
            for (int bz = minZ; bz <= maxZ; ++bz) {
                const BlockId b = eng.blockAt(bx, by, bz);
                if (b != BlockId::Air && !isPassable(b)) {
                    if (b == BlockId::Door && openDoors.count(Coord{bx, by, bz})) continue;
                    return true;
                }
            }
    return false;
}
}  // namespace

PlayerStepOutput Engine::stepPlayer(const PlayerStepInput& in,
                                    const std::set<Coord>& openDoors) const {
    PlayerStepOutput out;
    float px = in.x, py = in.y, pz = in.z;
    float vy = in.vy;
    bool hasFall = in.hasFallStart;
    float fallStart = in.fallStartY;

    const float forwardX = -std::sin(in.yaw), forwardZ = -std::cos(in.yaw);
    const float rightX = std::cos(in.yaw), rightZ = -std::sin(in.yaw);
    const float wishX = forwardX * in.moveForward + rightX * in.moveStrafe;
    const float wishZ = forwardZ * in.moveForward + rightZ * in.moveStrafe;
    const float wishLen = std::sqrt(wishX * wishX + wishZ * wishZ);
    const float dirX = wishLen > 0.001f ? wishX / wishLen : 0.0f;
    const float dirZ = wishLen > 0.001f ? wishZ / wishLen : 0.0f;

    const bool canSprint = in.sprinting && in.stamina > 1 && (in.creative || in.hunger > 0);
    const float speedBoost = in.hasSpeedPotion ? 1.45f : 1.0f;
    const float dolphin = in.dolphinNear ? 1.28f : 1.0f;
    const float sprintBoost = canSprint ? 1.65f : 1.0f;
    const float moveSpeed = 5.2f * speedBoost * sprintBoost * dolphin;

    if (in.jumpVelocity > 0 && vy == 0) vy = in.jumpVelocity;

    const float radius = 0.28f;
    int feetY = static_cast<int>(std::floor(py - 1.55f));
    int headY = static_cast<int>(std::floor(py - 0.2f));
    if (collidesHorizontal(*this, px, pz, radius, feetY, headY, openDoors)) {
        for (int dy = 1; dy <= 12; ++dy) {
            if (!collidesHorizontal(*this, px, pz, radius, feetY + dy, headY + dy, openDoors)) {
                py = static_cast<float>(feetY + dy) + 1.65f;
                vy = std::max(0.0f, vy);
                hasFall = false;
                feetY = static_cast<int>(std::floor(py - 1.55f));
                headY = static_cast<int>(std::floor(py - 0.2f));
                break;
            }
        }
    }

    const float nextX = px + dirX * moveSpeed * in.dt;
    const float nextZ = pz + dirZ * moveSpeed * in.dt;

    bool autoSteppedThisFrame = false;
    auto tryMoveAxisX = [&](float nx) {
        if (!collidesHorizontal(*this, nx, pz, radius, feetY, headY, openDoors)) { px = nx; return; }
        if (in.autoJump && !autoSteppedThisFrame && vy <= 0.05f &&
            collidesHorizontal(*this, nx, pz, radius, feetY, feetY, openDoors) &&
            !collidesHorizontal(*this, nx, pz, radius, feetY + 1, headY + 1, openDoors)) {
            px = nx; py += 1.0f; autoSteppedThisFrame = true;
        }
    };
    auto tryMoveAxisZ = [&](float nz) {
        if (!collidesHorizontal(*this, px, nz, radius, feetY, headY, openDoors)) { pz = nz; return; }
        if (in.autoJump && !autoSteppedThisFrame && vy <= 0.05f &&
            collidesHorizontal(*this, px, nz, radius, feetY, feetY, openDoors) &&
            !collidesHorizontal(*this, px, nz, radius, feetY + 1, headY + 1, openDoors)) {
            pz = nz; py += 1.0f; autoSteppedThisFrame = true;
        }
    };
    tryMoveAxisX(nextX);
    tryMoveAxisZ(nextZ);

    const int feetCoordY = static_cast<int>(std::floor(py - 1.55f));
    const int headCoordY = static_cast<int>(std::floor(py - 0.2f));
    const int ix = static_cast<int>(std::floor(px));
    const int iz = static_cast<int>(std::floor(pz));
    const bool inWater = blockAt(ix, feetCoordY, iz) == BlockId::Water;
    const bool headSubmerged = blockAt(ix, headCoordY, iz) == BlockId::Water;

    if (inWater) {
        if (headSubmerged) {
            vy = std::max(-0.45f, vy - 1.2f * in.dt);
            if (in.moveForward > 0.15f) vy = std::min(2.2f, vy + 2.8f * in.dt);
        } else {
            vy = std::max(-2.2f, vy - 5.5f * in.dt);
        }
        hasFall = false;
    } else {
        if (vy < -1.5f && !hasFall) { hasFall = true; fallStart = py; }
        vy -= 15.0f * in.dt;
    }

    constexpr float kMinPlayerEyeY = -64.0f + 1.0f + 1.65f; // top of bedrock layer (Y=-64) plus eye height
    const float nextEyeY = py + vy * in.dt;
    const float nextFeetY = nextEyeY - 1.65f;
    bool landed = false;
    if (vy < 0) {
        const int checkY = static_cast<int>(std::floor(nextFeetY));
        const BlockId below = blockAt(ix, checkY, iz);
        if (below != BlockId::Air && !isPassable(below)) {
            if (hasFall) {
                const float drop = fallStart - nextEyeY;
                if (drop > 4.2f) out.landedFallDamage = std::min(10, static_cast<int>((drop - 4.0f) * 1.6f));
                hasFall = false;
            }
            py = static_cast<float>(checkY + 1) + 1.65f;
            vy = 0;
            landed = true;
            if (below == BlockId::Magma) out.magmaHazard = true;
        } else if (nextEyeY <= kMinPlayerEyeY) {
            py = kMinPlayerEyeY;
            vy = 0;
            hasFall = false;
            landed = true;
        } else {
            py = nextEyeY;
        }
    } else {
        py = std::max(kMinPlayerEyeY, nextEyeY);
    }

    out.x = px; out.y = py; out.z = pz; out.vy = vy;
    out.hasFallStart = hasFall; out.fallStartY = fallStart;
    out.headSubmerged = headSubmerged; out.inWater = inWater;
    out.onGround = landed;
    return out;
}

BoatStepOutput Engine::stepBoat(const BoatStepInput& in) const {
    BoatStepOutput out;
    float yaw = in.yaw, speed = in.speed;
    if (std::abs(in.steer) > 0.05f) yaw -= in.steer * in.dt * 1.75f;
    speed += in.forward * 7.0f * in.dt;
    speed *= std::pow(0.985f, in.dt * 60.0f);
    speed = std::max(-2.8f, std::min(8.0f, speed));
    const float dx = -std::sin(yaw) * speed * in.dt;
    const float dz = -std::cos(yaw) * speed * in.dt;
    const float candX = in.x + dx, candZ = in.z + dz;
    const int waterY = static_cast<int>(std::floor(in.y - 0.8f));
    const float samples[5][2] = {{0,0},{-0.48f,-0.58f},{0.48f,-0.58f},{-0.48f,0.58f},{0.48f,0.58f}};
    int supported = 0;
    for (auto& s : samples) {
        const int cx = static_cast<int>(std::floor(candX + s[0]));
        const int cz = static_cast<int>(std::floor(candZ + s[1]));
        if (blockAt(cx, waterY, cz) == BlockId::Water) ++supported;
    }
    float nx = in.x, nz = in.z;
    if (supported >= 3) {
        nx = candX; nz = candZ;
        out.travelled = std::abs(speed * in.dt);
        out.supported = true;
    } else {
        speed *= 0.68f;
    }
    out.x = nx; out.z = nz; out.y = in.y; out.yaw = yaw; out.speed = speed;
    return out;
}

// ---------------------------------------------------------------------------
// Survival timers.
// ---------------------------------------------------------------------------
SurvivalEvent Engine::tickSurvival(SurvivalState& st, const SurvivalInput& in) const {
    SurvivalEvent event;
    if (!in.survival) {
        st.oxygen = 10; st.stamina = 100; st.drowningTimer = 0; st.oxygenTickTimer = 0;
        return event;
    }
    st.oxygenTickTimer += in.dt;
    if (st.oxygenTickTimer >= 1.0f) {
        st.oxygenTickTimer -= 1.0f;
        if (in.headSubmerged && !in.hasWaterBreathing) st.oxygen = std::max(0, st.oxygen - 1);
        else st.oxygen = std::min(10, st.oxygen + 1);
    }
    if (in.headSubmerged && !in.hasWaterBreathing) {
        st.drowningTimer += in.dt;
        if (st.oxygen == 0 && st.drowningTimer >= 1.5f) {
            st.drowningTimer = 0;
            event.damage = 2; event.reason = "Drowning";
        }
    } else {
        st.drowningTimer = 0;
    }
    if (in.canSprint && in.moving) {
        st.stamina = std::max(0.0f, st.stamina - in.dt * 19.0f);
        st.staminaRecoveryDelay = 0.65f;
    } else {
        st.staminaRecoveryDelay = std::max(0.0f, st.staminaRecoveryDelay - in.dt);
        if (st.staminaRecoveryDelay <= 0) {
            const float rate = (in.snowstorm && in.overworld) ? 8.0f : 13.0f;
            st.stamina = std::min(100.0f, st.stamina + in.dt * rate);
        }
    }
    if (in.hasRegeneration && st.health < 20) {
        st.regenerationTickTimer += in.dt;
        if (st.regenerationTickTimer >= 3.0f) {
            st.regenerationTickTimer = 0;
            st.health = std::min(20, st.health + 1);
        }
    } else {
        st.regenerationTickTimer = 0;
    }
    if (in.overworld && st.hunger >= 18 && st.health > 0 && st.health < 20) {
        st.naturalRegenerationTimer += in.dt;
        if (st.naturalRegenerationTimer >= 4.0f) {
            st.naturalRegenerationTimer = 0;
            st.health = std::min(20, st.health + 1);
            st.hunger = std::max(0, st.hunger - 1);
        }
    } else {
        st.naturalRegenerationTimer = 0;
    }
    if (st.hunger == 0 && st.health > 1) {
        st.starvationTimer += in.dt;
        if (st.starvationTimer >= 8.0f) {
            st.starvationTimer = 0;
            if (event.damage == 0) { event.damage = 1; event.reason = "Starvation"; }
        }
    } else {
        st.starvationTimer = 0;
    }
    if (in.shouldDrainHunger && st.hunger > 0) st.hunger = std::max(0, st.hunger - 1);
    return event;
}

// ---------------------------------------------------------------------------
// Block simulation ticks. Active-cell sets only: the previous Swift code
// sorted/filtered the entire world dictionary every 0.85s on the main
// thread, which is a guaranteed hitch as worlds grow.
// ---------------------------------------------------------------------------
std::vector<Edit> Engine::stepFallingBlocks(int budget) {
    std::vector<Coord> cells(fallingActive_.begin(), fallingActive_.end());
    std::sort(cells.begin(), cells.end(),
              [](const Coord& a, const Coord& b) { return a.y < b.y; });
    std::vector<Edit> out;
    int used = 0;
    for (const Coord& c : cells) {
        if (used >= budget) break;
        if (fallingActive_.find(c) == fallingActive_.end()) continue;
        const BlockId b = storedBlockAt(c.x, c.y, c.z);
        if (!obeysGravity(b) || c.y <= 1) { fallingActive_.erase(c); continue; }
        const Coord below{c.x, c.y - 1, c.z};
        if (storedBlockAt(below.x, below.y, below.z) == BlockId::Air &&
            blockAt(below.x, below.y, below.z) == BlockId::Air) {
            ++used;
            out.push_back(Edit{c.x, c.y, c.z, BlockId::Air});
            out.push_back(Edit{below.x, below.y, below.z, b});
            setBlock(c.x, c.y, c.z, BlockId::Air, true);
            setBlock(below.x, below.y, below.z, b, true);
        } else if (blockAt(below.x, below.y, below.z) != BlockId::Air) {
            fallingActive_.erase(c);  // resting on something
        }
    }
    return out;
}

std::vector<Edit> Engine::stepFlowingWater(int budget) {
    std::vector<Coord> cells(waterActive_.begin(), waterActive_.end());
    std::sort(cells.begin(), cells.end(), [](const Coord& a, const Coord& b) { return a.y < b.y; });
    std::vector<Edit> out;
    static const int kDirs[4][2] = {{1,0},{-1,0},{0,1},{0,-1}};
    int used = 0;
    for (const Coord& c : cells) {
        if (used >= budget) break;
        if (storedBlockAt(c.x, c.y, c.z) != BlockId::Water) { waterActive_.erase(c); continue; }
        const Coord below{c.x, c.y - 1, c.z};
        if (c.y > 1 && storedBlockAt(below.x, below.y, below.z) == BlockId::Air &&
            blockAt(below.x, below.y, below.z) == BlockId::Air) {
            ++used;
            out.push_back(Edit{below.x, below.y, below.z, BlockId::Water});
            setBlock(below.x, below.y, below.z, BlockId::Water, false);
            continue;
        }
        // Rotate the preferred direction by cell coordinates so water does not
        // always bias toward +X. A neighbouring water block may support a
        // horizontal continuation, allowing streams to spread and then cascade.
        const int rotation = (std::abs(c.x * 31 + c.z * 17) & 3);
        for (int offset = 0; offset < 4; ++offset) {
            const int* d = kDirs[(rotation + offset) & 3];
            const Coord side{c.x + d[0], c.y, c.z + d[1]};
            const Coord support{side.x, side.y - 1, side.z};
            const BlockId sup = blockAt(support.x, support.y, support.z);
            const bool supported = sup != BlockId::Air;
            if (storedBlockAt(side.x, side.y, side.z) == BlockId::Air &&
                blockAt(side.x, side.y, side.z) == BlockId::Air && supported) {
                ++used;
                out.push_back(Edit{side.x, side.y, side.z, BlockId::Water});
                setBlock(side.x, side.y, side.z, BlockId::Water, false);
                break; // bounded to one horizontal cell per active source per tick
            }
        }
    }
    return out;
}

bool Engine::isCropHydrated(Coord crop) const {
    for (int dx = -4; dx <= 4; ++dx)
        for (int dz = -4; dz <= 4; ++dz) {
            if (std::abs(dx) + std::abs(dz) > 4) continue;
            for (int dy = -1; dy <= 1; ++dy)
                if (blockAt(crop.x + dx, crop.y + dy, crop.z + dz) == BlockId::Water) return true;
        }
    return false;
}

std::vector<Engine::CropChange> Engine::stepCropGrowth(bool rain, bool snowstorm, bool overworld) {
    ++cropGrowthCycle_;
    std::vector<CropChange> out;
    for (auto& kv : crops_) {
        const Coord c = kv.first;
        if (storedBlockAt(c.x, c.y, c.z) != BlockId::Crop) continue;
        const bool hydrated = isCropHydrated(c);
        int& stage = kv.second;
        bool grow = false;
        if (stage < 3) {
            const bool rainHydrated = rain && overworld;
            if (hydrated || rainHydrated || cropGrowthCycle_ % 2 == 0) grow = true;
            if (snowstorm && !hydrated && cropGrowthCycle_ % 3 != 0) grow = false;
        }
        if (grow) {
            stage = std::min(3, stage + 1);
            out.push_back(CropChange{c, stage, hydrated});
        } else if (true) {
            // Report hydration tint changes even without growth (Swift did).
            out.push_back(CropChange{c, stage, hydrated});
        }
    }
    return out;
}

FurnaceStep Engine::tickFurnace(FurnaceState& st, bool coalAvailable, double dt) {
    FurnaceStep step;
    if (st.queued <= 0 && st.burnRemaining <= 0) {
        st.smeltProgress = 0;
        return step;
    }
    if (st.burnRemaining > 0) {
        st.burnRemaining = std::max(0.0, st.burnRemaining - dt);
    } else if (st.queued > 0 && coalAvailable) {
        step.consumedCoal = true;
        st.burnRemaining = 8.0;
    }
    if (st.queued > 0 && st.burnRemaining > 0) {
        st.smeltProgress += dt / 3.0;
        if (st.smeltProgress >= 1.0) {
            st.smeltProgress = 0;
            st.queued -= 1;
            step.smelted = 1;
        }
    }
    return step;
}

// ---------------------------------------------------------------------------
// Redstone.
// ---------------------------------------------------------------------------
std::set<Coord> Engine::poweredCoords(const std::set<Coord>& sources) const {
    std::set<Coord> powered;
    static const int kDirs[6][3] = {{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}};
    for (const Coord& src : sources) {
        powered.insert(src);
        std::vector<Coord> queue{src};
        size_t head = 0;
        while (head < queue.size()) {
            const Coord cur = queue[head++];
            for (auto& d : kDirs) {
                const Coord nb{cur.x + d[0], cur.y + d[1], cur.z + d[2]};
                if (powered.count(nb)) continue;
                const BlockId t = blockAt(nb.x, nb.y, nb.z);
                if (t == BlockId::Air) continue;
                powered.insert(nb);
                if ((t == BlockId::RedstoneDust || t == BlockId::Repeater) &&
                    powered.size() < 48)
                    queue.push_back(nb);
            }
        }
    }
    return powered;
}

std::set<Coord> Engine::pressedPressurePlates(
    const std::array<float, 3>& playerPos,
    const std::vector<std::array<float, 3>>& mobPositions) const {
    std::set<Coord> pressed;
    for (const Coord& c : pressurePlates_) {
        const float cx = c.x + 0.5f, cz = c.z + 0.5f;
        const bool playerOn = std::abs(playerPos[1] - static_cast<float>(c.y)) < 2.0f &&
                              std::abs(playerPos[0] - cx) < 0.72f &&
                              std::abs(playerPos[2] - cz) < 0.72f;
        bool mobOn = false;
        for (const auto& m : mobPositions) {
            if (std::abs(m[1] - static_cast<float>(c.y)) < 1.5f &&
                std::abs(m[0] - cx) < 0.72f && std::abs(m[2] - cz) < 0.72f) { mobOn = true; break; }
        }
        if (playerOn || mobOn) pressed.insert(c);
    }
    return pressed;
}

std::vector<Edit> Engine::pistonPushEdits(Coord piston, int dx, int dy, int dz) const {
    std::vector<std::pair<Coord, BlockId>> chain;
    for (int step = 1; step <= 4; ++step) {
        const Coord c{piston.x + dx * step, piston.y + dy * step, piston.z + dz * step};
        const BlockId t = blockAt(c.x, c.y, c.z);
        if (t == BlockId::Air) break;
        if (t == BlockId::Bedrock || t == BlockId::Obsidian) return {};
        chain.push_back({c, t});
    }
    if (chain.empty()) return {};
    const Coord last = chain.back().first;
    const Coord dest{last.x + dx, last.y + dy, last.z + dz};
    if (blockAt(dest.x, dest.y, dest.z) != BlockId::Air) return {};
    std::vector<Edit> out;
    for (auto it = chain.rbegin(); it != chain.rend(); ++it) {
        const Coord target{it->first.x + dx, it->first.y + dy, it->first.z + dz};
        out.push_back(Edit{it->first.x, it->first.y, it->first.z, BlockId::Air});
        out.push_back(Edit{target.x, target.y, target.z, it->second});
    }
    return out;
}

std::vector<Coord> Engine::tntCells(Coord center) const {
    std::vector<Coord> out;
    for (int dx = -1; dx <= 1; ++dx)
        for (int dy = -1; dy <= 1; ++dy)
            for (int dz = -1; dz <= 1; ++dz) {
                const Coord c{center.x + dx, center.y + dy, center.z + dz};
                const BlockId b = blockAt(c.x, c.y, c.z);
                if (c.y > -64 && b != BlockId::Air && b != BlockId::Bedrock) out.push_back(c);
            }
    return out;
}

// ---------------------------------------------------------------------------
// Leaf decay (ported): leaves with no log within 2x2x2 fall.
// ---------------------------------------------------------------------------
std::vector<Coord> decayedLeavesAround(
    const std::function<BlockId(int,int,int)>& at, Coord broken) {
    std::vector<Coord> out;
    auto isLog = [](BlockId b) {
        return b == BlockId::Wood || b == BlockId::SpruceLog || b == BlockId::BirchLog;
    };
    for (int dx = -3; dx <= 3; ++dx)
        for (int dy = -1; dy <= 4; ++dy)
            for (int dz = -3; dz <= 3; ++dz) {
                const Coord c{broken.x + dx, broken.y + dy, broken.z + dz};
                if (at(c.x, c.y, c.z) != BlockId::Leaves) continue;
                bool hasLog = false;
                for (int lx = -2; lx <= 2 && !hasLog; ++lx)
                    for (int ly = -2; ly <= 2 && !hasLog; ++ly)
                        for (int lz = -2; lz <= 2; ++lz)
                            if (isLog(at(c.x + lx, c.y + ly, c.z + lz))) { hasLog = true; break; }
                if (!hasLog) out.push_back(c);
            }
    return out;
}

// ---------------------------------------------------------------------------
// Mobs.
// ---------------------------------------------------------------------------
MobKind mobKindFromName(const std::string& name) {
    static const std::pair<const char*, MobKind> kTable[] = {
        {"Sheep", MobKind::Sheep}, {"Pig", MobKind::Pig}, {"Cow", MobKind::Cow},
        {"Chicken", MobKind::Chicken}, {"Wolf", MobKind::Wolf}, {"Fox", MobKind::Fox},
        {"Bear", MobKind::Bear}, {"Fish", MobKind::Fish}, {"Dolphin", MobKind::Dolphin},
        {"Turtle", MobKind::Turtle}, {"Guardian", MobKind::Guardian},
        {"Villager", MobKind::Villager}, {"Slime", MobKind::Slime},
        {"Zombie", MobKind::Zombie}, {"Skeleton", MobKind::Skeleton},
        {"Creeper", MobKind::Creeper}, {"Enderman", MobKind::Enderman},
        {"Ender Dragon", MobKind::EnderDragon}, {"Iron Golem", MobKind::IronGolem},
        {"Spider", MobKind::Spider}, {"Blaze", MobKind::Blaze},
    };
    for (auto& kv : kTable) if (name == kv.first) return kv.second;
    return MobKind::Sheep;
}
const char* mobKindName(MobKind k) {
    switch (k) {
        case MobKind::Sheep: return "Sheep";
        case MobKind::Pig: return "Pig";
        case MobKind::Cow: return "Cow";
        case MobKind::Chicken: return "Chicken";
        case MobKind::Wolf: return "Wolf";
        case MobKind::Fox: return "Fox";
        case MobKind::Bear: return "Bear";
        case MobKind::Fish: return "Fish";
        case MobKind::Dolphin: return "Dolphin";
        case MobKind::Turtle: return "Turtle";
        case MobKind::Guardian: return "Guardian";
        case MobKind::Villager: return "Villager";
        case MobKind::Slime: return "Slime";
        case MobKind::Zombie: return "Zombie";
        case MobKind::Skeleton: return "Skeleton";
        case MobKind::Creeper: return "Creeper";
        case MobKind::Enderman: return "Enderman";
        case MobKind::EnderDragon: return "Ender Dragon";
        case MobKind::IronGolem: return "Iron Golem";
        case MobKind::Spider: return "Spider";
        case MobKind::Blaze: return "Blaze";
    }
    return "Sheep";
}
bool mobIsHostile(MobKind k) {
    return k == MobKind::Zombie || k == MobKind::Skeleton || k == MobKind::Creeper ||
           k == MobKind::Enderman || k == MobKind::EnderDragon || k == MobKind::Spider ||
           k == MobKind::Blaze || k == MobKind::Guardian;
}

MobStepResult Engine::mobStep(std::vector<MobState>& mobs, float dt,
                              const MobContext& ctx, Rng& rng) const {
    MobStepResult result;
    const float pgX = ctx.playerX, pgY = ctx.playerY - 1.0f, pgZ = ctx.playerZ;

    auto nearestVillager = [&](float x, float z, float radius) -> int {
        int best = -1; float bestD = radius;
        for (int i = 0; i < static_cast<int>(mobs.size()); ++i) {
            if (mobs[i].kind != MobKind::Villager || mobs[i].hp <= 0) continue;
            const float d = dist2d(mobs[i].x, mobs[i].z, x, z);
            if (d <= radius && d < bestD) { bestD = d; best = i; }
        }
        return best;
    };
    auto nearestHostile = [&](float x, float z, float radius, const MobKind* kinds, int n) -> int {
        int best = -1; float bestD = radius;
        for (int i = 0; i < static_cast<int>(mobs.size()); ++i) {
            bool ok = false;
            for (int j = 0; j < n; ++j) if (mobs[i].kind == kinds[j]) ok = true;
            if (!ok || mobs[i].hp <= 0) continue;
            const float d = dist2d(mobs[i].x, mobs[i].z, x, z);
            if (d <= radius && d < bestD) { bestD = d; best = i; }
        }
        return best;
    };

    for (int idx = 0; idx < static_cast<int>(mobs.size()); ++idx) {
        MobState& m = mobs[idx];
        m.wanderTimer -= dt;
        m.attackCooldown = std::max(0.0f, m.attackCooldown - dt);
        if (m.isElderGuardian && m.hp > 0 &&
            dist3d(m.x, m.y, m.z, ctx.playerX, ctx.playerY, ctx.playerZ) < 18.0f)
            result.miningFatigueForPlayer = 1;
        m.loveTimer = std::max(0.0f, m.loveTimer - dt);
        m.breedCooldown = std::max(0.0f, m.breedCooldown - dt);
        if (m.isBaby) {
            m.ageTimer = std::max(0.0f, m.ageTimer - dt);
            if (m.ageTimer <= 0) m.isBaby = false;
        }
        const float kbDecay = std::max(0.0f, 1.0f - dt * 8.0f);
        m.knockbackX *= kbDecay; m.knockbackZ *= kbDecay;

        const bool hostile = mobIsHostile(m.kind);
        bool skipGroundMove = false;

        if (m.kind == MobKind::Guardian) {
            const float dist = dist3d(m.x, m.y, m.z, ctx.playerX, ctx.playerY, ctx.playerZ);
            const float range = m.isElderGuardian ? 22.0f : 12.0f;
            if (dist < range) {
                m.yaw = yawToward(ctx.playerX - m.x, ctx.playerZ - m.z);
                if (m.attackCooldown <= 0) {
                    m.attackCooldown = m.isElderGuardian ? 2.0f : 3.0f;
                    MobEvent ev; ev.type = MobEvent::Arrow; ev.mobIndex = idx;
                    ev.fromX = m.x; ev.fromY = m.y + 0.1f; ev.fromZ = m.z;
                    ev.toX = ctx.playerX; ev.toY = ctx.playerY - 0.25f; ev.toZ = ctx.playerZ;
                    result.events.push_back(ev);
                }
            } else if (m.wanderTimer <= 0) {
                m.wanderTimer = rng.uniform(1.5f, 3.0f);
                m.yaw = rng.uniform(0.0f, 6.2831853f);
            }
        } else if (m.isTamed && (m.kind == MobKind::Wolf || m.kind == MobKind::Fox || m.kind == MobKind::Bear)) {
            const float distToPlayer = dist2d(pgX, pgZ, m.x, m.z);
            const int maxHP = m.kind == MobKind::Bear ? 28 : 12;
            if (distToPlayer < 10.0f && m.hp < maxHP) {
                m.petRegenTimer += dt;
                if (m.petRegenTimer >= 5.0f) {
                    m.hp = std::min(maxHP, m.hp + 1);
                    m.petRegenTimer = 0;
                    MobEvent ev; ev.type = MobEvent::HealMob; ev.mobIndex = idx; ev.damage = m.hp;
                    result.events.push_back(ev);
                }
            } else {
                m.petRegenTimer = 0;
            }
            if (!m.isSitting && !m.isGuarding && distToPlayer > 20.0f) {
                const float angle = ctx.playerYaw + (m.idHash % 2 == 0 ? 0.8f : -0.8f);
                const float catchX = ctx.playerX - std::sin(angle) * 1.8f;
                const float catchZ = ctx.playerZ - std::cos(angle) * 1.8f;
                const float ground = static_cast<float>(highestSolidY(
                    static_cast<int>(std::floor(catchX)), static_cast<int>(std::floor(catchZ)))) + 1.0f;
                MobEvent ev; ev.type = MobEvent::TeleportToPlayer; ev.mobIndex = idx;
                ev.toX = catchX; ev.toY = ground; ev.toZ = catchZ;
                result.events.push_back(ev);
                m.x = catchX; m.y = ground; m.z = catchZ; m.velocityY = 0;
            }
            if (m.isSitting) {
                m.velocityY = 0;
                skipGroundMove = true;
            } else {
                m.petGuardMoving = false;
                const float huntRadius = m.isGuarding ? 10.0f : 7.0f;
                static const MobKind kPrey[] = {MobKind::Zombie, MobKind::Skeleton, MobKind::Creeper,
                                                MobKind::Spider, MobKind::Slime, MobKind::Enderman, MobKind::Blaze};
                const int prey = nearestHostile(m.x, m.z, huntRadius, kPrey, 7);
                if (prey >= 0) {
                    MobState& p = mobs[prey];
                    const float dx = p.x - m.x, dz = p.z - m.z;
                    const float d = std::sqrt(dx*dx + dz*dz);
                    if (d > 1.0f) { m.yaw = yawToward(dx, dz); m.petGuardMoving = true; }
                    if (d < 1.35f && m.attackCooldown <= 0) {
                        m.attackCooldown = m.kind == MobKind::Bear ? 1.0f : 1.35f;
                        const int dmg = m.kind == MobKind::Bear ? 6 : 4;
                        p.hp -= dmg;
                        if (d > 0.01f) { p.knockbackX += (dx / d) * 2.8f; p.knockbackZ += (dz / d) * 2.8f; }
                        MobEvent ev; ev.type = MobEvent::DamageMob; ev.mobIndex = idx; ev.otherIndex = prey; ev.damage = dmg;
                        result.events.push_back(ev);
                    }
                } else if (!m.isGuarding) {
                    const float dx = pgX - m.x, dz = pgZ - m.z;
                    if (std::sqrt(dx*dx + dz*dz) > 2.2f) m.yaw = yawToward(dx, dz);
                    else if (std::sqrt(dx*dx + dz*dz) < 1.2f) m.wanderTimer = std::max(m.wanderTimer, 0.4f);
                } else if (m.hasGuard) {
                    const float dx = m.guardX - m.x, dz = m.guardZ - m.z;
                    if (std::sqrt(dx*dx + dz*dz) > 1.0f) { m.yaw = yawToward(dx, dz); m.petGuardMoving = true; }
                }
            }
        } else if (m.kind == MobKind::IronGolem) {
            static const MobKind kTargets[] = {MobKind::Zombie, MobKind::Skeleton, MobKind::Creeper, MobKind::Enderman};
            const int target = nearestHostile(m.x, m.z, 16.0f, kTargets, 4);
            if (target >= 0) {
                MobState& t = mobs[target];
                const float dx = t.x - m.x, dz = t.z - m.z;
                const float d = std::sqrt(dx*dx + dz*dz);
                if (d > 1.25f) m.yaw = yawToward(dx, dz);
                if (d <= 1.55f && m.attackCooldown <= 0) {
                    m.attackCooldown = 1.15f;
                    t.hp -= 7;
                    if (d > 0.01f) { t.knockbackX += (dx / d) * 5.5f; t.knockbackZ += (dz / d) * 5.5f; }
                    MobEvent ev; ev.type = MobEvent::DamageMob; ev.mobIndex = idx; ev.otherIndex = target; ev.damage = 7;
                    result.events.push_back(ev);
                }
            }
        } else if (hostile) {
            int raidIdx = -1;
            if (ctx.isNight && m.kind != MobKind::Guardian) raidIdx = nearestVillager(m.x, m.z, 12.0f);
            float tx = pgX, tz = pgZ;
            if (raidIdx >= 0) { tx = mobs[raidIdx].x; tz = mobs[raidIdx].z; }
            const float dx = tx - m.x, dz = tz - m.z;
            const float d = std::sqrt(dx*dx + dz*dz);
            const float chaseRadius = raidIdx < 0 ? 14.0f : 12.0f;
            if (d < chaseRadius && d > 0.2f) m.yaw = yawToward(dx, dz);
            else if (m.wanderTimer <= 0) {
                m.wanderTimer = rng.uniform(1.2f, 2.8f);
                m.yaw = rng.uniform(0.0f, 6.2831853f);
            }
        } else if (m.kind == MobKind::Villager) {
            // Steering is path-based in the caller (villagerPath); here we only
            // decide sleeping + wander bookkeeping, exactly as Swift did when
            // the villager arrived at its scheduled target.
            float tx = 0, tz = 0; bool hasTarget = false;
            if (ctx.isNight) { if (m.hasHome) { tx = m.homeX; tz = m.homeZ; hasTarget = true; } }
            else if (m.hasWork) { tx = m.workX; tz = m.workZ; hasTarget = true; }
            else if (m.hasHome) { tx = m.homeX; tz = m.homeZ; hasTarget = true; }
            if (hasTarget) {
                if (dist2d(tx, tz, m.x, m.z) > 0.8f) m.isSleeping = false;
                else m.isSleeping = ctx.isNight;
                m.wanderTimer = 0.4f;
            } else if (m.wanderTimer <= 0) {
                m.wanderTimer = rng.uniform(1.2f, 2.8f);
                m.yaw = rng.uniform(0.0f, 6.2831853f);
            }
            skipGroundMove = true;  // caller steers along the BFS path
        } else if (m.wanderTimer <= 0) {
            m.wanderTimer = rng.uniform(1.2f, 2.8f);
            m.yaw = rng.uniform(0.0f, 6.2831853f);
        }

        if (m.kind == MobKind::Creeper) {
            const float d = dist3d(m.x, m.y, m.z, pgX, pgY, pgZ);
            if (d < 3.15f) {
                m.creeperPrimed = true;
                m.creeperFuseRemaining -= dt;
                if (m.creeperFuseRemaining <= 0) {
                    MobEvent ev; ev.type = MobEvent::ExplodeCreeper; ev.mobIndex = idx;
                    result.events.push_back(ev);
                    m.hp = -999;
                }
            } else if (d > 4.1f) {
                m.creeperPrimed = false;
                m.creeperFuseRemaining = 1.45f;
            }
        }

        if ((m.kind == MobKind::Skeleton || m.kind == MobKind::Blaze) && m.attackCooldown <= 0) {
            const float d = dist3d(m.x, m.y, m.z, pgX, pgY, pgZ);
            const float range = m.kind == MobKind::Blaze ? 15.0f : 13.0f;
            if (d < range) {
                m.attackCooldown = m.kind == MobKind::Blaze ? 2.0f : 2.4f;
                MobEvent ev; ev.type = MobEvent::Arrow; ev.mobIndex = idx;
                ev.fromX = m.x; ev.fromY = m.y + (m.kind == MobKind::Blaze ? 0.9f : 1.2f); ev.fromZ = m.z;
                ev.toX = ctx.playerX; ev.toY = ctx.playerY - 0.3f; ev.toZ = ctx.playerZ;
                ev.fiery = m.kind == MobKind::Blaze;
                result.events.push_back(ev);
            }
        }

        // Night raid on villagers (Swift: hostile within ~1.5 cells).
        if (hostile && ctx.isNight) {
            const int v = nearestVillager(m.x, m.z, 1.5f);
            if (v >= 0 && v != idx) {
                MobState& vill = mobs[v];
                vill.raidDamageCooldown = std::max(0.0f, vill.raidDamageCooldown - dt);
                if (vill.raidDamageCooldown <= 0) {
                    vill.raidDamageCooldown = 1.8f;
                    vill.hp -= 2;
                    MobEvent ev; ev.type = MobEvent::DamageMob; ev.mobIndex = idx; ev.otherIndex = v; ev.damage = 2;
                    result.events.push_back(ev);
                }
            }
        }

        // --- movement integration -------------------------------------------
        if (m.kind == MobKind::EnderDragon) {
            m.dragonPhaseTimer -= dt;
            if (ctx.hasNearbyEndCrystal && m.hp < 28) {
                m.dragonHealTimer += dt;
                if (m.dragonHealTimer >= 2.0f) { m.dragonHealTimer = 0; m.hp = std::min(28, m.hp + 1); }
            }
            if (m.attackCooldown <= 0 && dist3d(m.x, m.y, m.z, pgX, pgY, pgZ) < 19.0f) {
                m.attackCooldown = 3.6f;
                MobEvent ev; ev.type = MobEvent::Arrow; ev.mobIndex = idx;
                ev.fromX = m.x; ev.fromY = m.y + 1.5f; ev.fromZ = m.z;
                ev.toX = ctx.playerX; ev.toY = ctx.playerY - 0.35f; ev.toZ = ctx.playerZ;
                ev.fiery = true;
                result.events.push_back(ev);
            }
            if (m.dragonPhaseTimer <= 0) {
                if (m.dragonPhase == 0) { m.dragonPhase = 1; m.dragonPhaseTimer = 2.5f; }
                else if (m.dragonPhase == 1) { m.dragonPhase = 2; m.dragonPhaseTimer = 3.0f; }
                else { m.dragonPhase = 0; m.dragonPhaseTimer = 4.0f; }
            }
            const float speed = m.dragonPhase == 1 ? 4.4f : 2.6f;
            const float nx = m.x - std::sin(m.yaw) * speed * dt + m.knockbackX * dt;
            const float nz = m.z - std::cos(m.yaw) * speed * dt + m.knockbackZ * dt;
            const float gy = static_cast<float>(highestSolidY(
                static_cast<int>(std::floor(nx)), static_cast<int>(std::floor(nz))));
            float targetY;
            if (m.dragonPhase == 0) targetY = gy + 4.2f + std::sin(m.wanderTimer * 2.0f) * 0.6f;
            else if (m.dragonPhase == 1) targetY = gy + 1.4f;
            else targetY = gy + 1.0f;
            m.x = nx; m.z = nz;
            m.y = lerpF(m.y, targetY, std::min(1.0f, dt * 4.0f));
        } else if (m.kind == MobKind::Fish || m.kind == MobKind::Dolphin ||
                   m.kind == MobKind::Turtle || m.kind == MobKind::Guardian) {
            if (m.kind == MobKind::Dolphin && ctx.dolphinGuideActive && ctx.hasTreasureTarget) {
                const float dx = ctx.treasureX + 0.5f - m.x, dz = ctx.treasureZ + 0.5f - m.z;
                if (std::sqrt(dx*dx + dz*dz) > 2.0f) m.yaw = yawToward(dx, dz);
            }
            if (m.wanderTimer <= 0) {
                m.wanderTimer = rng.uniform(m.kind == MobKind::Turtle ? 2.0f : 1.0f,
                                             m.kind == MobKind::Turtle ? 4.0f : 2.6f);
                m.yaw += rng.uniform(m.kind == MobKind::Turtle ? -0.65f : -1.15f,
                                      m.kind == MobKind::Turtle ? 0.65f : 1.15f);
            }
            const float swimSpeed = m.kind == MobKind::Guardian
                ? (m.isElderGuardian ? 1.15f : 0.95f)
                : (m.kind == MobKind::Dolphin ? 1.65f : (m.kind == MobKind::Turtle ? 0.42f : 0.82f));
            const float nx = m.x - std::sin(m.yaw) * swimSpeed * dt;
            const float nz = m.z - std::cos(m.yaw) * swimSpeed * dt;
            const int gx = static_cast<int>(std::floor(nx));
            const int gz = static_cast<int>(std::floor(nz));
            const int currentY = static_cast<int>(std::floor(m.y));
            if (blockAt(gx, currentY, gz) == BlockId::Water) {
                const float bob = std::sin(ctx.timeSeconds * (m.kind == MobKind::Turtle ? 0.8f : 2.0f) +
                                           static_cast<float>(m.idHash % 100)) * 0.10f;
                const float targetY = static_cast<float>(currentY) + 0.35f + bob;
                m.y = lerpF(m.y, targetY, std::min(1.0f, dt * 2.2f));
                m.x = nx; m.z = nz;
            } else {
                m.yaw += 0.72f * 3.14159265f;
            }
        } else if (!skipGroundMove) {
            float speed = 1.2f;
            switch (m.kind) {
                case MobKind::Enderman: speed = 2.4f; break;
                case MobKind::Spider: speed = 3.0f; break;
                case MobKind::Blaze: speed = 1.35f; break;
                case MobKind::Zombie: case MobKind::Skeleton: speed = 2.0f; break;
                case MobKind::Creeper: speed = m.creeperPrimed ? 0.0f : 2.0f; break;
                case MobKind::Slime: speed = 1.8f; break;
                case MobKind::Sheep: case MobKind::Pig: case MobKind::Cow: case MobKind::Chicken: speed = 1.2f; break;
                case MobKind::Wolf: speed = m.isTamed ? ((m.isSitting || (m.isGuarding && !m.petGuardMoving)) ? 0.0f : 3.1f) : 1.8f; break;
                case MobKind::Fox: speed = m.isTamed ? ((m.isSitting || (m.isGuarding && !m.petGuardMoving)) ? 0.0f : 2.8f) : 2.0f; break;
                case MobKind::Bear: speed = m.isTamed ? ((m.isSitting || (m.isGuarding && !m.petGuardMoving)) ? 0.0f : 2.4f) : 1.45f; break;
                case MobKind::Fish: speed = 0.9f; break;
                case MobKind::Dolphin: speed = 1.65f; break;
                case MobKind::Turtle: speed = 0.42f; break;
                case MobKind::Guardian: speed = 0.95f; break;
                case MobKind::Villager: speed = m.isBaby ? 0.9f : 1.2f; break;
                case MobKind::EnderDragon: speed = 2.6f; break;
                case MobKind::IronGolem: speed = 2.8f; break;
            }
            const float nx = m.x - std::sin(m.yaw) * speed * dt + m.knockbackX * dt;
            const float nz = m.z - std::cos(m.yaw) * speed * dt + m.knockbackZ * dt;
            const int gx = static_cast<int>(std::floor(nx));
            const int gz = static_cast<int>(std::floor(nz));
            const int curFloorY = static_cast<int>(std::floor(m.y - 0.1f));
            const BlockId stepBlock = blockAt(gx, curFloorY, gz);
            const BlockId headBlock = blockAt(gx, curFloorY + 1, gz);
            if (stepBlock != BlockId::Air && !isPassable(stepBlock)) {
                if (headBlock == BlockId::Air || isPassable(headBlock))
                    m.velocityY = std::max(m.velocityY, 5.4f);
            }
            m.velocityY -= 15.0f * dt;
            const float nextY = m.y + m.velocityY * dt;
            const float groundY = static_cast<float>(highestSolidY(gx, gz)) + 1.0f;
            if (nextY <= groundY) { m.x = nx; m.z = nz; m.y = groundY; m.velocityY = 0; }
            else { m.x = nx; m.z = nz; m.y = nextY; }
        }

        // Melee contact damage (Swift shared a timer; per-mob cooldown is the
        // same rule without cross-mob interference).
        if (hostile && m.kind != MobKind::Creeper && m.hp > 0) {
            const float d = dist3d(m.x, m.y, m.z, pgX, pgY, pgZ);
            if (d < 1.45f && m.attackCooldown <= 0) {
                m.attackCooldown = 1.1f;
                MobEvent ev; ev.type = MobEvent::DamagePlayer; ev.mobIndex = idx;
                ev.damage = m.kind == MobKind::EnderDragon ? 4 : 2;
                result.events.push_back(ev);
            }
        }
    }
    return result;
}

Engine::ArrowStep Engine::stepArrow(Engine::ArrowState& a, float playerX, float playerY, float playerZ, float dt) const {
    ArrowStep out;
    a.life -= dt;
    a.vy -= 9.8f * dt;
    a.x += a.vx * dt; a.y += a.vy * dt; a.z += a.vz * dt;
    const int hx = static_cast<int>(std::floor(a.x));
    const int hy = static_cast<int>(std::floor(a.y));
    const int hz = static_cast<int>(std::floor(a.z));
    const BlockId hit = blockAt(hx, hy, hz);
    out.hitSolid = hit != BlockId::Air && !isPassable(hit);
    const float dx = a.x - playerX, dy = a.y - (playerY - 0.7f), dz = a.z - playerZ;
    out.hitPlayer = std::sqrt(dx*dx + dy*dy + dz*dz) < 0.85f;
    out.expired = out.hitSolid || out.hitPlayer || a.life <= 0;
    out.x = a.x; out.y = a.y; out.z = a.z;
    out.vx = a.vx; out.vy = a.vy; out.vz = a.vz; out.life = a.life;
    return out;
}

// ---------------------------------------------------------------------------
// Villager pathing + destinations (BFS, same limits as Swift).
// ---------------------------------------------------------------------------
bool Engine::villagerCellWalkable(int cx, int cz, int fromY, int& floorYOut) const {
    const int floorY = highestSolidY(cx, cz);
    floorYOut = floorY;
    if (std::abs(floorY - fromY) > 1) return false;
    const BlockId feet = blockAt(cx, floorY + 1, cz);
    const BlockId head = blockAt(cx, floorY + 2, cz);
    const bool feetBlocked = feet != BlockId::Air && !isPassable(feet);
    const bool headBlocked = head != BlockId::Air && !isPassable(head);
    return !feetBlocked && !headBlocked;
}

std::vector<std::array<float,3>> Engine::villagerPath(float sx, float, float sz,
                                                      float tx, float, float tz) const {
    const int startX = static_cast<int>(std::floor(sx));
    const int startZ = static_cast<int>(std::floor(sz));
    const int goalX = static_cast<int>(std::floor(tx));
    const int goalZ = static_cast<int>(std::floor(tz));
    if (startX == goalX && startZ == goalZ) return {};
    using Cell = std::pair<int,int>;
    std::vector<Cell> queue;
    queue.push_back({startX, startZ});
    std::unordered_map<long long, Cell> previous;
    auto key = [](int x, int z) { return (static_cast<long long>(x) << 32) ^ (static_cast<uint32_t>(z)); };
    std::unordered_set<long long> visited;
    visited.insert(key(startX, startZ));
    static const int kDirs[4][2] = {{1,0},{-1,0},{0,1},{0,-1}};
    const int searchRadius = 20;
    bool found = false;
    size_t head = 0;
    while (head < queue.size() && visited.size() < 700) {
        const Cell cur = queue[head++];
        if (cur.first == goalX && cur.second == goalZ) { found = true; break; }
        const int currentFloor = highestSolidY(cur.first, cur.second);
        for (auto& d : kDirs) {
            const int nx = cur.first + d[0], nz = cur.second + d[1];
            if (std::abs(nx - startX) > searchRadius || std::abs(nz - startZ) > searchRadius) continue;
            if (visited.count(key(nx, nz))) continue;
            int fy = 0;
            if (!villagerCellWalkable(nx, nz, currentFloor, fy)) continue;
            visited.insert(key(nx, nz));
            previous[key(nx, nz)] = cur;
            queue.push_back({nx, nz});
        }
    }
    if (!found) return {};
    std::vector<Cell> reversed;
    reversed.push_back({goalX, goalZ});
    Cell cursor{goalX, goalZ};
    while (!(cursor.first == startX && cursor.second == startZ)) {
        const auto it = previous.find(key(cursor.first, cursor.second));
        if (it == previous.end()) break;
        cursor = it->second;
        if (!(cursor.first == startX && cursor.second == startZ)) reversed.push_back(cursor);
    }
    std::vector<std::array<float,3>> out;
    for (auto it = reversed.rbegin(); it != reversed.rend(); ++it) {
        const float fy = static_cast<float>(highestSolidY(it->first, it->second));
        out.push_back({it->first + 0.5f, fy + 1.0f, it->second + 0.5f});
    }
    return out;
}

std::optional<Coord> Engine::nearestBlockOfType(BlockId wanted, float px, float py, float pz) const {
    // Bounded scan around the villager (the Swift original scanned every
    // loaded block key; the engine keeps the search local and finite).
    const int cx = static_cast<int>(std::floor(px));
    const int cy = static_cast<int>(std::floor(py));
    const int cz = static_cast<int>(std::floor(pz));
    std::optional<Coord> best;
    float bestD = 1e30f;
    for (int dx = -24; dx <= 24; ++dx)
        for (int dy = -4; dy <= 4; ++dy)
            for (int dz = -24; dz <= 24; ++dz) {
                const int x = cx + dx, y = cy + dy, z = cz + dz;
                if (storedBlockAt(x, y, z) != wanted && blockAt(x, y, z) != wanted) continue;
                // storedBlockAt may be Air while blockAt falls back to terrain;
                // only accept a real stored block (beds/stations are placed blocks).
                if (storedBlockAt(x, y, z) != wanted) continue;
                const float d = dist3d(x + 0.5f, y + 1.0f, z + 0.5f, px, py, pz);
                if (d < bestD) { bestD = d; best = Coord{x, y, z}; }
            }
    return best;
}

MobKind Engine::professionBlockToKindHint() { return MobKind::Villager; }

std::optional<Coord> Engine::scanForTreasure(float px, float py, float pz) const {
    const int ox = static_cast<int>(std::floor(px));
    const int oy = static_cast<int>(std::floor(py));
    const int oz = static_cast<int>(std::floor(pz));
    std::optional<Coord> best;
    float bestD = 128.0f;
    // Chests are sparse placed blocks; scan plausible bounds instead of the
    // whole world map (the engine only stores placed/generated blocks).
    for (const auto& kv : blocks_) {
        if (kv.second != BlockId::Chest) continue;
        const Coord& c = kv.first;
        const float dx = static_cast<float>(c.x - ox);
        const float dy = static_cast<float>(c.y - oy);
        const float dz = static_cast<float>(c.z - oz);
        const float d = std::sqrt(dx*dx + dy*dy + dz*dz);
        if (d <= 128.0f && d < bestD) { bestD = d; best = c; }
    }
    return best;
}

// ---------------------------------------------------------------------------
// Tools / gear / mining / XP (pure tables+formulas).
// ---------------------------------------------------------------------------
double toolSpeedBonus(ToolKind tool, BlockId block) {
    switch (tool) {
        case ToolKind::Pickaxe:
            return inSet(block, {BlockId::Stone, BlockId::Cobblestone, BlockId::MossyCobble,
                                 BlockId::StoneBricks, BlockId::Bedrock, BlockId::CoalOre,
                                 BlockId::IronOre, BlockId::GoldOre, BlockId::DiamondOre,
                                 BlockId::EmeraldOre, BlockId::RedstoneOre, BlockId::QuartzOre,
                                 BlockId::Furnace, BlockId::Obsidian, BlockId::EndStone,
                                 BlockId::Netherrack, BlockId::Sandstone, BlockId::Amethyst}) ? 3.0 : 0.55;
        case ToolKind::Axe:
            return inSet(block, {BlockId::Wood, BlockId::SpruceLog, BlockId::BirchLog, BlockId::Planks,
                                 BlockId::SprucePlanks, BlockId::BirchPlanks, BlockId::CraftingTable,
                                 BlockId::Bookshelf, BlockId::Chest, BlockId::Door}) ? 3.0 : 0.65;
        case ToolKind::Shovel:
            return inSet(block, {BlockId::Dirt, BlockId::Grass, BlockId::SnowGrass, BlockId::Snow,
                                 BlockId::Sand, BlockId::Clay, BlockId::SoulSand}) ? 3.0 : 0.65;
        case ToolKind::Sword:
            return inSet(block, {BlockId::Leaves, BlockId::Wool, BlockId::Crop}) ? 1.8 : 0.35;
        case ToolKind::FishingRod:
            return 0.2;
    }
    return 0.55;
}
int toolAttackDamage(ToolKind tool) {
    switch (tool) {
        case ToolKind::Sword: return 6;
        case ToolKind::Axe: return 5;
        case ToolKind::Pickaxe: return 3;
        case ToolKind::Shovel: return 2;
        case ToolKind::FishingRod: return 1;
    }
    return 1;
}
int gearMaxDurability(GearTier tier) {
    switch (tier) {
        case GearTier::Wood: return 60;
        case GearTier::Iron: return 180;
        case GearTier::Diamond: return 420;
    }
    return 60;
}
int gearAttackDamage(GearTier tier) {
    switch (tier) {
        case GearTier::Wood: return 4;
        case GearTier::Iron: return 7;
        case GearTier::Diamond: return 11;
    }
    return 4;
}
int gearArmorPoints(GearTier tier) {
    switch (tier) {
        case GearTier::Wood: return 0;
        case GearTier::Iron: return 1;
        case GearTier::Diamond: return 2;
    }
    return 0;
}
double miningPower(BlockId block, ToolKind tool, GearTier tier, int toolDurability,
                   int efficiencyLevel, bool hasHaste, bool underwater,
                   bool miningFatigue, bool creative) {
    if (creative) return kInf;
    const double condition = toolDurability > 0 ? 1.0 : 0.18;
    double tierMultiplier = 1.0;
    if (tier == GearTier::Iron) tierMultiplier = 1.8;
    else if (tier == GearTier::Diamond) tierMultiplier = 2.8;
    const double efficiency = 1.0 + efficiencyLevel * 0.22;
    const double haste = hasHaste ? 1.65 : 1.0;
    const double water = underwater ? 0.45 : 1.0;
    const double fatigue = miningFatigue ? 0.28 : 1.0;
    return (tierMultiplier * toolSpeedBonus(tool, block) * condition * efficiency *
            haste * water * fatigue) / std::max(0.35, miningHardness(block));
}
int totalXPRequired(int level) {
    if (level <= 0) return 0;
    int total = 0;
    for (int l = 0; l < level; ++l) total += 7 + l * 3;
    return total;
}
int enchantmentCost(int baseCost, int currentLevel) {
    return baseCost * (currentLevel + 1);
}
bool canAffordAll(const std::vector<std::pair<BlockId, int>>& cost,
                  const std::function<int(BlockId)>& countOf) {
    for (const auto& kv : cost)
        if (countOf(kv.first) < kv.second) return false;
    return true;
}

// ---------------------------------------------------------------------------
// Chunk scheduler.
// ---------------------------------------------------------------------------
void ChunkScheduler::retarget(int playerChunkX, int playerChunkZ, int radius,
                              const std::set<ChunkCoord>& alreadyLoaded) {
    queue_.clear();
    queued_.clear();
    ++generation_;
    for (int dx = -radius; dx <= radius; ++dx)
        for (int dz = -radius; dz <= radius; ++dz) {
            const ChunkCoord c{playerChunkX + dx, playerChunkZ + dz};
            if (alreadyLoaded.count(c)) continue;
            const float d = static_cast<float>(dx * dx + dz * dz);
            queue_.push_back(Job{c.cx, c.cz, d});
            queued_.insert(c);
        }
    std::sort(queue_.begin(), queue_.end(), [](const Job& a, const Job& b) {
        if (a.distSq != b.distSq) return a.distSq < b.distSq;
        if (a.cx != b.cx) return a.cx < b.cx;
        return a.cz < b.cz;
    });
}

std::vector<ChunkScheduler::Job> ChunkScheduler::takeJobs(int maxJobs) {
    std::vector<Job> out;
    const int n = std::min<int>(maxJobs, static_cast<int>(queue_.size()));
    for (int i = 0; i < n; ++i) {
        out.push_back(queue_[0]);
        queued_.erase(ChunkCoord{queue_[0].cx, queue_[0].cz});
        queue_.erase(queue_.begin());
    }
    return out;
}

}  // namespace minerva
