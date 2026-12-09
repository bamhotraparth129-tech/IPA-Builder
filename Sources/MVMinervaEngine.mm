#import "MVMinervaEngine.h"
#include "VoxelEngine.hpp"
#include <mutex>

@implementation MVMinervaEngine {
    minerva::VoxelEngine _engine;
    std::mutex _mutex;
}

- (NSInteger)generateTestChunkAndReturnVisibleFaceCountAtX:(NSInteger)x z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    auto chunk = _engine.generateFlatTestChunk((int)x, (int)z);
    auto mesh = _engine.buildVisibleFaceMesh(chunk);
    return (NSInteger)(mesh.indices.size() / 6);
}

- (NSString *)engineVersion {
    return @"Minerva C++ engine 0.2";
}

- (void)configureWithChunkSize:(NSInteger)chunkSize
                   worldHeight:(NSInteger)worldHeight
                   dimensionId:(NSInteger)dimensionId {
    std::lock_guard<std::mutex> lock(_mutex);
    minerva::EngineConfig cfg = _engine.config();
    cfg.chunkSize = (int)chunkSize;
    cfg.worldHeight = (int)worldHeight;
    cfg.dimensionId = (int)dimensionId;
    _engine.setConfig(cfg);
}

- (void)clearWorld {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.clearWorld();
}

- (void)ensureChunkLoadedAtX:(NSInteger)cx z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.ensureChunkLoaded((int)cx, (int)cz);
}

- (void)unloadChunkAtX:(NSInteger)cx z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.unloadChunk((int)cx, (int)cz);
}

- (NSInteger)blockIdAtWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    return (NSInteger)_engine.getBlock((int)x, (int)y, (int)z);
}

- (BOOL)setBlockId:(NSInteger)blockId atWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    return _engine.setBlock((int)x, (int)y, (int)z, (uint16_t)blockId) ? YES : NO;
}

- (BOOL)removeBlockAtWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    return _engine.removeBlock((int)x, (int)y, (int)z) ? YES : NO;
}

- (NSInteger)highestSolidYAtWorldX:(NSInteger)x z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    return (NSInteger)_engine.highestSolidY((int)x, (int)z);
}

- (BOOL)isCollidingBoxMinX:(float)minX minY:(float)minY minZ:(float)minZ
                      maxX:(float)maxX maxY:(float)maxY maxZ:(float)maxZ {
    std::lock_guard<std::mutex> lock(_mutex);
    return _engine.isCollidingBox(minX, minY, minZ, maxX, maxY, maxZ) ? YES : NO;
}

- (void)stepSimulationWithDelta:(float)dt {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.stepSimulation(dt);
}

- (NSInteger)visibleFaceCountForLoadedChunkAtX:(NSInteger)cx z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    auto mesh = _engine.buildLoadedChunkMesh((int)cx, (int)cz);
    return (NSInteger)(mesh.indices.size() / 6);
}

@end
