#import "MVMinervaEngine.h"

#include <cmath>
#include <mutex>
#include <set>
#include <string>
#include <vector>

#include "VoxelEngine.hpp"

using namespace minerva;

@implementation MVChunkMesh
@end

@implementation MVChunkSectionMesh
@end

namespace {

NSNumber* Num(double v) { return [NSNumber numberWithDouble:v]; }
NSNumber* NumI(long long v) { return [NSNumber numberWithLongLong:v]; }

double Dbl(NSDictionary* d, const char* key, double fallback = 0) {
    id v = d[@(key)];
    return [v isKindOfClass:[NSNumber class]] ? [v doubleValue] : fallback;
}
long long Int(NSDictionary* d, const char* key, long long fallback = 0) {
    id v = d[@(key)];
    return [v isKindOfClass:[NSNumber class]] ? [v longLongValue] : fallback;
}
BOOL Bool(NSDictionary* d, const char* key) {
    id v = d[@(key)];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : NO;
}
NSString* Str(NSDictionary* d, const char* key) {
    id v = d[@(key)];
    return [v isKindOfClass:[NSString class]] ? v : @"";
}
Coord CoordOf(NSDictionary* d) {
    return Coord{static_cast<int>(Int(d, "x")), static_cast<int>(Int(d, "y")),
                 static_cast<int>(Int(d, "z"))};
}
NSDictionary* EditDict(const Edit& e) {
    return @{@"x": NumI(e.x), @"y": NumI(e.y), @"z": NumI(e.z),
             @"t": [NSString stringWithUTF8String:blockName(e.id)]};
}
NSArray<NSDictionary<NSString *, id> *>* EditArray(const std::vector<Edit>& edits) {
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:edits.size()];
    for (const Edit& e : edits) [out addObject:EditDict(e)];
    return out;
}
std::vector<Edit> EditsOf(NSArray<NSDictionary<NSString *, id> *>* arr) {
    std::vector<Edit> out;
    out.reserve(arr.count);
    for (NSDictionary* d : arr) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        out.push_back(Edit{static_cast<int>(Int(d, "x")), static_cast<int>(Int(d, "y")),
                           static_cast<int>(Int(d, "z")),
                           blockIdFromName([Str(d, "t") UTF8String] ?: "")});
    }
    return out;
}
NSData* DataOf(const std::vector<float>& v) {
    return [NSData dataWithBytes:v.data() length:v.size() * sizeof(float)];
}
NSData* DataOfU32(const std::vector<uint32_t>& v) {
    return [NSData dataWithBytes:v.data() length:v.size() * sizeof(uint32_t)];
}
Dimension DimensionOf(NSInteger v) {
    return v == 1 ? Dimension::Hell : (v == 2 ? Dimension::Endgame : Dimension::Overworld);
}
MobKind KindOf(NSString* name) { return mobKindFromName(name.UTF8String ?: ""); }

