#include "VoxelEngine.hpp"
#include <algorithm>
#include <cmath>

namespace minerva {

namespace {
inline size_t indexOf(int x, int y, int z) {
    return static_cast<size_t>((y * Chunk::SizeZ + z) * Chunk::SizeX + x);
}

inline int floorDiv(int a, int b) {
    int q = a / b;
    int r = a % b;
    if (r != 0 && ((r < 0) != (b < 0))) --q;
    return q;
}

inline int floorMod(int a, int b) {
    int m = a % b;
    if (m < 0) m += (b < 0 ? -b : b);
    return m;
}
} // namespace

Chunk::Chunk() : blocks(static_cast<size_t>(SizeX * SizeY * SizeZ)) {}

Chunk::Chunk(int x, int z)
    : cx(x), cz(z), blocks(static_cast<size_t>(SizeX * SizeY * SizeZ)) {}

Block Chunk::get(int x, int y, int z) const {
    if (x < 0 || x >= SizeX || y < 0 || y >= SizeY || z < 0 || z >= SizeZ) return {};
    return blocks[indexOf(x, y, z)];
}

void Chunk::set(int x, int y, int z, uint16_t id) {
    if (x < 0 || x >= SizeX || y < 0 || y >= SizeY || z < 0 || z >= SizeZ) return;
    blocks[indexOf(x, y, z)] = VoxelEngine::makeBlockForId(id);
}

VoxelEngine::VoxelEngine() : config_{} {}

VoxelEngine::VoxelEngine(const EngineConfig& cfg) : config_(cfg) {}

void VoxelEngine::setConfig(const EngineConfig& cfg) {
    config_ = cfg;
}

// Matches starter Blocks.json IDs (0=air, 1=grass, 2=dirt, 3=stone, 4=water)
// plus extended IDs for sand/gravel/wood/planks/bedrock.
Block VoxelEngine::makeBlockForId(uint16_t id) {
    Block b;
    b.id = id;
    switch (id) {
        case 0: // air
            b.solid = false;
            b.transparent = true;
            b.obeysGravity = false;
            break;
        case 4: // water
            b.solid = false;
            b.transparent = true;
            b.obeysGravity = false;
            break;
        case 5: // sand (falling)
            b.solid = true;
            b.transparent = false;
            b.obeysGravity = true;
            break;
        case 1: // grass
        case 2: // dirt
        case 3: // stone
        case 6: // bedrock
        case 7: // wood
        case 8: // planks
        default:
            b.solid = id != 0;
            b.transparent = (id == 0);
            b.obeysGravity = false;
            break;
    }
    return b;
}

ChunkCoord VoxelEngine::chunkForWorld(int wx, int wz) {
    return ChunkCoord{floorDiv(wx, Chunk::SizeX), floorDiv(wz, Chunk::SizeZ)};
}

int VoxelEngine::terrainHeightAt(int wx, int wz) const {
    const float fx = static_cast<float>(wx);
    const float fz = static_cast<float>(wz);
    const float wave = std::sin(fx * 0.14f) * std::cos(fz * 0.14f) * 3.0f
                     + std::sin((fx + fz) * 0.06f) * 2.0f;
    const int h = static_cast<int>(std::lround(5.0f + wave));
    return std::max(2, std::min(Chunk::SizeY - 4, h));
}

uint16_t VoxelEngine::terrainBlockAt(int wx, int wy, int wz, int surfaceY) const {
    (void)wz;
    if (wy <= 0) return 6; // bedrock
    if (wy > surfaceY) {
        if (config_.dimensionId == 0 && wy <= 3) return 4; // ocean water
        return 0;
    }
    if (wy == surfaceY) {
        return (surfaceY <= 3 && config_.dimensionId == 0) ? 5 : 1; // sand near water, else grass
    }
    if (wy >= surfaceY - 2) return 2; // dirt
    return 3; // stone
}

Chunk VoxelEngine::generateChunk(int chunkX, int chunkZ) const {
    Chunk chunk(chunkX, chunkZ);
    const int baseX = chunkX * Chunk::SizeX;
    const int baseZ = chunkZ * Chunk::SizeZ;
    const int maxY = std::min(Chunk::SizeY, std::max(16, config_.worldHeight));

    for (int lx = 0; lx < Chunk::SizeX; ++lx) {
        for (int lz = 0; lz < Chunk::SizeZ; ++lz) {
            const int wx = baseX + lx;
            const int wz = baseZ + lz;
            const int surfaceY = terrainHeightAt(wx, wz);
            for (int y = 0; y < maxY; ++y) {
                uint16_t id = terrainBlockAt(wx, y, wz, surfaceY);
                auto it = modifiedBlocks_.find(BlockCoord{wx, y, wz});
                if (it != modifiedBlocks_.end()) {
                    id = it->second;
                }
                chunk.set(lx, y, lz, id);
            }
        }
    }
    return chunk;
}

Chunk VoxelEngine::generateFlatTestChunk(int chunkX, int chunkZ) const {
    Chunk chunk(chunkX, chunkZ);
    for (int x = 0; x < Chunk::SizeX; ++x) {
        for (int z = 0; z < Chunk::SizeZ; ++z) {
            chunk.set(x, 0, z, 3);
            chunk.set(x, 1, z, 2);
            chunk.set(x, 2, z, 1);
        }
    }
    return chunk;
}

void VoxelEngine::ensureChunkLoaded(int chunkX, int chunkZ) {
    ChunkCoord cc{chunkX, chunkZ};
    if (loadedChunks_.find(cc) != loadedChunks_.end()) return;
    loadedChunks_.emplace(cc, generateChunk(chunkX, chunkZ));
}

void VoxelEngine::unloadChunk(int chunkX, int chunkZ) {
    loadedChunks_.erase(ChunkCoord{chunkX, chunkZ});
}

void VoxelEngine::clearWorld() {
    loadedChunks_.clear();
    modifiedBlocks_.clear();
}

uint16_t VoxelEngine::getBlock(int worldX, int worldY, int worldZ) const {
    if (worldY < 0 || worldY >= Chunk::SizeY) return 0;
    auto modIt = modifiedBlocks_.find(BlockCoord{worldX, worldY, worldZ});
    if (modIt != modifiedBlocks_.end()) return modIt->second;

    const ChunkCoord cc = chunkForWorld(worldX, worldZ);
    auto chIt = loadedChunks_.find(cc);
    if (chIt == loadedChunks_.end()) return 0;

    const int lx = floorMod(worldX, Chunk::SizeX);
    const int lz = floorMod(worldZ, Chunk::SizeZ);
    return chIt->second.get(lx, worldY, lz).id;
}

bool VoxelEngine::setBlock(int worldX, int worldY, int worldZ, uint16_t blockId) {
    if (worldY < 0 || worldY >= Chunk::SizeY) return false;
    BlockCoord coord{worldX, worldY, worldZ};
    modifiedBlocks_[coord] = blockId;

    const ChunkCoord cc = chunkForWorld(worldX, worldZ);
    auto chIt = loadedChunks_.find(cc);
    if (chIt != loadedChunks_.end()) {
        chIt->second.set(floorMod(worldX, Chunk::SizeX), worldY, floorMod(worldZ, Chunk::SizeZ), blockId);
    }
    return true;
}

bool VoxelEngine::removeBlock(int worldX, int worldY, int worldZ) {
    if (worldY <= 0) return false; // protect bedrock floor
    return setBlock(worldX, worldY, worldZ, 0);
}

int VoxelEngine::highestSolidY(int worldX, int worldZ) const {
    for (int y = Chunk::SizeY - 1; y >= 0; --y) {
        const uint16_t id = getBlock(worldX, y, worldZ);
        const Block b = makeBlockForId(id);
        if (b.solid) return y;
    }
    return 1;
}

bool VoxelEngine::isCollidingBox(float minX, float minY, float minZ,
                                 float maxX, float maxY, float maxZ) const {
    const int x0 = static_cast<int>(std::floor(minX));
    const int x1 = static_cast<int>(std::floor(maxX));
    const int y0 = static_cast<int>(std::floor(minY));
    const int y1 = static_cast<int>(std::floor(maxY));
    const int z0 = static_cast<int>(std::floor(minZ));
    const int z1 = static_cast<int>(std::floor(maxZ));

    for (int x = x0; x <= x1; ++x) {
        for (int y = y0; y <= y1; ++y) {
            for (int z = z0; z <= z1; ++z) {
                if (makeBlockForId(getBlock(x, y, z)).solid) return true;
            }
        }
    }
    return false;
}

void VoxelEngine::stepSimulation(float dt) {
    (void)dt;
    // Step falling blocks in loaded chunks (bottom-up so stacks don't skip)
    for (auto& kv : loadedChunks_) {
        Chunk& chunk = kv.second;
        const int baseX = chunk.cx * Chunk::SizeX;
        const int baseZ = chunk.cz * Chunk::SizeZ;
        for (int y = 1; y < Chunk::SizeY; ++y) {
            for (int z = 0; z < Chunk::SizeZ; ++z) {
                for (int x = 0; x < Chunk::SizeX; ++x) {
                    const Block b = chunk.get(x, y, z);
                    if (!b.obeysGravity) continue;
                    const int wx = baseX + x;
                    const int wz = baseZ + z;
                    if (getBlock(wx, y - 1, wz) == 0) {
                        chunk.set(x, y, z, 0);
                        chunk.set(x, y - 1, z, b.id);
                        modifiedBlocks_[BlockCoord{wx, y, wz}] = 0;
                        modifiedBlocks_[BlockCoord{wx, y - 1, wz}] = b.id;
                    }
                }
            }
        }
    }
}

MeshData VoxelEngine::buildVisibleFaceMesh(const Chunk& chunk) const {
    MeshData mesh;
    const int dirs[6][3] = {
        {1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}
    };
    const float corners[6][4][3] = {
        {{1, 0, 0}, {1, 1, 0}, {1, 1, 1}, {1, 0, 1}},
        {{0, 0, 1}, {0, 1, 1}, {0, 1, 0}, {0, 0, 0}},
        {{0, 1, 1}, {1, 1, 1}, {1, 1, 0}, {0, 1, 0}},
        {{0, 0, 0}, {1, 0, 0}, {1, 0, 1}, {0, 0, 1}},
        {{1, 0, 1}, {1, 1, 1}, {0, 1, 1}, {0, 0, 1}},
        {{0, 0, 0}, {0, 1, 0}, {1, 1, 0}, {1, 0, 0}}
    };
    const float faceUVs[4][2] = {{0.f, 0.f}, {0.f, 1.f}, {1.f, 1.f}, {1.f, 0.f}};

    const int baseX = chunk.cx * Chunk::SizeX;
    const int baseZ = chunk.cz * Chunk::SizeZ;

    for (int y = 0; y < Chunk::SizeY; ++y) {
        for (int z = 0; z < Chunk::SizeZ; ++z) {
            for (int x = 0; x < Chunk::SizeX; ++x) {
                const Block b = chunk.get(x, y, z);
                if (b.id == 0) continue;

                for (int f = 0; f < 6; ++f) {
                    const int nx = x + dirs[f][0];
                    const int ny = y + dirs[f][1];
                    const int nz = z + dirs[f][2];

                    uint16_t neighborId = 0;
                    if (nx >= 0 && nx < Chunk::SizeX &&
                        ny >= 0 && ny < Chunk::SizeY &&
                        nz >= 0 && nz < Chunk::SizeZ) {
                        neighborId = chunk.get(nx, ny, nz).id;
                    } else if (ny >= 0 && ny < Chunk::SizeY) {
                        neighborId = getBlock(baseX + nx, ny, baseZ + nz);
                    }

                    const Block neighbor = makeBlockForId(neighborId);
                    // Emit face if neighbor is transparent and not the same non-solid fluid
                    if (!neighbor.transparent) continue;
                    if (b.id == 4 && neighborId == 4) continue;

                    const uint32_t base = static_cast<uint32_t>(mesh.positions.size() / 3);
                    for (int c = 0; c < 4; ++c) {
                        mesh.positions.insert(mesh.positions.end(), {
                            static_cast<float>(baseX + x) + corners[f][c][0],
                            static_cast<float>(y) + corners[f][c][1],
                            static_cast<float>(baseZ + z) + corners[f][c][2]
                        });
                        mesh.normals.insert(mesh.normals.end(), {
                            static_cast<float>(dirs[f][0]),
                            static_cast<float>(dirs[f][1]),
                            static_cast<float>(dirs[f][2])
                        });
                        mesh.uvs.insert(mesh.uvs.end(), {faceUVs[c][0], faceUVs[c][1]});
                    }
                    mesh.indices.insert(mesh.indices.end(), {
                        base, base + 1, base + 2, base, base + 2, base + 3
                    });
                    mesh.blockIds.push_back(b.id);
                }
            }
        }
    }
    return mesh;
}

MeshData VoxelEngine::buildLoadedChunkMesh(int chunkX, int chunkZ) const {
    auto it = loadedChunks_.find(ChunkCoord{chunkX, chunkZ});
    if (it == loadedChunks_.end()) {
        return buildVisibleFaceMesh(generateChunk(chunkX, chunkZ));
    }
    return buildVisibleFaceMesh(it->second);
}

} // namespace minerva
