#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Mesh for one chunk, grouped by (block id, face). Group dictionary key
/// is blockId*10 + face (0=side, 1=top, 2=bottom); each group dictionary
/// has NSData values under @"positions" / @"normals" / @"uvs" (Float32)
/// and @"indices" (UInt32).
@interface MVChunkMesh : NSObject
@property (nonatomic) NSInteger chunkX;
@property (nonatomic) NSInteger chunkZ;
@property (nonatomic, strong) NSDictionary<NSNumber *, NSDictionary<NSString *, NSData *> *> *groups;
@end

/// One 16x16x16 vertical chunk section mesh + 36-bit VisGraph face-portal mask.
@interface MVChunkSectionMesh : NSObject
@property (nonatomic) NSInteger chunkX;
@property (nonatomic) NSInteger sectionY;
@property (nonatomic) NSInteger chunkZ;
@property (nonatomic) uint64_t visMask;
@property (nonatomic, strong) NSDictionary<NSNumber *, NSDictionary<NSString *, NSData *> *> *groups;
@end

/// Objective-C++ bridge to the C++ mechanics core (VoxelEngine).
/// Thread-safe: every method locks the engine mutex. Chunk generation and
/// meshing are intended to be called from background queues; the returned
/// mesh/edits are plain Foundation objects that Swift installs on the main
/// thread. Dictionaries use short keys throughout:
///
///   edit  { @"x":N, @"y":N, @"z":N, @"t":@"Grass" }   (@"t" is @"" for air)
///   coord { @"x":N, @"y":N, @"z":N }
@interface MVMinervaEngine : NSObject

- (NSString *)engineVersion NS_SWIFT_NAME(engineVersion());

/// Legacy scaffold smoke test (kept so the original bridge call still works).
- (NSInteger)generateTestChunkAndReturnVisibleFaceCountAtX:(NSInteger)x z:(NSInteger)z NS_SWIFT_NAME(generateTestChunkAndReturnVisibleFaceCount(atX:z:));

/// dimension: 0=Overworld, 1=Hell, 2=Endgame. edits restore a saved world.
- (void)resetWorldForDimension:(NSInteger)dimension seedWorldEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits NS_SWIFT_NAME(resetWorld(forDimension:seedWorldEdits:));

/// Seeded reset: seed 0 = legacy terrain; any other seed yields its own
/// biome/height/ore/structure layout, stable across reloads of that world.
- (void)resetWorldForDimension:(NSInteger)dimension seed:(uint64_t)seed seedWorldEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits NS_SWIFT_NAME(resetWorld(forDimension:seed:seedWorldEdits:));

/// Deterministic generated edits for a chunk (does NOT apply them).
- (NSArray<NSDictionary<NSString *, id> *> *)generatedEditsForChunkX:(NSInteger)cx z:(NSInteger)cz dimension:(NSInteger)dimension NS_SWIFT_NAME(generatedEdits(forChunkX:z:dimension:));

/// Apply generated edits to the engine world (player-modified cells win).
- (void)applyGeneratedEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits NS_SWIFT_NAME(applyGeneratedEdits(_:));

/// Face-culled, per-block-group mesh for a chunk whose edits are applied.
- (MVChunkMesh *)meshForChunkX:(NSInteger)cx z:(NSInteger)cz NS_SWIFT_NAME(mesh(forChunkX:z:));

/// 16x16x16 vertical section meshes with precomputed face-to-face VisGraph connectivity.
- (NSArray<MVChunkSectionMesh *> *)sectionMeshesForChunkX:(NSInteger)cx z:(NSInteger)cz NS_SWIFT_NAME(sectionMeshes(forChunkX:z:));

/// Recompute the 36-bit VisGraph connectivity mask for one section after an edit.
- (uint64_t)sectionVisMaskForChunkX:(NSInteger)cx sectionY:(NSInteger)sy z:(NSInteger)cz NS_SWIFT_NAME(sectionVisMask(forChunkX:sectionY:z:));