NSDictionary* MobDict(const MobState& m) {
    return @{
        @"kind": [NSString stringWithUTF8String:mobKindName(m.kind)],
        @"x": Num(m.x), @"y": Num(m.y), @"z": Num(m.z), @"yaw": Num(m.yaw),
        @"hp": NumI(m.hp), @"wander": Num(m.wanderTimer), @"cooldown": Num(m.attackCooldown),
        @"vy": Num(m.velocityY), @"kbx": Num(m.knockbackX), @"kbz": Num(m.knockbackZ),
        @"tamed": Num(m.isTamed ? 1 : 0), @"sitting": Num(m.isSitting ? 1 : 0),
        @"guarding": Num(m.isGuarding ? 1 : 0), @"guardMoving": Num(m.petGuardMoving ? 1 : 0),
        @"baby": Num(m.isBaby ? 1 : 0), @"elder": Num(m.isElderGuardian ? 1 : 0),
        @"age": Num(m.ageTimer), @"petRegen": Num(m.petRegenTimer),
        @"love": Num(m.loveTimer), @"breed": Num(m.breedCooldown),
        @"raidCD": Num(m.raidDamageCooldown), @"fuse": Num(m.creeperFuseRemaining),
        @"primed": Num(m.creeperPrimed ? 1 : 0), @"phase": NumI(m.dragonPhase),
        @"phaseTimer": Num(m.dragonPhaseTimer), @"healTimer": Num(m.dragonHealTimer),
        @"sleeping": Num(m.isSleeping ? 1 : 0),
        @"hasGuard": Num(m.hasGuard ? 1 : 0), @"gx": Num(m.guardX), @"gy": Num(m.guardY), @"gz": Num(m.guardZ),
        @"hasHome": Num(m.hasHome ? 1 : 0), @"hx": Num(m.homeX), @"hy": Num(m.homeY), @"hz": Num(m.homeZ),
        @"hasWork": Num(m.hasWork ? 1 : 0), @"wx": Num(m.workX), @"wy": Num(m.workY), @"wz": Num(m.workZ),
        @"idHash": NumI(m.idHash),
    };
}
MobState MobOf(NSDictionary* d) {
    MobState m;
    m.kind = KindOf(Str(d, "kind"));
    m.x = Dbl(d, "x"); m.y = Dbl(d, "y"); m.z = Dbl(d, "z"); m.yaw = Dbl(d, "yaw");
    m.hp = static_cast<int>(Int(d, "hp", 10));
    m.wanderTimer = Dbl(d, "wander", 1); m.attackCooldown = Dbl(d, "cooldown", 1.5);
    m.velocityY = Dbl(d, "vy"); m.knockbackX = Dbl(d, "kbx"); m.knockbackZ = Dbl(d, "kbz");
    m.isTamed = Bool(d, "tamed"); m.isSitting = Bool(d, "sitting");
    m.isGuarding = Bool(d, "guarding"); m.petGuardMoving = Bool(d, "guardMoving");
    m.isBaby = Bool(d, "baby"); m.isElderGuardian = Bool(d, "elder");
    m.ageTimer = Dbl(d, "age"); m.petRegenTimer = Dbl(d, "petRegen");
    m.loveTimer = Dbl(d, "love"); m.breedCooldown = Dbl(d, "breed");
    m.raidDamageCooldown = Dbl(d, "raidCD"); m.creeperFuseRemaining = Dbl(d, "fuse", 1.45);
    m.creeperPrimed = Bool(d, "primed"); m.dragonPhase = static_cast<int>(Int(d, "phase"));
    m.dragonPhaseTimer = Dbl(d, "phaseTimer", 4); m.dragonHealTimer = Dbl(d, "healTimer");
    m.isSleeping = Bool(d, "sleeping");
    m.hasGuard = Bool(d, "hasGuard"); m.guardX = Dbl(d, "gx"); m.guardY = Dbl(d, "gy"); m.guardZ = Dbl(d, "gz");
    m.hasHome = Bool(d, "hasHome"); m.homeX = Dbl(d, "hx"); m.homeY = Dbl(d, "hy"); m.homeZ = Dbl(d, "hz");
    m.hasWork = Bool(d, "hasWork"); m.workX = Dbl(d, "wx"); m.workY = Dbl(d, "wy"); m.workZ = Dbl(d, "wz");
    m.idHash = static_cast<uint32_t>(Int(d, "idHash"));
    return m;
}
NSString* EventTypeName(MobEvent::Type t) {
    switch (t) {
        case MobEvent::Arrow: return @"arrow";
        case MobEvent::DamageMob: return @"damageMob";
        case MobEvent::ExplodeCreeper: return @"explode";
        case MobEvent::DamagePlayer: return @"damagePlayer";
        case MobEvent::HealMob: return @"heal";
        case MobEvent::TeleportToPlayer: return @"teleport";
    }
    return @"arrow";
}

}  // namespace

@implementation MVMinervaEngine {
    Engine _engine;
    std::mutex _mutex;
    uint64_t _rngState;  // seeded in -init ("MINERVA")
}

- (instancetype)init {
    self = [super init];
    if (self) { _rngState = 0x4D494E45525641ull; }
    return self;
}

- (NSString *)engineVersion {
    return @"Minerva C++ engine 1.0 (mechanics core in VoxelEngine.cpp)";
}

