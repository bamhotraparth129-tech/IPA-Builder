#pragma once
#include <cstdint>
#include <vector>
#include <unordered_map>
#include <string>
#include <cmath>

namespace minerva {

struct BlockCoord {
    int x{0};
    int y{0};
    int z{0};

    bool operator==(const BlockCoord& other) const noexcept {
        return x == other.x && y == other.y && z == other.z;
    }
};

struct BlockCoordHash {
    std::size_t operator()(const BlockCoord& c) const noexcept {
        const std::size_t h1 = std::hash<int>{}(c.x);
        const std::size_t h2 = std::hash<int>{}(c.y);
        const std::size_t h3 = std::hash<int>{}(c.z);
        return h1 ^ (h2 * 0x9e3779b9u + (h1 << 6) + (h1 >> 2)) ^ (h3 * 0x85ebca6bu);
    }
};

struct ChunkCoord {
    int cx{0};
    int cz{0};

    bool operator==(const ChunkCoord& other) const noexcept {
        return cx == other.cx && cz == other.cz;
    }
};

struct ChunkCoordHash {
    std::size_t operator()(const ChunkCoord& c) const noexcept {
        const std::size_t h1 = std::hash<int>{}(c.cx);
        const std::size_t h2 = std::hash<int>{}(c.cz);
        return h1 ^ (h2 + 0x9e3779b9u + (h1 << 6) + (h1 >> 2));
    }
};

struct Block {
    uint16_t id{0};
    bool solid{false};
    bool transparent{true};
    bool obeysGravity{false};
};

struct Chunk {
    static constexpr int SizeX = 16;
    static constexpr int SizeY = 64;
    static constexpr int SizeZ = 16;
    int cx{0};
    int cz{0};
    std::vector<Block> blocks;

    Chunk();
    Chunk(int x, int z);
    Block get(int x, int y, int z) const;
    void set(int x, int y, int z, uint16_t id);
};

struct MeshData {
    std::vector<float> positions;
    std::vector<float> normals;
    std::vector<float> uvs;
    std::vector<uint32_t> indices;
    std::vector<uint16_t> blockIds;
};

struct EngineConfig {
    int chunkSize{16};
    int worldHeight{64};
    int initialRenderDistance{2};
    int workerCount{2};
    int dimensionId{0}; // 0: overworld, 1: hell, 2: endgame
};

class VoxelEngine {
public:
    VoxelEngine();
    explicit VoxelEngine(const EngineConfig& cfg);

    void setConfig(const EngineConfig& cfg);
    EngineConfig config() const noexcept { return config_; }

    Chunk generateChunk(int chunkX, int chunkZ) const;
    Chunk generateFlatTestChunk(int chunkX, int chunkZ) const;

    void ensureChunkLoaded(int chunkX, int chunkZ);
    void unloadChunk(int chunkX, int chunkZ);
    void clearWorld();

    uint16_t getBlock(int worldX, int worldY, int worldZ) const;
    bool setBlock(int worldX, int worldY, int worldZ, uint16_t blockId);
    bool removeBlock(int worldX, int worldY, int worldZ);

    int highestSolidY(int worldX, int worldZ) const;
    bool isCollidingBox(float minX, float minY, float minZ,
                        float maxX, float maxY, float maxZ) const;

    // Deterministic world ticks (gravity blocks and water spread)
    void stepSimulation(float dt);

    MeshData buildVisibleFaceMesh(const Chunk& chunk) const;
    MeshData buildLoadedChunkMesh(int chunkX, int chunkZ) const;

    static Block makeBlockForId(uint16_t id);

private:
    EngineConfig config_;
    std::unordered_map<ChunkCoord, Chunk, ChunkCoordHash> loadedChunks_;
    std::unordered_map<BlockCoord, uint16_t, BlockCoordHash> modifiedBlocks_;

    uint16_t terrainBlockAt(int wx, int wy, int wz, int surfaceY) const;
    int terrainHeightAt(int wx, int wz) const;
    static ChunkCoord chunkForWorld(int wx, int wz);
};

} // namespace minerva