/// Flood-fill cave culling + 3D camera frustum culling over loaded sections.
/// sectionEntries: array of @{ @"cx": N, @"sy": N, @"cz": N, @"vis": uint64_t }.
/// Returns array of visible @"cx,sy,cz" keys.
- (NSArray<NSString *> *)visibleSectionKeysFromEyeX:(float)eyeX y:(float)eyeY z:(float)eyeZ
                                               fwdX:(float)fwdX fwdY:(float)fwdY fwdZ:(float)fwdZ
                                         cosHalfFov:(float)cosHalfFov viewDistance:(float)viewDistance
                                           sections:(NSArray<NSDictionary<NSString *, NSNumber *> *> *)sectionEntries
    NS_SWIFT_NAME(visibleSectionKeys(fromEyeX:y:z:fwdX:fwdY:fwdZ:cosHalfFov:viewDistance:sections:));

/// Record a player/sim edit in the engine world. typeName @"" removes.
- (void)applyLocalEditX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z typeName:(NSString *)typeName NS_SWIFT_NAME(applyLocalEdit(x:y:z:typeName:));

- (NSInteger)blockIdForName:(NSString *)name NS_SWIFT_NAME(blockId(forName:));
- (NSString *)blockNameAtX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z NS_SWIFT_NAME(blockName(atX:y:z:));
- (NSString *)nameForBlockId:(NSInteger)blockId NS_SWIFT_NAME(name(forBlockId:));
- (NSInteger)highestSolidYAtX:(NSInteger)x z:(NSInteger)z NS_SWIFT_NAME(highestSolidY(atX:z:));
- (NSDictionary<NSString *, NSNumber *> *)safeSpawnFromX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z hasCustom:(BOOL)hasCustom NS_SWIFT_NAME(safeSpawn(fromX:y:z:hasCustom:));

/// Mining power (Swift's old miningPower formula, now in C++).
- (double)miningPowerForBlockName:(NSString *)name tool:(NSInteger)tool tier:(NSInteger)tier
                   toolDurability:(NSInteger)toolDurability efficiency:(NSInteger)efficiency
                          hasHaste:(BOOL)hasHaste underwater:(BOOL)underwater
                           fatigue:(BOOL)fatigue creative:(BOOL)creative
    NS_SWIFT_NAME(miningPower(forBlockName:tool:tier:toolDurability:efficiency:hasHaste:underwater:fatigue:creative:));

- (NSInteger)totalXPRequiredForLevel:(NSInteger)level NS_SWIFT_NAME(totalXPRequired(forLevel:));
- (NSInteger)enchantmentCostForBase:(NSInteger)base level:(NSInteger)level NS_SWIFT_NAME(enchantmentCost(forBase:level:));

/// Player physics. state: {x,y,vy,hasFall,fallY,yaw,moveX,moveY,dt,creative,
/// sprint,stamina,hunger,speedPotion,dolphinNear,jumpVel}
/// Returns the same keys updated, plus headSubmerged/inWater/fallDamage/magma/onGround.
- (NSDictionary<NSString *, id> *)stepPlayerWithState:(NSDictionary<NSString *, id> *)state
                                             openDoors:(NSArray<NSDictionary<NSString *, id> *> *)openDoors
    NS_SWIFT_NAME(stepPlayer(with:openDoors:));

/// Boat physics. state: {x,y,z,yaw,speed,steer,forward,dt,time}
- (NSDictionary<NSString *, id> *)stepBoatWithState:(NSDictionary<NSString *, id> *)state NS_SWIFT_NAME(stepBoat(with:));

/// Survival timers. state/input are merged dictionaries; returns updated
/// state plus @"damage" (NSNumber) and @"reason".
- (NSDictionary<NSString *, id> *)tickSurvivalWithState:(NSDictionary<NSString *, id> *)state
                                                  input:(NSDictionary<NSString *, id> *)input
    NS_SWIFT_NAME(tickSurvival(with:input:));

/// Furnace tick. Returns {consumedCoal:BOOL, smelted:N, burn, progress, queued}.
- (NSDictionary<NSString *, id> *)tickFurnaceQueued:(NSInteger)queued burn:(double)burn
                                          progress:(double)progress coalAvailable:(BOOL)coalAvailable
                                                dt:(double)dt
    NS_SWIFT_NAME(tickFurnace(queued:burn:progress:coalAvailable:dt:));

/// Budgeted block ticks. Each applies its edits to the engine world AND
/// returns them so Swift can mirror them into block nodes. Bounded work:
/// no full-world scans on either thread.
- (NSArray<NSDictionary<NSString *, id> *> *)stepFallingBlocks NS_SWIFT_NAME(stepFallingBlocks());
- (NSArray<NSDictionary<NSString *, id> *> *)stepFlowingWater NS_SWIFT_NAME(stepFlowingWater());