- (NSInteger)generateTestChunkAndReturnVisibleFaceCountAtX:(NSInteger)x z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    auto edits = _engine.generateTestChunkEdits(static_cast<int>(x), static_cast<int>(z));
    Engine scratch;
    scratch.reset(Dimension::Overworld);
    scratch.applyEdits(edits, false);
    auto mesh = scratch.buildChunkMesh(static_cast<int>(x), static_cast<int>(z));
    return static_cast<NSInteger>(mesh.faceCount());
}

- (void)resetWorldForDimension:(NSInteger)dimension seedWorldEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.reset(DimensionOf(dimension));
    if (edits.count) _engine.seedSavedEdits(EditsOf(edits));
}

- (void)resetWorldForDimension:(NSInteger)dimension seed:(uint64_t)seed seedWorldEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.reset(DimensionOf(dimension), seed);
    if (edits.count) _engine.seedSavedEdits(EditsOf(edits));
}

- (NSArray<NSDictionary<NSString *, id> *> *)generatedEditsForChunkX:(NSInteger)cx z:(NSInteger)cz dimension:(NSInteger)dimension {
    std::lock_guard<std::mutex> lock(_mutex);
    auto edits = _engine.generateChunkEdits(static_cast<int>(cx), static_cast<int>(cz), DimensionOf(dimension));
    return EditArray(edits);
}

- (void)applyGeneratedEdits:(NSArray<NSDictionary<NSString *, id> *> *)edits {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.applyEdits(EditsOf(edits), false);
}

- (MVChunkMesh *)meshForChunkX:(NSInteger)cx z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    auto mesh = _engine.buildChunkMesh(static_cast<int>(cx), static_cast<int>(cz));
    MVChunkMesh* out = [[MVChunkMesh alloc] init];
    out.chunkX = cx;
    out.chunkZ = cz;
    NSMutableDictionary* groups = [NSMutableDictionary dictionaryWithCapacity:mesh.groups.size()];
    for (const MeshGroup& g : mesh.groups) {
        groups[NumI(static_cast<long long>(g.block) * 10 + g.face)] = @{
            @"positions": DataOf(g.positions),
            @"normals": DataOf(g.normals),
            @"uvs": DataOf(g.uvs),
            @"indices": DataOfU32(g.indices),
        };
    }
    out.groups = groups;
    return out;
}

- (NSArray<MVChunkSectionMesh *> *)sectionMeshesForChunkX:(NSInteger)cx z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    auto sections = _engine.buildChunkSectionMeshes(static_cast<int>(cx), static_cast<int>(cz));
    NSMutableArray<MVChunkSectionMesh *>* out = [NSMutableArray arrayWithCapacity:sections.size()];
    for (const ChunkSectionMesh& s : sections) {
        MVChunkSectionMesh* item = [[MVChunkSectionMesh alloc] init];
        item.chunkX = s.cx;
        item.sectionY = s.sy;
        item.chunkZ = s.cz;
        item.visMask = s.visMask;
        NSMutableDictionary* groups = [NSMutableDictionary dictionaryWithCapacity:s.groups.size()];
        for (const MeshGroup& g : s.groups) {
            groups[NumI(static_cast<long long>(g.block) * 10 + g.face)] = @{
                @"positions": DataOf(g.positions),
                @"normals": DataOf(g.normals),
                @"uvs": DataOf(g.uvs),
                @"indices": DataOfU32(g.indices),
            };
        }
        item.groups = groups;
        [out addObject:item];
    }
    return out;
}

- (uint64_t)sectionVisMaskForChunkX:(NSInteger)cx sectionY:(NSInteger)sy z:(NSInteger)cz {
    std::lock_guard<std::mutex> lock(_mutex);
    return _engine.computeSectionVisMask(static_cast<int>(cx), static_cast<int>(sy), static_cast<int>(cz));
}

