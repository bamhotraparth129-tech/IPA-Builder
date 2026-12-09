#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN

@interface MVMinervaEngine : NSObject

- (NSInteger)generateTestChunkAndReturnVisibleFaceCountAtX:(NSInteger)x z:(NSInteger)z;
- (NSString *)engineVersion;

- (void)configureWithChunkSize:(NSInteger)chunkSize
                   worldHeight:(NSInteger)worldHeight
                   dimensionId:(NSInteger)dimensionId;
- (void)clearWorld;
- (void)ensureChunkLoadedAtX:(NSInteger)cx z:(NSInteger)cz;
- (void)unloadChunkAtX:(NSInteger)cx z:(NSInteger)cz;

- (NSInteger)blockIdAtWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z;
- (BOOL)setBlockId:(NSInteger)blockId atWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z;
- (BOOL)removeBlockAtWorldX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z;
- (NSInteger)highestSolidYAtWorldX:(NSInteger)x z:(NSInteger)z;

- (BOOL)isCollidingBoxMinX:(float)minX minY:(float)minY minZ:(float)minZ
                      maxX:(float)maxX maxY:(float)maxY maxZ:(float)maxZ;

- (void)stepSimulationWithDelta:(float)dt;
- (NSInteger)visibleFaceCountForLoadedChunkAtX:(NSInteger)cx z:(NSInteger)cz;

@end
NS_ASSUME_NONNULL_END