/// Crop growth. Returns [{x,y,z,stage,hydrated}].
- (NSArray<NSDictionary<NSString *, id> *> *)stepCropGrowthRain:(BOOL)rain snowstorm:(BOOL)snow overworld:(BOOL)overworld NS_SWIFT_NAME(stepCropGrowth(rain:snowstorm:overworld:));

/// Redstone power set from source coords ([{x,y,z}]).
- (NSArray<NSDictionary<NSString *, id> *> *)poweredCoordsFromSources:(NSArray<NSDictionary<NSString *, id> *> *)sources NS_SWIFT_NAME(poweredCoords(fromSources:));

/// Currently pressed pressure plates for player pos [x,y,z] and mob positions [[x,y,z]...].
- (NSArray<NSDictionary<NSString *, id> *> *)pressedPlatesForPlayer:(NSArray<NSNumber *> *)player
                                                                mobs:(NSArray<NSArray<NSNumber *> *> *)mobs
    NS_SWIFT_NAME(pressedPlates(forPlayer:mobs:));

/// Villager BFS path as [{x,y,z}...] waypoints.
- (NSArray<NSDictionary<NSString *, id> *> *)villagerPathFromX:(double)sx y:(double)sy z:(double)sz
                                                            toX:(double)tx y:(double)ty z:(double)tz
    NS_SWIFT_NAME(villagerPath(fromX:y:z:toX:y:z:));

/// Mob decisions. mobs: array of state dicts (kind name under @"kind", plus
/// x,y,z,yaw,hp,wander,cooldown,vy,kbx,kbz,tamed,sitting,guarding,guardMoving,
/// baby,elder,age,petRegen,love,breed,raidCD,fuse,primed,phase,phaseTimer,
/// healTimer,sleeping,hasGuard,gx,gy,gz,hasHome,hx,hy,hz,hasWork,wx,wy,wz,idHash).
/// context: {px,py,pz,pyaw,night,dolphinGuide,hasTreasure,tx,tz,time,crystal}
/// Returns @{ @"mobs": [...updated...], @"events": [...], @"fatigue": BOOL }.
/// Events: {type:@"arrow"|"damageMob"|"explode"|"damagePlayer"|"heal"|"teleport",
///          mob, other, damage, fiery, fx,fy,fz, tx,ty,tz}
- (NSDictionary<NSString *, id> *)mobStepWithMobs:(NSArray<NSDictionary<NSString *, id> *> *)mobs
                                               dt:(double)dt
                                          context:(NSDictionary<NSString *, id> *)context
    NS_SWIFT_NAME(mobStep(withMobs:dt:context:));

/// Arrow integration step. state {x,y,z,vx,vy,vz,life}; returns updated state
/// plus hitSolid/hitPlayer/expired.
- (NSDictionary<NSString *, id> *)stepArrowWithState:(NSDictionary<NSString *, id> *)state
                                              player:(NSArray<NSNumber *> *)player dt:(double)dt
    NS_SWIFT_NAME(stepArrow(with:player:dt:));

/// Nearest chest within 128 blocks: {found:BOOL, x, y, z, dist}.
- (NSDictionary<NSString *, id> *)scanTreasureNearX:(double)x y:(double)y z:(double)z NS_SWIFT_NAME(scanTreasureNear(x:y:z:));

/// Leaf-decay cells around a broken block (ported rule).
- (NSArray<NSDictionary<NSString *, id> *> *)decayedLeavesAroundX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z NS_SWIFT_NAME(decayedLeavesAround(x:y:z:));

/// Nearest stored block of a type near a position: {found, x, y, z}.
- (NSDictionary<NSString *, id> *)nearestBlockOfTypeName:(NSString *)name x:(double)x y:(double)y z:(double)z NS_SWIFT_NAME(nearestBlockOfTypeName(_:x:y:z:));

/// Side-effects queued during generation.
- (NSArray<NSDictionary<NSString *, id> *> *)drainPendingMobSpawns NS_SWIFT_NAME(drainPendingMobSpawns());
- (NSArray<NSDictionary<NSString *, id> *> *)drainPendingChestLoot NS_SWIFT_NAME(drainPendingChestLoot());
- (NSArray<NSDictionary<NSString *, id> *> *)drainGeneratedCropStages NS_SWIFT_NAME(drainGeneratedCropStages());

@end

NS_ASSUME_NONNULL_END