- (NSArray<NSString *> *)visibleSectionKeysFromEyeX:(float)eyeX y:(float)eyeY z:(float)eyeZ
                                               fwdX:(float)fwdX fwdY:(float)fwdY fwdZ:(float)fwdZ
                                         cosHalfFov:(float)cosHalfFov viewDistance:(float)viewDistance
                                           sections:(NSArray<NSDictionary<NSString *, NSNumber *> *> *)sectionEntries {
    std::vector<SectionVisibilityInput> inputs;
    inputs.reserve(sectionEntries.count);
    for (NSDictionary<NSString *, NSNumber *>* d in sectionEntries) {
        SectionVisibilityInput s;
        s.cx = d[@"cx"].intValue;
        s.sy = d[@"sy"].intValue;
        s.cz = d[@"cz"].intValue;
        s.visMask = d[@"vis"].unsignedLongLongValue;
        inputs.push_back(s);
    }
    auto visible = Engine::visibleSections(eyeX, eyeY, eyeZ, fwdX, fwdY, fwdZ,
                                           cosHalfFov, viewDistance, inputs);
    NSMutableArray<NSString *>* out = [NSMutableArray arrayWithCapacity:visible.size()];
    for (const ChunkSectionCoord& c : visible) {
        [out addObject:[NSString stringWithFormat:@"%d,%d,%d", c.cx, c.sy, c.cz]];
    }
    return out;
}

- (void)applyLocalEditX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z typeName:(NSString *)typeName {
    std::lock_guard<std::mutex> lock(_mutex);
    _engine.setBlock(static_cast<int>(x), static_cast<int>(y), static_cast<int>(z),
                     blockIdFromName(typeName.UTF8String ?: ""), true);
}

- (NSInteger)blockIdForName:(NSString *)name {
    return static_cast<NSInteger>(blockIdFromName(name.UTF8String ?: ""));
}
- (NSString *)blockNameAtX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    const BlockId id = _engine.blockAt(static_cast<int>(x), static_cast<int>(y), static_cast<int>(z));
    return [NSString stringWithUTF8String:blockName(id)];
}
- (NSString *)nameForBlockId:(NSInteger)blockId {
    if (blockId < 0 || blockId > kBlockCount) return @"";
    return [NSString stringWithUTF8String:blockName(static_cast<BlockId>(blockId))];
}
- (NSInteger)highestSolidYAtX:(NSInteger)x z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    return _engine.highestSolidY(static_cast<int>(x), static_cast<int>(z));
}
- (NSDictionary<NSString *, NSNumber *> *)safeSpawnFromX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z hasCustom:(BOOL)hasCustom {
    std::lock_guard<std::mutex> lock(_mutex);
    const Coord c = _engine.safeSpawnCoord(static_cast<int>(x), static_cast<int>(y), static_cast<int>(z), hasCustom);
    return @{@"x": NumI(c.x), @"y": NumI(c.y), @"z": NumI(c.z)};
}

- (double)miningPowerForBlockName:(NSString *)name tool:(NSInteger)tool tier:(NSInteger)tier
                      toolDurability:(NSInteger)toolDurability efficiency:(NSInteger)efficiency
                             hasHaste:(BOOL)hasHaste underwater:(BOOL)underwater
                              fatigue:(BOOL)fatigue creative:(BOOL)creative {
    const double v = miningPower(blockIdFromName(name.UTF8String ?: ""),
                                 static_cast<ToolKind>(tool), static_cast<GearTier>(tier),
                                 static_cast<int>(toolDurability), static_cast<int>(efficiency),
                                 hasHaste, underwater, fatigue, creative);
    return v;
}
- (NSInteger)totalXPRequiredForLevel:(NSInteger)level {
    return totalXPRequired(static_cast<int>(level));
}
- (NSInteger)enchantmentCostForBase:(NSInteger)base level:(NSInteger)level {
    return enchantmentCost(static_cast<int>(base), static_cast<int>(level));
}

- (NSDictionary<NSString *, id> *)stepPlayerWithState:(NSDictionary<NSString *, id> *)state
                                             openDoors:(NSArray<NSDictionary<NSString *, id> *> *)openDoors {
    std::lock_guard<std::mutex> lock(_mutex);
    PlayerStepInput in;
    in.x = Dbl(state, "x"); in.y = Dbl(state, "y"); in.z = Dbl(state, "z");
    in.vy = Dbl(state, "vy"); in.hasFallStart = Bool(state, "hasFall");
    in.fallStartY = Dbl(state, "fallY"); in.yaw = Dbl(state, "yaw");
    in.moveStrafe = Dbl(state, "moveX"); in.moveForward = Dbl(state, "moveY");
    in.dt = static_cast<float>(Dbl(state, "dt", 0.016));
    in.creative = Bool(state, "creative"); in.sprinting = Bool(state, "sprint");
    in.stamina = static_cast<float>(Dbl(state, "stamina", 100));
    in.hunger = static_cast<int>(Int(state, "hunger", 20));
    in.hasSpeedPotion = Bool(state, "speedPotion"); in.dolphinNear = Bool(state, "dolphinNear");
    in.autoJump = Bool(state, "autoJump");
    in.jumpVelocity = static_cast<float>(Dbl(state, "jumpVel"));
    std::set<Coord> doors;
    for (NSDictionary* d : openDoors) if ([d isKindOfClass:[NSDictionary class]]) doors.insert(CoordOf(d));
    auto out = _engine.stepPlayer(in, doors);
    return @{
        @"x": Num(out.x), @"y": Num(out.y), @"z": Num(out.z), @"vy": Num(out.vy),
        @"hasFall": Num(out.hasFallStart ? 1 : 0), @"fallY": Num(out.fallStartY),
        @"headSubmerged": Num(out.headSubmerged ? 1 : 0), @"inWater": Num(out.inWater ? 1 : 0),
        @"fallDamage": NumI(out.landedFallDamage), @"magma": Num(out.magmaHazard ? 1 : 0),
        @"onGround": Num(out.onGround ? 1 : 0),
    };
}

- (NSDictionary<NSString *, id> *)stepBoatWithState:(NSDictionary<NSString *, id> *)state {
    std::lock_guard<std::mutex> lock(_mutex);
    BoatStepInput in;
    in.x = Dbl(state, "x"); in.y = Dbl(state, "y"); in.z = Dbl(state, "z");
    in.yaw = Dbl(state, "yaw"); in.speed = Dbl(state, "speed");
    in.steer = Dbl(state, "steer"); in.forward = Dbl(state, "forward");
    in.dt = static_cast<float>(Dbl(state, "dt", 0.016));
    in.timeSeconds = static_cast<float>(Dbl(state, "time"));
    auto out = _engine.stepBoat(in);
    return @{
        @"x": Num(out.x), @"y": Num(out.y), @"z": Num(out.z), @"yaw": Num(out.yaw),
        @"speed": Num(out.speed), @"travelled": Num(out.travelled),
        @"supported": Num(out.supported ? 1 : 0),
    };
}

- (NSDictionary<NSString *, id> *)tickSurvivalWithState:(NSDictionary<NSString *, id> *)state
                                                  input:(NSDictionary<NSString *, id> *)input {
    SurvivalState st;
    st.health = static_cast<int>(Int(state, "health", 20));
    st.hunger = static_cast<int>(Int(state, "hunger", 20));
    st.oxygen = static_cast<int>(Int(state, "oxygen", 10));
    st.stamina = static_cast<float>(Dbl(state, "stamina", 100));
    st.staminaRecoveryDelay = static_cast<float>(Dbl(state, "staminaDelay"));
    st.oxygenTickTimer = static_cast<float>(Dbl(state, "oxygenTimer"));
    st.drowningTimer = static_cast<float>(Dbl(state, "drowningTimer"));
    st.regenerationTickTimer = static_cast<float>(Dbl(state, "regenTimer"));
    st.naturalRegenerationTimer = static_cast<float>(Dbl(state, "natRegenTimer"));
    st.starvationTimer = static_cast<float>(Dbl(state, "starveTimer"));
    st.hungerDrainTimer = static_cast<float>(Dbl(state, "hungerDrainTimer"));
    SurvivalInput in;
    in.dt = static_cast<float>(Dbl(input, "dt"));
    in.survival = Bool(input, "survival"); in.headSubmerged = Bool(input, "headSubmerged");
    in.moving = Bool(input, "moving"); in.canSprint = Bool(input, "canSprint");
    in.hasWaterBreathing = Bool(input, "waterBreathing");
    in.hasRegeneration = Bool(input, "regeneration");
    in.snowstorm = Bool(input, "snowstorm"); in.overworld = Bool(input, "overworld");
    in.shouldDrainHunger = Bool(input, "drainHunger");
    auto ev = _engine.tickSurvival(st, in);
    return @{
        @"health": NumI(st.health), @"hunger": NumI(st.hunger), @"oxygen": NumI(st.oxygen),
        @"stamina": Num(st.stamina), @"staminaDelay": Num(st.staminaRecoveryDelay),
        @"oxygenTimer": Num(st.oxygenTickTimer), @"drowningTimer": Num(st.drowningTimer),
        @"regenTimer": Num(st.regenerationTickTimer), @"natRegenTimer": Num(st.naturalRegenerationTimer),
        @"starveTimer": Num(st.starvationTimer), @"hungerDrainTimer": Num(st.hungerDrainTimer),
        @"damage": NumI(ev.damage),
        @"reason": ev.reason ? [NSString stringWithUTF8String:ev.reason] : @"",
    };
}

- (NSDictionary<NSString *, id> *)tickFurnaceQueued:(NSInteger)queued burn:(double)burn
                                          progress:(double)progress coalAvailable:(BOOL)coalAvailable
                                                dt:(double)dt {
    std::lock_guard<std::mutex> lock(_mutex);
    FurnaceState st;
    st.queued = static_cast<int>(queued);
    st.burnRemaining = burn;
    st.smeltProgress = progress;
    auto step = _engine.tickFurnace(st, coalAvailable, dt);
    return @{
        @"consumedCoal": Num(step.consumedCoal ? 1 : 0), @"smelted": NumI(step.smelted),
        @"burn": Num(st.burnRemaining), @"progress": Num(st.smeltProgress), @"queued": NumI(st.queued),
    };
}

- (NSArray<NSDictionary<NSString *, id> *> *)stepFallingBlocks {
    std::lock_guard<std::mutex> lock(_mutex);
    return EditArray(_engine.stepFallingBlocks());
}
- (NSArray<NSDictionary<NSString *, id> *> *)stepFlowingWater {
    std::lock_guard<std::mutex> lock(_mutex);
    return EditArray(_engine.stepFlowingWater());
}
- (NSArray<NSDictionary<NSString *, id> *> *)stepCropGrowthRain:(BOOL)rain snowstorm:(BOOL)snow overworld:(BOOL)overworld {
    std::lock_guard<std::mutex> lock(_mutex);
    auto changes = _engine.stepCropGrowth(rain, snow, overworld);
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:changes.size()];
    for (const auto& c : changes) {
        [out addObject:@{@"x": NumI(c.at.x), @"y": NumI(c.at.y), @"z": NumI(c.at.z),
                         @"stage": NumI(c.stage), @"hydrated": Num(c.hydrated ? 1 : 0)}];
    }
    return out;
}

- (NSArray<NSDictionary<NSString *, id> *> *)poweredCoordsFromSources:(NSArray<NSDictionary<NSString *, id> *> *)sources {
    std::lock_guard<std::mutex> lock(_mutex);
    std::set<Coord> src;
    for (NSDictionary* d : sources) if ([d isKindOfClass:[NSDictionary class]]) src.insert(CoordOf(d));
    auto powered = _engine.poweredCoords(src);
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:powered.size()];
    for (const Coord& c : powered)
        [out addObject:@{@"x": NumI(c.x), @"y": NumI(c.y), @"z": NumI(c.z)}];
    return out;
}

- (NSArray<NSDictionary<NSString *, id> *> *)pressedPlatesForPlayer:(NSArray<NSNumber *> *)player
                                                                mobs:(NSArray<NSArray<NSNumber *> *> *)mobs {
    std::lock_guard<std::mutex> lock(_mutex);
    std::array<float, 3> p{0, 0, 0};
    if (player.count == 3) { p = {static_cast<float>(player[0].doubleValue),
                                  static_cast<float>(player[1].doubleValue),
                                  static_cast<float>(player[2].doubleValue)}; }
    std::vector<std::array<float, 3>> ms;
    for (NSArray* m : mobs) {
        if (m.count == 3) ms.push_back({static_cast<float>([(NSNumber *)m[0] doubleValue]),
                                        static_cast<float>([(NSNumber *)m[1] doubleValue]),
                                        static_cast<float>([(NSNumber *)m[2] doubleValue])});
    }
    auto pressed = _engine.pressedPressurePlates(p, ms);
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:pressed.size()];
    for (const Coord& c : pressed)
        [out addObject:@{@"x": NumI(c.x), @"y": NumI(c.y), @"z": NumI(c.z)}];
    return out;
}

- (NSArray<NSDictionary<NSString *, id> *> *)villagerPathFromX:(double)sx y:(double)sy z:(double)sz
                                                            toX:(double)tx y:(double)ty z:(double)tz {
    std::lock_guard<std::mutex> lock(_mutex);
    auto path = _engine.villagerPath(static_cast<float>(sx), static_cast<float>(sy), static_cast<float>(sz),
                                     static_cast<float>(tx), static_cast<float>(ty), static_cast<float>(tz));
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:path.size()];
    for (const auto& p : path) [out addObject:@{@"x": Num(p[0]), @"y": Num(p[1]), @"z": Num(p[2])}];
    return out;
}

- (NSDictionary<NSString *, id> *)mobStepWithMobs:(NSArray<NSDictionary<NSString *, id> *> *)mobs
                                               dt:(double)dt
                                          context:(NSDictionary<NSString *, id> *)context {
    std::lock_guard<std::mutex> lock(_mutex);
    std::vector<MobState> states;
    states.reserve(mobs.count);
    for (NSDictionary* d : mobs) if ([d isKindOfClass:[NSDictionary class]]) states.push_back(MobOf(d));
    MobContext ctx;
    ctx.playerX = Dbl(context, "px"); ctx.playerY = Dbl(context, "py"); ctx.playerZ = Dbl(context, "pz");
    ctx.playerYaw = Dbl(context, "pyaw"); ctx.isNight = Bool(context, "night");
    ctx.dolphinGuideActive = Bool(context, "dolphinGuide");
    ctx.hasTreasureTarget = Bool(context, "hasTreasure");
    ctx.treasureX = Dbl(context, "tx"); ctx.treasureZ = Dbl(context, "tz");
    ctx.timeSeconds = static_cast<float>(Dbl(context, "time"));
    ctx.hasNearbyEndCrystal = Bool(context, "crystal");
    Rng rng(_rngState);
    auto result = _engine.mobStep(states, static_cast<float>(dt), ctx, rng);
    _rngState = rng.state;
    NSMutableArray* mobOut = [NSMutableArray arrayWithCapacity:states.size()];
    for (const MobState& m : states) [mobOut addObject:MobDict(m)];
    NSMutableArray* evOut = [NSMutableArray arrayWithCapacity:result.events.size()];
    for (const MobEvent& e : result.events) {
        [evOut addObject:@{
            @"type": EventTypeName(e.type), @"mob": NumI(e.mobIndex), @"other": NumI(e.otherIndex),
            @"damage": NumI(e.damage), @"fiery": Num(e.fiery ? 1 : 0),
            @"fx": Num(e.fromX), @"fy": Num(e.fromY), @"fz": Num(e.fromZ),
            @"tx": Num(e.toX), @"ty": Num(e.toY), @"tz": Num(e.toZ),
        }];
    }
    return @{
        @"mobs": mobOut, @"events": evOut,
        @"fatigue": Num(result.miningFatigueForPlayer ? 1 : 0),
    };
}

- (NSDictionary<NSString *, id> *)stepArrowWithState:(NSDictionary<NSString *, id> *)state
                                              player:(NSArray<NSNumber *> *)player dt:(double)dt {
    std::lock_guard<std::mutex> lock(_mutex);
    Engine::ArrowState a;
    a.x = Dbl(state, "x"); a.y = Dbl(state, "y"); a.z = Dbl(state, "z");
    a.vx = Dbl(state, "vx"); a.vy = Dbl(state, "vy"); a.vz = Dbl(state, "vz");
    a.life = Dbl(state, "life", 3.0);
    float px = 0, py = 0, pz = 0;
    if (player.count == 3) { px = player[0].floatValue; py = player[1].floatValue; pz = player[2].floatValue; }
    auto out = _engine.stepArrow(a, px, py, pz, static_cast<float>(dt));
    return @{
        @"x": Num(out.x), @"y": Num(out.y), @"z": Num(out.z),
        @"vx": Num(out.vx), @"vy": Num(out.vy), @"vz": Num(out.vz), @"life": Num(out.life),
        @"hitSolid": Num(out.hitSolid ? 1 : 0), @"hitPlayer": Num(out.hitPlayer ? 1 : 0),
        @"expired": Num(out.expired ? 1 : 0),
    };
}

- (NSDictionary<NSString *, id> *)scanTreasureNearX:(double)x y:(double)y z:(double)z {
    std::lock_guard<std::mutex> lock(_mutex);
    auto found = _engine.scanForTreasure(static_cast<float>(x), static_cast<float>(y), static_cast<float>(z));
    if (!found) return @{@"found": Num(0)};
    const double dx = found->x + 0.5 - x, dy = found->y - y, dz = found->z + 0.5 - z;
    const double dist = std::sqrt(dx * dx + dy * dy + dz * dz);
    return @{
        @"found": Num(1), @"x": NumI(found->x), @"y": NumI(found->y), @"z": NumI(found->z),
        @"dist": Num(dist),
    };
}

- (NSArray<NSDictionary<NSString *, id> *> *)decayedLeavesAroundX:(NSInteger)x y:(NSInteger)y z:(NSInteger)z {
    std::lock_guard<std::mutex> lock(_mutex);
    auto cells = decayedLeavesAround(
        [self](int bx, int by, int bz) { return self->_engine.blockAt(bx, by, bz); },
        Coord{static_cast<int>(x), static_cast<int>(y), static_cast<int>(z)});
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:cells.size()];
    for (const Coord& c : cells) [out addObject:@{@"x": NumI(c.x), @"y": NumI(c.y), @"z": NumI(c.z)}];
    return out;
}

- (NSDictionary<NSString *, id> *)nearestBlockOfTypeName:(NSString *)name x:(double)x y:(double)y z:(double)z {
    std::lock_guard<std::mutex> lock(_mutex);
    auto found = _engine.nearestBlockOfType(blockIdFromName(name.UTF8String ?: ""),
                                            static_cast<float>(x), static_cast<float>(y), static_cast<float>(z));
    if (!found) return @{@"found": Num(0)};
    return @{@"found": Num(1), @"x": NumI(found->x), @"y": NumI(found->y), @"z": NumI(found->z)};
}

- (NSArray<NSDictionary<NSString *, id> *> *)drainPendingMobSpawns {
    std::lock_guard<std::mutex> lock(_mutex);
    auto spawns = _engine.drainPendingSpawns();
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:spawns.size()];
    for (const MobState& m : spawns) [out addObject:MobDict(m)];
    return out;
}

- (NSArray<NSDictionary<NSString *, id> *> *)drainPendingChestLoot {
    std::lock_guard<std::mutex> lock(_mutex);
    auto loot = _engine.drainPendingChestLoot();
    NSMutableArray* out = [NSMutableArray array];
    for (const auto& kv : loot) {
        NSMutableDictionary* items = [NSMutableDictionary dictionary];
        for (const auto& item : kv.second)
            items[[NSString stringWithUTF8String:blockName(item.first)]] = NumI(item.second);
        [out addObject:@{@"x": NumI(kv.first.x), @"y": NumI(kv.first.y), @"z": NumI(kv.first.z),
                         @"items": items}];
    }
    return out;
}

- (NSArray<NSDictionary<NSString *, id> *> *)drainGeneratedCropStages {
    std::lock_guard<std::mutex> lock(_mutex);
    auto stages = _engine.drainGeneratedCropStages();
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:stages.size()];
    for (const auto& kv : stages)
        [out addObject:@{@"x": NumI(kv.first.x), @"y": NumI(kv.first.y), @"z": NumI(kv.first.z),
                         @"stage": NumI(kv.second)}];
    return out;
}

@end
