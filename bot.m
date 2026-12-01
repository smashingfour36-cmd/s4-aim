#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach/mach_time.h>
#import <stdint.h>
#import <string.h>
#import <stdlib.h>
#import <math.h>

typedef struct { int32_t x; int32_t y; } S4Vec2Int;
typedef struct { float x; float y; float z; } S4Vec3;

typedef void *(*fn_domain_get)(void);
typedef void *(*fn_thread_attach)(void *domain);
typedef void **(*fn_domain_get_assemblies)(void *domain, size_t *size);
typedef void *(*fn_assembly_get_image)(void *assembly);
typedef const char *(*fn_image_get_name)(void *image);
typedef void *(*fn_class_from_name)(void *image, const char *ns, const char *name);
typedef void *(*fn_obj_get_class)(void *obj);
typedef const char *(*fn_cls_get_name)(void *klass);
typedef void *(*fn_cls_get_method)(void *klass, const char *name, int argsCount);
typedef void *(*fn_cls_get_field)(void *klass, const char *name);
typedef void (*fn_field_get_value)(void *obj, void *field, void *value);
typedef void *(*fn_runtime_invoke)(void *method, void *obj, void **params, void **exc);
typedef void *(*fn_object_unbox)(void *obj);
typedef void *(*fn_object_new)(void *klass);

static struct {
    fn_domain_get domain_get; fn_thread_attach thread_attach;
    fn_domain_get_assemblies get_assemblies; fn_assembly_get_image asm_image;
    fn_image_get_name img_name; fn_class_from_name cls_from_name;
    fn_obj_get_class obj_get_class; fn_cls_get_name cls_get_name;
    fn_cls_get_method cls_get_method; fn_cls_get_field cls_get_field;
    fn_field_get_value field_get_value; fn_runtime_invoke invoke;
    fn_object_unbox unbox; fn_object_new object_new;
    void *m_getEngine, *m_physToView, *m_camGetMain, *m_camGetAll, *m_camWorldToScreen;
    void *m_scrW, *m_scrH, *c_shotStartData, *m_shotStartCtor, *c_vec2iBase, *m_vec2iCtor;
} gApi = {0};

static double nowMs(void) {
    static mach_timebase_info_data_t tb = {0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

static void *findImage(const char *dll) {
    void *dom = gApi.domain_get();
    if (!dom) return NULL;
    size_t cnt = 0; void **asms = gApi.get_assemblies(dom, &cnt);
    for (size_t i = 0; i < cnt; i++) {
        void *img = gApi.asm_image(asms[i]);
        const char *nm = img ? gApi.img_name(img) : NULL;
        if (nm && strcasecmp(nm, dll) == 0) return img;
    }
    return NULL;
}

static BOOL initIL2API(void) {
    if (gApi.m_getEngine) return YES;
    void *h = dlsym(RTLD_DEFAULT, "il2cpp_domain_get") ? RTLD_DEFAULT : NULL;
    if (!h) {
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            const char *nm = _dyld_get_image_name(i);
            if (nm && strstr(nm, "UnityFramework")) {
                void *c = dlopen(nm, RTLD_LAZY | RTLD_NOLOAD);
                if (c && dlsym(c, "il2cpp_domain_get")) { h = c; break; }
            }
        }
    }
    if (!h) return NO;
    gApi.domain_get = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name = dlsym(h, "il2cpp_image_get_name");
    gApi.cls_from_name = dlsym(h, "il2cpp_class_from_name");
    gApi.obj_get_class = dlsym(h, "il2cpp_object_get_class");
    gApi.cls_get_name = dlsym(h, "il2cpp_class_get_name");
    gApi.cls_get_method = dlsym(h, "il2cpp_class_get_method_from_name");
    gApi.cls_get_field = dlsym(h, "il2cpp_class_get_field_from_name");
    gApi.field_get_value = dlsym(h, "il2cpp_field_get_value");
    gApi.invoke = dlsym(h, "il2cpp_runtime_invoke");
    gApi.unbox = dlsym(h, "il2cpp_object_unbox");
    gApi.object_new = dlsym(h, "il2cpp_object_new");
    if (!gApi.domain_get || !gApi.get_assemblies || !gApi.invoke || !gApi.unbox || !gApi.object_new) return NO;
    void *dom = gApi.domain_get();
    if (dom && gApi.thread_attach) gApi.thread_attach(dom);

    void *coreImg = findImage("Geewa.Playground.PoolTheFlag.FSM.CoreGame.dll");
    void *phxImg  = findImage("Geewa.Physics.Client.dll");
    void *asmImg  = findImage("Assembly-CSharp.dll");
    void *uCore   = findImage("UnityEngine.CoreModule.dll");
    if (coreImg) {
        void *c = gApi.cls_from_name(coreImg, "Geewa.Playground.PoolTheFlag.FSM.CoreGame.Impl", "CoreImplementation");
        if (c) gApi.m_getEngine = gApi.cls_get_method(c, "get_Engine", 0);
    }
    if (phxImg) {
        gApi.c_shotStartData = gApi.cls_from_name(phxImg, "Geewa.Multiplayer.Rooms.Messages", "ShotStartDataBase");
        if (gApi.c_shotStartData) gApi.m_shotStartCtor = gApi.cls_get_method(gApi.c_shotStartData, ".ctor", 3);
        gApi.c_vec2iBase = gApi.cls_from_name(phxImg, "Geewa.Multiplayer.Maths", "Vector2iBase");
        if (gApi.c_vec2iBase) gApi.m_vec2iCtor = gApi.cls_get_method(gApi.c_vec2iBase, ".ctor", 2);
    }
    if (asmImg) {
        void *pv = gApi.cls_from_name(asmImg, "Assets.Scripts.View.Match", "PhysicsView");
        if (pv) gApi.m_physToView = gApi.cls_get_method(pv, "PhysicsUnitsToViewUnits", 1);
    }
    if (uCore) {
        void *camC = gApi.cls_from_name(uCore, "UnityEngine", "Camera");
        if (camC) {
            gApi.m_camGetMain = gApi.cls_get_method(camC, "get_main", 0);
            gApi.m_camGetAll = gApi.cls_get_method(camC, "get_allCameras", 0);
            gApi.m_camWorldToScreen = gApi.cls_get_method(camC, "WorldToScreenPoint", 1);
        }
        void *scrC = gApi.cls_from_name(uCore, "UnityEngine", "Screen");
        if (scrC) { gApi.m_scrW = gApi.cls_get_method(scrC, "get_width", 0); gApi.m_scrH = gApi.cls_get_method(scrC, "get_height", 0); }
    }
    return gApi.m_getEngine != NULL;
}

static void *callCached(void *m, void *obj, void **args, BOOL *ok) {
    if (ok) *ok = NO;
    if (!m) return NULL;
    void *exc = NULL; void *r = gApi.invoke(m, obj, args, &exc);
    if (exc) return NULL;
    if (ok) *ok = YES;
    return r;
}
static void *callM(void *obj, const char *nm, int argc, void **args, BOOL *ok) {
    if (ok) *ok = NO;
    if (!obj) return NULL;
    void *cls = gApi.obj_get_class(obj);
    void *m = cls ? gApi.cls_get_method(cls, nm, argc) : NULL;
    return callCached(m, obj, args, ok);
}
static int32_t callInt(void *o, const char *n) { BOOL ok=NO; void *r=callM(o,n,0,NULL,&ok); return (ok&&r)?*(int32_t*)gApi.unbox(r):0; }
static int16_t callI16(void *o, const char *n) { BOOL ok=NO; void *r=callM(o,n,0,NULL,&ok); return (ok&&r)?*(int16_t*)gApi.unbox(r):0; }
static BOOL callBool(void *o, const char *n)   { BOOL ok=NO; void *r=callM(o,n,0,NULL,&ok); return (ok&&r)?(*(uint8_t*)gApi.unbox(r)!=0):NO; }
static S4Vec2Int callV2(void *o, const char *n){ S4Vec2Int z={0,0}; BOOL ok=NO; void *r=callM(o,n,0,NULL,&ok); return (ok&&r)?*(S4Vec2Int*)gApi.unbox(r):z; }
static int32_t callAttr(void *u, uint8_t t)    { void *a[1]={&t}; BOOL ok=NO; void *r=callM(u,"GetAttributeValue",1,a,&ok); return (ok&&r)?*(int32_t*)gApi.unbox(r):0; }
static void *fPtr(void *o, const char *n) {
    if (!o) return NULL;
    void *f = gApi.cls_get_field(gApi.obj_get_class(o), n);
    void *v = NULL; if (f) gApi.field_get_value(o, f, &v);
    return v;
}
static void il2Str(void *so, char *buf, size_t mx) {
    buf[0] = 0; if (!so) return;
    int32_t l = *(int32_t *)((uint8_t *)so + 0x10);
    if (l <= 0) return; if ((size_t)l >= mx) l = (int32_t)(mx - 1);
    const uint16_t *ch = (const uint16_t *)((uint8_t *)so + 0x14);
    for (int32_t i = 0; i < l; i++) buf[i] = (ch[i] < 128) ? (char)ch[i] : '?';
    buf[l] = 0;
}
static BOOL keyHas(const char *k, const char *sub) { return (k && sub && strcasestr(k, sub) != NULL); }

// ================= МАТРИЦА ВСЕХ 75+ ГЕРОЕВ И КАРТ =================
#define MAX_UNITS 28
#define MAX_TICKS 260
#define MAX_PATH_PTS 96

enum {
    HF_BARBARIAN     = 1u << 0,  HF_GOBLIN        = 1u << 1,  HF_WALL_BONUS    = 1u << 2,
    HF_ASSASSIN      = 1u << 3,  HF_TREANT        = 1u << 4,  HF_GIANT_AOE     = 1u << 5,
    HF_GOLEM_BOULDER = 1u << 6,  HF_SPLASH_FLAT   = 1u << 7,  HF_WIZARD_PCT    = 1u << 8,
    HF_ARCHER_ARROWS = 1u << 9,  HF_POISON_DOT    = 1u << 10, HF_ARSONIST      = 1u << 11,
    HF_DEF_DOWN      = 1u << 12, HF_STRIKER_STACK = 1u << 13, HF_ATK_DOWN      = 1u << 14,
    HF_HEAL_ON_HIT   = 1u << 15, HF_HEAL_AURA_END = 1u << 16, HF_ALLY_BUFF     = 1u << 17,
    HF_GENIE_PCT     = 1u << 18, HF_NAGA_ENCH     = 1u << 19, HF_FROSTFOX      = 1u << 20,
    HF_VAMPIRE       = 1u << 21, HF_YETI_RAMP     = 1u << 22, HF_FIRST_STRIKE  = 1u << 23,
    HF_MICE_MARKS    = 1u << 24, HF_THUNDER_CHAIN = 1u << 25, HF_KNIGHT_SHIELD = 1u << 26,
    HF_REVIVER       = 1u << 27, HF_DEATH_BOMB    = 1u << 28, HF_GO_THROUGH    = 1u << 29,
    HF_KONG_HEAL_AOE = 1u << 30, HF_MULTI_DMG     = 1u << 31
};
enum { SH_NEUTRAL = 0, SH_BUMPER = 1, SH_HAZARD = 2, SH_BUFF = 3 };

static uint32_t classifyHero(const char *k) {
    uint32_t f = 0; if (!k || !k[0]) return 0;
    if (keyHas(k, "barbarian")) f |= HF_BARBARIAN;
    if (keyHas(k, "goblin") && !keyHas(k, "firegoblin")) f |= HF_GOBLIN;
    if (keyHas(k, "dragonkid") || keyHas(k, "guardian") || keyHas(k, "echo")) f |= HF_WALL_BONUS;
    if (keyHas(k, "assassin")) f |= HF_ASSASSIN;
    if (keyHas(k, "treant")) f |= HF_TREANT;
    if (keyHas(k, "giant") || keyHas(k, "klausy")) f |= HF_GIANT_AOE;
    if (keyHas(k, "golem") || keyHas(k, "druid")) f |= HF_GOLEM_BOULDER;
    if (keyHas(k, "wizard")) f |= HF_WIZARD_PCT;
    if (keyHas(k, "orc") || keyHas(k, "dragon") || keyHas(k, "rocketeer") || keyHas(k, "bomber") ||
        keyHas(k, "firegoblin") || keyHas(k, "catfolk") || keyHas(k, "otter") || keyHas(k, "scarecrow") ||
        keyHas(k, "farmer") || keyHas(k, "spike") || keyHas(k, "dude")) f |= HF_SPLASH_FLAT;
    if (keyHas(k, "archer") || keyHas(k, "huntress") || keyHas(k, "laser")) f |= HF_ARCHER_ARROWS;
    if (keyHas(k, "zombie") || keyHas(k, "witch") || keyHas(k, "bloodmonk") || keyHas(k, "slime") || keyHas(k, "mummy")) f |= HF_POISON_DOT;
    if (keyHas(k, "arsonist")) f |= HF_ARSONIST;
    if (keyHas(k, "sorceress") || keyHas(k, "anglerfish")) f |= HF_DEF_DOWN;
    if (keyHas(k, "stalker")) f |= HF_STRIKER_STACK;
    if (keyHas(k, "shaman") || keyHas(k, "snowqueen") || keyHas(k, "glacyo")) f |= HF_ATK_DOWN;
    if (keyHas(k, "paladin") || keyHas(k, "frog")) f |= HF_HEAL_ON_HIT;
    if (keyHas(k, "priest")) f |= HF_HEAL_AURA_END;
    if (keyHas(k, "enchantress") || keyHas(k, "banshee") || keyHas(k, "warlord") ||
        keyHas(k, "blacksmith") || keyHas(k, "archon") || keyHas(k, "avenger") || keyHas(k, "artisan")) f |= HF_ALLY_BUFF;
    if (keyHas(k, "genie")) f |= HF_GENIE_PCT;
    if (keyHas(k, "naga")) f |= HF_NAGA_ENCH;
    if (keyHas(k, "frostfox")) f |= HF_FROSTFOX;
    if (keyHas(k, "vampire") || keyHas(k, "bloodbite")) f |= HF_VAMPIRE;
    if (keyHas(k, "yeti")) f |= HF_YETI_RAMP;
    if (keyHas(k, "samurai") || keyHas(k, "jaguar") || keyHas(k, "dionel")) f |= HF_FIRST_STRIKE;
    if (keyHas(k, "micebandits") || keyHas(k, "unchainedmage")) f |= HF_MICE_MARKS;
    if (keyHas(k, "thunderoni")) f |= HF_THUNDER_CHAIN;
    if (keyHas(k, "knight")) f |= HF_KNIGHT_SHIELD;
    if (keyHas(k, "skeleton") || keyHas(k, "phoenix")) f |= HF_REVIVER;
    if (keyHas(k, "bomber") || keyHas(k, "dynamite") || keyHas(k, "bomb") || keyHas(k, "robot")) f |= HF_DEATH_BOMB;
    if (keyHas(k, "wraith")) f |= HF_GO_THROUGH;
    if (keyHas(k, "kong")) f |= HF_KONG_HEAL_AOE;
    if (keyHas(k, "monkeyking") || keyHas(k, "kage") || keyHas(k, "werewolf") || keyHas(k, "owl") ||
        keyHas(k, "griffin") || keyHas(k, "cultist") || keyHas(k, "bamboosoldier") || keyHas(k, "viking") || keyHas(k, "rocketeer")) f |= HF_MULTI_DMG;
    return f;
}

static int classifyShared(const char *k, BOOL isPassable, BOOL isSolid, int32_t cb) {
    if (k && k[0]) {
        if (keyHas(k, "mushroom") || keyHas(k, "bumper") || keyHas(k, "spring") || keyHas(k, "bounce") ||
            keyHas(k, "push") || keyHas(k, "pad") || keyHas(k, "disk") || keyHas(k, "pillar") || keyHas(k, "statue")) return SH_BUMPER;
        if (keyHas(k, "fire") || keyHas(k, "lava") || keyHas(k, "spike") || keyHas(k, "saw") || keyHas(k, "cannon") ||
            keyHas(k, "bomb") || keyHas(k, "poison") || keyHas(k, "acid") || keyHas(k, "vent") || keyHas(k, "trap") ||
            keyHas(k, "dragon") || keyHas(k, "forge") || keyHas(k, "pit") || keyHas(k, "mine") || keyHas(k, "beam")) return SH_HAZARD;
        if (keyHas(k, "heal") || keyHas(k, "salve") || keyHas(k, "potion") || keyHas(k, "buff") || keyHas(k, "boost")) return SH_BUFF;
    }
    if (!isPassable || isSolid || (cb & 18)) return SH_BUMPER;
    return SH_HAZARD;
}

typedef struct {
    int16_t unitIndex, playerIndex;
    int32_t actorID, cb, hp, maxHp, damage, defence, splashRadius, mass, radius;
    int sharedKind;
    char key[40], enchantKey[40];
    uint32_t flags;
    S4Vec2Int pos;
    BOOL alive, playable, isShared, isEnemy, isAlly, hasEnchant, hasPoison, hasDefDown, isNextEnemy, isSecondEnemy;
    void *rawUnit;
} S4Unit;

typedef struct {
    BOOL ok; char status[168];
    double bestAngle, bestScore;
    int kills, totalDmg, enemyHits, allyComboHits, oppReplyDmg, simCount;
    int16_t ownerIdx; int activeIdx, unitCount;
    S4Unit units[MAX_UNITS];
    BOOL killedMask[MAX_UNITS], hitMask[MAX_UNITS], allyComboMask[MAX_UNITS];
    int pathLen; S4Vec2Int path[MAX_PATH_PTS];
    int allyPathCount, allyPathLens[4]; S4Vec2Int allyPaths[4][48];
    int enemyPathCount, enemyPathLens[4]; S4Vec2Int enemyPaths[4][48];
} S4MoveRes;

typedef struct { void *cam; float unitScale, winW, winH, flip; int scrW, scrH; BOOL useCam; } S4Proj;

static S4Proj buildProj(int16_t ownerIdx, CGSize winSz) {
    S4Proj p = {0}; p.winW = (float)winSz.width; p.winH = (float)winSz.height; p.flip = (ownerIdx == 1) ? -1.0f : 1.0f;
    if (!gApi.m_physToView || !gApi.m_camWorldToScreen || !gApi.m_scrW || !gApi.m_scrH) return p;
    int32_t oneK = 1000; void *a1[1] = { &oneK }; BOOL ok = NO;
    void *rU = callCached(gApi.m_physToView, NULL, a1, &ok);
    if (!ok || !rU) return p;
    float vp1k = *(float *)gApi.unbox(rU); if (fabsf(vp1k) < 1e-6f) return p;
    p.unitScale = vp1k / 1000.0f;
    void *rw = callCached(gApi.m_scrW, NULL, NULL, &ok); int sw = (ok && rw) ? *(int32_t *)gApi.unbox(rw) : 0;
    void *rh = callCached(gApi.m_scrH, NULL, NULL, &ok); int sh = (ok && rh) ? *(int32_t *)gApi.unbox(rh) : 0;
    if (sw <= 0 || sh <= 0) return p;
    p.scrW = sw; p.scrH = sh;
    void *cands[16]; int nC = 0;
    if (gApi.m_camGetAll) {
        void *arr = callCached(gApi.m_camGetAll, NULL, NULL, &ok);
        if (ok && arr) {
            uint64_t len = *(uint64_t *)((uint8_t *)arr + 0x18); if (len > 16) len = 16;
            void **el = (void **)((uint8_t *)arr + 0x20);
            for (uint64_t i = 0; i < len; i++) if (el[i]) cands[nC++] = el[i];
        }
    }
    if (nC == 0 && gApi.m_camGetMain) { void *mc = callCached(gApi.m_camGetMain, NULL, NULL, &ok); if (ok && mc) cands[nC++] = mc; }
    for (int i = 0; i < nC; i++) {
        S4Vec3 v0 = {0,0,0}, v1 = {vp1k,0,0}; void *p0[1] = {&v0}, *p1[1] = {&v1};
        void *s0 = callCached(gApi.m_camWorldToScreen, cands[i], p0, &ok); if (!ok || !s0) continue;
        S4Vec3 sp0 = *(S4Vec3 *)gApi.unbox(s0);
        void *s1 = callCached(gApi.m_camWorldToScreen, cands[i], p1, &ok); if (!ok || !s1) continue;
        S4Vec3 sp1 = *(S4Vec3 *)gApi.unbox(s1);
        float dx = fabsf(sp1.x - sp0.x) / (float)sw;
        if (dx > 0.10f && dx < 0.55f && sp0.x > sw*0.25f && sp0.x < sw*0.75f && sp0.y > sh*0.20f && sp0.y < sh*0.80f) {
            p.cam = cands[i]; p.useCam = YES; break;
        }
    }
    return p;
}

static CGPoint physToScreen(S4Proj p, S4Vec2Int pos) {
    if (p.useCam && p.cam) {
        S4Vec3 wv = { (float)pos.x * p.unitScale * p.flip, (float)pos.y * p.unitScale * p.flip, 0.0f };
        void *a[1] = { &wv }; BOOL ok = NO;
        void *sr = callCached(gApi.m_camWorldToScreen, p.cam, a, &ok);
        if (ok && sr) {
            S4Vec3 sp = *(S4Vec3 *)gApi.unbox(sr);
            return CGPointMake((CGFloat)(sp.x / (float)p.scrW) * p.winW, (CGFloat)(1.0f - sp.y / (float)p.scrH) * p.winH);
        }
    }
    return CGPointMake((CGFloat)((0.5 + (double)pos.x * p.flip / 3850.0) * p.winW),
                       (CGFloat)((0.5 - (double)pos.y * p.flip / 9600.0) * p.winH));
}

// ================= ЯДРО СИМУЛЯЦИИ + 2-ХОДОВЫЙ MINIMAX ИИ =================
typedef struct {
    void *engine, *world, *origScene, *reusableClone, *activeRawUnit;
    int32_t reusableCloneID;
    BOOL canReuseClone, fastListVerified, useFastList;
    int activeIdx, activeActorID, unitCount, totalAliveEnemies, totalAliveAllies;
    S4Unit units[MAX_UNITS];
    double arenaHalfW, arenaHalfH;
    void *m_transformForce, *m_worldSceneAdd, *m_worldSceneRemove, *m_worldRunSim;
    void *m_sceneClone, *m_sceneUpdateClone, *m_sceneDestroy, *m_sceneGetActor, *m_sceneClearEvents;
    void *m_ballGetPos, *m_actorSetActive;
    void *shotData, *shotDir, *shotSpin;
    int32_t *posX, *posY;
} S4Ctx;

static inline int findUnitAid(const S4Ctx *c, int32_t aid) {
    for (int i = 0; i < c->unitCount; i++) if (c->units[i].actorID == aid) return i;
    return -1;
}

static BOOL initShotObj(S4Ctx *c) {
    if (!gApi.object_new || !gApi.c_shotStartData || !gApi.c_vec2iBase) return NO;
    c->shotDir = gApi.object_new(gApi.c_vec2iBase);
    c->shotSpin = gApi.object_new(gApi.c_vec2iBase);
    c->shotData = gApi.object_new(gApi.c_shotStartData);
    if (!c->shotDir || !c->shotSpin || !c->shotData) return NO;
    int32_t z = 0; void *va[2] = { &z, &z };
    if (gApi.m_vec2iCtor) { callCached(gApi.m_vec2iCtor, c->shotDir, va, NULL); callCached(gApi.m_vec2iCtor, c->shotSpin, va, NULL); }
    if (gApi.m_shotStartCtor) {
        int32_t aid = c->activeActorID; void *sa[3] = { c->shotDir, c->shotSpin, &aid };
        callCached(gApi.m_shotStartCtor, c->shotData, sa, NULL);
    } else {
        *(void **)((uint8_t *)c->shotData + 0x10) = c->shotSpin;
        *(void **)((uint8_t *)c->shotData + 0x18) = c->shotDir;
        *(int32_t *)((uint8_t *)c->shotData + 0x20) = c->activeActorID;
    }
    return YES;
}

static int readIntList(S4Ctx *c, void *lo, int32_t *dst, int mx) {
    if (!lo) return 0;
    if (c->fastListVerified && c->useFastList) {
        int32_t sz = *(int32_t *)((uint8_t *)lo + 0x18);
        void *arr = *(void **)((uint8_t *)lo + 0x10);
        if (arr && sz > 0 && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)sz) {
            int n = (sz < mx) ? sz : mx;
            memcpy(dst, (uint8_t *)arr + 0x20, (size_t)n * sizeof(int32_t));
            return n;
        }
        return 0;
    }
    void *cls = gApi.obj_get_class(lo);
    void *mC = cls ? gApi.cls_get_method(cls, "get_Count", 0) : NULL;
    void *mI = cls ? gApi.cls_get_method(cls, "get_Item", 1) : NULL;
    if (!mC || !mI) return 0;
    BOOL ok = NO; void *rc = callCached(mC, lo, NULL, &ok);
    int32_t sz = (ok && rc) ? *(int32_t *)gApi.unbox(rc) : 0; if (sz <= 0) return 0;
    int n = (sz < mx) ? sz : mx;
    for (int i = 0; i < n; i++) { int32_t idx = i; void *a[1] = { &idx }; void *r = callCached(mI, lo, a, &ok); dst[i] = (ok && r) ? *(int32_t *)gApi.unbox(r) : 0; }
    if (!c->fastListVerified) {
        c->fastListVerified = YES;
        int32_t rsz = *(int32_t *)((uint8_t *)lo + 0x18); void *arr = *(void **)((uint8_t *)lo + 0x10);
        if (arr && rsz == sz && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)sz) {
            int32_t *el = (int32_t *)((uint8_t *)arr + 0x20);
            if (el[0] == dst[0] && el[n - 1] == dst[n - 1]) c->useFastList = YES;
        }
    }
    return n;
}

static inline double sweptDistSq(double ax0, double ay0, double ax1, double ay1, double bx0, double by0, double bx1, double by1) {
    double px = ax0 - bx0, py = ay0 - by0, vx = (ax1 - ax0) - (bx1 - bx0), vy = (ay1 - ay0) - (by1 - by0);
    double vv = vx * vx + vy * vy, s = 0.0;
    if (vv > 1e-6) { s = -(px * vx + py * vy) / vv; if (s < 0.0) s = 0.0; else if (s > 1.0) s = 1.0; }
    double dx = px + s * vx, dy = py + s * vy;
    return dx * dx + dy * dy;
}

static inline BOOL rayHitsCircle(double ox, double oy, double dx, double dy, double cx, double cy, double r, double maxD) {
    double fx = cx - ox, fy = cy - oy, pr = fx * dx + fy * dy;
    if (pr < 0.0 || pr > maxD) return NO;
    return (fx * fx + fy * fy) - pr * pr <= r * r;
}

static void hardenBumpers(const S4Ctx *c, void *scn) {
    if (!scn || !c->m_sceneGetActor) return;
    for (int i = 0; i < c->unitCount; i++) {
        if (c->units[i].isShared && c->units[i].sharedKind == SH_BUMPER && c->units[i].actorID >= 0 && (c->units[i].cb & 18) == 0) {
            int32_t aid = c->units[i].actorID; void *a[1] = { &aid }; BOOL ok = NO;
            void *act = callCached(c->m_sceneGetActor, scn, a, &ok);
            if (ok && act) *(int32_t *)((uint8_t *)act + 0x24) = 17;
        }
    }
}

// Запускает World.RunSimulation на заданной сцене и раскладывает траектории всех шаров в c->posX / c->posY
static int runPhysExtract(S4Ctx *c, int32_t sceneID, int shooterIdx, double angle,
                          const S4Vec2Int *startPosArr, S4Vec2Int *outTf, BOOL *outMoved) {
    S4Vec2Int rawF = { (int32_t)llround(cos(angle) * 10000.0), (int32_t)llround(sin(angle) * 10000.0) };
    S4Vec2Int tf = rawF;
    if (c->m_transformForce && c->units[shooterIdx].rawUnit) {
        void *a[2] = { &rawF, c->units[shooterIdx].rawUnit }; BOOL ok = NO;
        void *r = callCached(c->m_transformForce, c->engine, a, &ok);
        if (ok && r) tf = *(S4Vec2Int *)gApi.unbox(r);
    }
    if (outTf) *outTf = tf;

    *(int32_t *)((uint8_t *)c->shotDir  + 0x10) = tf.x;
    *(int32_t *)((uint8_t *)c->shotDir  + 0x14) = tf.y;
    *(int32_t *)((uint8_t *)c->shotSpin + 0x10) = 0;
    *(int32_t *)((uint8_t *)c->shotSpin + 0x14) = 0;
    *(int32_t *)((uint8_t *)c->shotData + 0x20) = c->units[shooterIdx].actorID;

    int32_t fps = 60; void *ra[6] = { &sceneID, &fps, c->shotData, NULL, NULL, NULL }; BOOL ok = NO;
    void *sd = callCached(c->m_worldRunSim, c->world, ra, &ok);
    if (!ok || !sd) return 0;

    void *simObj = *(void **)((uint8_t *)sd + 0x10);
    void *fcObj  = *(void **)((uint8_t *)sd + 0x20);
    void *saObj  = *(void **)((uint8_t *)sd + 0x28);
    int32_t aids[MAX_UNITS], fcs[MAX_UNITS];
    int nA = readIntList(c, saObj, aids, MAX_UNITS), nF = readIntList(c, fcObj, fcs, MAX_UNITS);
    if (nF < nA) nA = nF;

    int32_t lastT[MAX_UNITS]; int maxTick = 0;
    for (int u = 0; u < c->unitCount; u++) {
        outMoved[u] = NO; lastT[u] = -1;
        c->posX[u * MAX_TICKS] = startPosArr[u].x;
        c->posY[u * MAX_TICKS] = startPosArr[u].y;
    }
    if (!simObj || nA <= 0) return 0;

    void **rawEl = NULL; int32_t totN = 0; void *mIt = NULL;
    if (c->useFastList) {
        totN = *(int32_t *)((uint8_t *)simObj + 0x18);
        void *arr = *(void **)((uint8_t *)simObj + 0x10);
        if (arr && totN > 0 && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)totN) rawEl = (void **)((uint8_t *)arr + 0x20);
    }
    if (!rawEl) {
        void *sc = gApi.obj_get_class(simObj);
        void *mC = sc ? gApi.cls_get_method(sc, "get_Count", 0) : NULL;
        mIt = sc ? gApi.cls_get_method(sc, "get_Item", 1) : NULL;
        void *rc = mC ? callCached(mC, simObj, NULL, &ok) : NULL;
        totN = (ok && rc) ? *(int32_t *)gApi.unbox(rc) : 0;
    }
    int32_t tDiv = 1;
    if (totN >= 3) {
        void *e0 = rawEl ? rawEl[0] : NULL, *e1 = rawEl ? rawEl[1] : NULL;
        if (!rawEl && mIt) { int32_t i0=0, i1=1; void *a0[1]={&i0}, *a1[1]={&i1}; e0=callCached(mIt,simObj,a0,NULL); e1=callCached(mIt,simObj,a1,NULL); }
        if (e0 && e1) { int32_t dt = *(int32_t *)((uint8_t *)e1 + 0x10) - *(int32_t *)((uint8_t *)e0 + 0x10); if (dt >= 8 && dt <= 50) tDiv = dt; }
    }
    int32_t off = 0;
    for (int a = 0; a < nA; a++) {
        int32_t fc = fcs[a]; if (fc <= 0) continue;
        if (off + fc > totN) fc = totN - off; if (fc <= 0) break;
        int u = findUnitAid(c, aids[a]);
        if (u >= 0 && u < c->unitCount) {
            outMoved[u] = YES;
            int32_t *px = c->posX + u * MAX_TICKS, *py = c->posY + u * MAX_TICKS;
            int32_t prevT = -1;
            for (int32_t j = 0; j < fc; j++) {
                int32_t idx = off + j;
                void *it = rawEl ? rawEl[idx] : (mIt ? callCached(mIt, simObj, (void*[1]){&idx}, NULL) : NULL);
                if (!it) continue;
                void *tr = *(void **)((uint8_t *)it + 0x18); if (!tr) continue;
                void *vp = *(void **)((uint8_t *)tr + 0x10); if (!vp) continue;
                int32_t rawT = *(int32_t *)((uint8_t *)it + 0x10);
                int32_t t = (tDiv > 1) ? ((rawT + tDiv / 2) / tDiv) : rawT;
                if (j > 0 && t <= prevT) t = prevT + 1;
                if (t < 0) t = 0; if (t >= MAX_TICKS) break;
                int32_t vx = *(int32_t *)((uint8_t *)vp + 0x10), vy = *(int32_t *)((uint8_t *)vp + 0x14);
                if (prevT >= 0 && t > prevT + 1) {
                    int32_t x0 = px[prevT], y0 = py[prevT], sp = t - prevT;
                    for (int32_t k = 1; k < sp; k++) { px[prevT+k] = x0 + (vx-x0)*k/sp; py[prevT+k] = y0 + (vy-y0)*k/sp; }
                } else if (prevT < 0 && t > 0) {
                    for (int32_t k = 0; k < t; k++) { px[k] = startPosArr[u].x; py[k] = startPosArr[u].y; }
                }
                px[t] = vx; py[t] = vy; lastT[u] = t; if (t > maxTick) maxTick = t; prevT = t;
            }
        }
        off += fcs[a];
    }
    if (maxTick >= MAX_TICKS) maxTick = MAX_TICKS - 1;
    for (int u = 0; u < c->unitCount; u++) {
        int32_t *px = c->posX + u * MAX_TICKS, *py = c->posY + u * MAX_TICKS;
        if (!outMoved[u] || lastT[u] < 0) {
            for (int t = 0; t <= maxTick; t++) { px[t] = startPosArr[u].x; py[t] = startPosArr[u].y; }
        } else {
            int32_t ex = px[lastT[u]], ey = py[lastT[u]];
            for (int t = lastT[u] + 1; t <= maxTick; t++) { px[t] = ex; py[t] = ey; }
        }
    }
    return maxTick;
}

// Универсальный точный детектор столкновения двух шаров (работает для любых масс и на тике t=1!)
static inline BOOL isRealCollision(const S4Ctx *c, int i, int j, int t, int maxTick,
                                   int shooterIdx, S4Vec2Int tf, BOOL wasInContact) {
    const int32_t *pxi = c->posX + i * MAX_TICKS, *pyi = c->posY + i * MAX_TICKS;
    const int32_t *pxj = c->posX + j * MAX_TICKS, *pyj = c->posY + j * MAX_TICKS;
    double ax0 = pxi[t-1], ay0 = pyi[t-1], ax1 = pxi[t], ay1 = pyi[t];
    double bx0 = pxj[t-1], by0 = pyj[t-1], bx1 = pxj[t], by1 = pyj[t];
    const S4Unit *A = &c->units[i], *B = &c->units[j];
    double sumR = (double)(A->radius + B->radius);

    // Точные входные скорости (на t=1 для стреляющего шара используем реальную стартовую скорость tf/60!)
    double vax_in = (t >= 2) ? (double)(pxi[t-1] - pxi[t-2]) : ((i == shooterIdx) ? (double)tf.x / 60.0 : 0.0);
    double vay_in = (t >= 2) ? (double)(pyi[t-1] - pyi[t-2]) : ((i == shooterIdx) ? (double)tf.y / 60.0 : 0.0);
    double vbx_in = (t >= 2) ? (double)(pxj[t-1] - pxj[t-2]) : ((j == shooterIdx) ? (double)tf.x / 60.0 : 0.0);
    double vby_in = (t >= 2) ? (double)(pyj[t-1] - pyj[t-2]) : ((j == shooterIdx) ? (double)tf.y / 60.0 : 0.0);
    double vax_out = (t < maxTick) ? (double)(pxi[t+1] - pxi[t]) : (ax1 - ax0);
    double vay_out = (t < maxTick) ? (double)(pyi[t+1] - pyi[t]) : (ay1 - ay0);
    double vbx_out = (t < maxTick) ? (double)(pxj[t+1] - pxj[t]) : (bx1 - bx0);
    double vby_out = (t < maxTick) ? (double)(pyj[t+1] - pyj[t]) : (by1 - by0);

    BOOL passThrough = (A->flags & HF_GO_THROUGH) || (B->flags & HF_GO_THROUGH) ||
                       (A->isShared && A->sharedKind != SH_BUMPER) || (B->isShared && B->sharedKind != SH_BUMPER);
    if (passThrough) {
        if (wasInContact) return NO;
        if (hypot(ax1 - ax0, ay1 - ay0) + hypot(bx1 - bx0, by1 - by0) < 3.0) return NO;
        return sweptDistSq(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1) <= (sumR + 3.0) * (sumR + 3.0);
    }

    double dSq1 = sweptDistSq(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1);
    double dSq2 = sweptDistSq(ax0, ay0, ax0 + vax_in, ay0 + vay_in, bx0, by0, bx0 + vbx_in, by0 + vby_in);
    if (fmin(dSq1, dSq2) > (sumR + 15.0) * (sumR + 15.0)) return NO;

    if (A->isShared || B->isShared) {
        double dv = A->isShared ? hypot(vbx_out - vbx_in, vby_out - vby_in) : hypot(vax_out - vax_in, vay_out - vay_in);
        return dv >= 5.0;
    }

    // Единичная нормаль от A к B
    double nx = 0.5 * ((bx0 - ax0) + (bx1 - ax1)), ny = 0.5 * ((by0 - ay0) + (by1 - ay1));
    double nl = hypot(nx, ny); if (nl < 1e-3) return NO;
    nx /= nl; ny /= nl;

    // Относительная скорость сближения ДО и ПОСЛЕ тика (работает при ЛЮБОЙ разнице масс, в т.ч. по танкам!)
    double vrel_in  = (vax_in - vbx_in) * nx + (vay_in - vby_in) * ny;
    double vrel_out = (vax_out - vbx_out) * nx + (vay_out - vby_out) * ny;
    double dv_rel   = vrel_in - vrel_out; // > 0 при любом реальном отталкивании!
    double dva_n    = (vax_out - vax_in) * nx + (vay_out - vay_in) * ny;
    double dvb_n    = (vbx_out - vbx_in) * nx + (vby_out - vby_in) * ny;

    // Реальный удар: сближались/контачили, сильный скачок относительной скорости и верный знак импульса
    if (dv_rel >= 3.5 && vrel_in > 0.5 && (dva_n <= -0.15 || dvb_n >= 0.15) && dva_n <= 1.0 && dvb_n >= -1.0) return YES;
    // Колыбель Ньютона (передача удара через стоящий шар в тот же тик)
    if (hypot(vbx_in, vby_in) < 2.0 && dvb_n >= 6.0 && (hypot(ax1-ax0, ay1-ay0) >= 1.0 || hypot(vax_in, vay_in) >= 2.0)) return YES;
    if (hypot(vax_in, vay_in) < 2.0 && dva_n <= -6.0 && (hypot(bx1-bx0, by1-by0) >= 1.0 || hypot(vbx_in, vby_in) >= 2.0)) return YES;
    return NO;
}

typedef struct {
    double score, netScore, oppPenalty;
    int kills, totalDmg, enemyHits, allyComboHits, oppReplyDmg;
    BOOL killedMask[MAX_UNITS], hitMask[MAX_UNITS], allyComboMask[MAX_UNITS];
    double postHp[MAX_UNITS];
    S4Vec2Int endPos[MAX_UNITS];
} S4Eval;

// 2-Й ПОЛУХОД (MINIMAX): просчитываем ЛУЧШИЙ ОТВЕТНЫЙ ХОД СОПЕРНИКА после нашего хода!
static double evalOpponentReply(S4Ctx *c, void *postShotScene, const S4Eval *myEo, int *outOppDmg, int *simCounter) {
    if (outOppDmg) *outOppDmg = 0;
    if (myEo->kills >= c->totalAliveEnemies) return 0.0; // Мы уже выиграли матч!

    // Выбираем, кто из врагов реально будет ходить следующим после нашего удара
    int oppIdx = -1;
    for (int i = 0; i < c->unitCount; i++) if (c->units[i].isNextEnemy && c->units[i].alive && myEo->postHp[i] > 0.0) { oppIdx = i; break; }
    if (oppIdx < 0) {
        for (int i = 0; i < c->unitCount; i++) if (c->units[i].isSecondEnemy && c->units[i].alive && myEo->postHp[i] > 0.0) { oppIdx = i; break; }
    }
    if (oppIdx < 0) {
        int bestD = -1;
        for (int i = 0; i < c->unitCount; i++) if (c->units[i].isEnemy && c->units[i].alive && myEo->postHp[i] > 0.0 && c->units[i].damage > bestD) { bestD = c->units[i].damage; oppIdx = i; }
    }
    if (oppIdx < 0 || c->units[oppIdx].actorID < 0) return 0.0;

    // Убираем убитых врагов с postShotScene и клонируем её под быстрый прогон ответа соперника
    if (c->m_sceneGetActor && c->m_actorSetActive) {
        uint8_t bFalse = 0;
        for (int i = 0; i < c->unitCount; i++) {
            if (myEo->killedMask[i] && c->units[i].actorID >= 0) {
                int32_t aid = c->units[i].actorID; void *a[1] = { &aid }; BOOL ok = NO;
                void *act = callCached(c->m_sceneGetActor, postShotScene, a, &ok);
                if (ok && act) { void *sa[1] = { &bFalse }; callCached(c->m_actorSetActive, act, sa, NULL); }
            }
        }
    }

    BOOL ok = NO;
    void *rClone = callCached(c->m_sceneClone, postShotScene, NULL, &ok);
    if (!ok || !rClone) return 0.0;
    if (!*(void **)((uint8_t *)rClone + 0x70)) *(void **)((uint8_t *)rClone + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
    void *aAdd[1] = { rClone }; void *rID = callCached(c->m_worldSceneAdd, c->world, aAdd, &ok);
    if (!ok || !rID) { if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, rClone, NULL, NULL); return 0.0; }
    int32_t rCID = *(int32_t *)gApi.unbox(rID);

    // Формируем 16 опаснейших углов соперника (прямые + резки ±5° по всем нашим живым героям + бильярд через вражеских союзников)
    double oppAngs[24]; int nAng = 0;
    S4Vec2Int oP = myEo->endPos[oppIdx];
    for (int a = 0; a < c->unitCount && nAng < 20; a++) {
        if (!c->units[a].isAlly || !c->units[a].alive || myEo->postHp[a] <= 0.0) continue;
        double ang = atan2((double)(myEo->endPos[a].y - oP.y), (double)(myEo->endPos[a].x - oP.x));
        oppAngs[nAng++] = ang;
        oppAngs[nAng++] = ang + 5.0 * M_PI / 180.0;
        oppAngs[nAng++] = ang - 5.0 * M_PI / 180.0;
    }
    for (int e = 0; e < c->unitCount && nAng < 24; e++) {
        if (e == oppIdx || !c->units[e].isEnemy || !c->units[e].alive || myEo->postHp[e] <= 0.0) continue;
        oppAngs[nAng++] = atan2((double)(myEo->endPos[e].y - oP.y), (double)(myEo->endPos[e].x - oP.x));
    }

    double worstDanger = 0.0; int worstDmg = 0;
    for (int k = 0; k < nAng; k++) {
        if (k > 0 && c->m_sceneUpdateClone) {
            void *ua[1] = { postShotScene }; callCached(c->m_sceneUpdateClone, rClone, ua, NULL);
            if (c->m_sceneClearEvents) callCached(c->m_sceneClearEvents, rClone, NULL, NULL);
        }
        BOOL moved[MAX_UNITS] = {0}; S4Vec2Int tf = {0, 0};
        int maxT = runPhysExtract(c, rCID, oppIdx, oppAngs[k], myEo->endPos, &tf, moved);
        if (simCounter) (*simCounter)++;
        if (maxT < 2) continue;

        double allyHp[MAX_UNITS]; int lastHit[MAX_UNITS][MAX_UNITS]; BOOL inC[MAX_UNITS][MAX_UNITS];
        for (int i = 0; i < c->unitCount; i++) {
            allyHp[i] = myEo->postHp[i];
            for (int j = 0; j < c->unitCount; j++) { lastHit[i][j] = -100; inC[i][j] = NO; }
        }
        for (int t = 1; t <= maxT; t++) {
            for (int i = 0; i < c->unitCount; i++) {
                if (!c->units[i].alive || (c->units[i].isEnemy && myEo->postHp[i] <= 0.0)) continue;
                for (int j = i + 1; j < c->unitCount; j++) {
                    if (!moved[i] && !moved[j]) continue;
                    if (!c->units[j].alive || (c->units[j].isEnemy && myEo->postHp[j] <= 0.0)) continue;
                    if (t - lastHit[i][j] < 3) continue;
                    const S4Unit *A = &c->units[i], *B = &c->units[j];
                    if (!((A->isEnemy && B->isAlly) || (B->isEnemy && A->isAlly))) continue;
                    double ed = hypot((double)(c->posX[i*MAX_TICKS+t] - c->posX[j*MAX_TICKS+t]),
                                      (double)(c->posY[i*MAX_TICKS+t] - c->posY[j*MAX_TICKS+t]));
                    if (inC[i][j] && ed > (double)(A->radius + B->radius) + 14.0) inC[i][j] = NO;
                    if (!isRealCollision(c, i, j, t, maxT, oppIdx, tf, inC[i][j])) continue;
                    inC[i][j] = YES; lastHit[i][j] = t;
                    int eI = A->isEnemy ? i : j, aI = A->isEnemy ? j : i;
                    if (allyHp[aI] <= 0.0) continue;
                    double d = (double)c->units[eI].damage;
                    if (eI != oppIdx && (c->units[eI].flags & HF_ASSASSIN)) d *= 2.3;
                    allyHp[aI] -= d;
                }
            }
        }
        double danger = 0.0; int rDmg = 0;
        for (int a = 0; a < c->unitCount; a++) {
            if (!c->units[a].isAlly || !c->units[a].alive || myEo->postHp[a] <= 0.0) continue;
            double rem = allyHp[a] > 0.0 ? allyHp[a] : 0.0;
            double lost = myEo->postHp[a] - rem;
            if (lost > 0.0) {
                rDmg += (int)llround(lost);
                danger += lost * 1.45;
                if (allyHp[a] <= 0.0) danger += 190.0 + (double)c->units[a].damage * 2.2;
            }
        }
        if (danger > worstDanger) { worstDanger = danger; worstDmg = rDmg; }
    }

    void *rem[1] = { &rCID }; callCached(c->m_worldSceneRemove, c->world, rem, NULL);
    if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, rClone, NULL, NULL);
    if (outOppDmg) *outOppDmg = worstDmg;
    return worstDanger;
}

static S4Eval evaluateMove(S4Ctx *c, double angle, BOOL withReply, S4MoveRes *recOut, int *simCounter) {
    S4Eval eo = {0}; eo.score = -1e9; eo.netScore = -1e9;
    BOOL ok = NO; void *cloned = NULL; int32_t cid = -1; BOOL owns = NO;

    if (c->canReuseClone && c->reusableClone && c->reusableCloneID >= 0 && !withReply) {
        void *ua[1] = { c->origScene }; callCached(c->m_sceneUpdateClone, c->reusableClone, ua, &ok);
        if (c->m_sceneClearEvents) callCached(c->m_sceneClearEvents, c->reusableClone, NULL, NULL);
        cloned = c->reusableClone; cid = c->reusableCloneID;
    } else {
        cloned = callCached(c->m_sceneClone, c->origScene, NULL, &ok);
        if (!ok || !cloned) return eo;
        if (!*(void **)((uint8_t *)cloned + 0x70)) *(void **)((uint8_t *)cloned + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
        void *aa[1] = { cloned }; void *rID = callCached(c->m_worldSceneAdd, c->world, aa, &ok);
        if (!ok || !rID) { if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cloned, NULL, NULL); return eo; }
        cid = *(int32_t *)gApi.unbox(rID); owns = YES;
    }
    hardenBumpers(c, cloned);

    S4Vec2Int startP[MAX_UNITS];
    for (int i = 0; i < c->unitCount; i++) startP[i] = c->units[i].pos;
    BOOL moved[MAX_UNITS] = {0}; S4Vec2Int tf = {0, 0};
    int maxTick = runPhysExtract(c, cid, c->activeIdx, angle, startP, &tf, moved);
    if (simCounter) (*simCounter)++;
    if (maxTick < 2) {
        if (owns) { void *rem[1]={&cid}; callCached(c->m_worldSceneRemove, c->world, rem, NULL); if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cloned, NULL, NULL); }
        return eo;
    }

    double simHp[MAX_UNITS]; int hitsTaken[MAX_UNITS]={0}, hitsDealt[MAX_UNITS]={0}, strikerSt[MAX_UNITS]={0}, miceM[MAX_UNITS]={0};
    double miceDmg[MAX_UNITS]={0};
    BOOL simPois[MAX_UNITS]={0}, simDefD[MAX_UNITS]={0}, simAtkD[MAX_UNITS]={0}, simIgn[MAX_UNITS]={0}, simBuf[MAX_UNITS]={0}, simHeal[MAX_UNITS]={0};
    BOOL inC[MAX_UNITS][MAX_UNITS], actHitT[MAX_TICKS]={0}; int lastH[MAX_UNITS][MAX_UNITS];
    for (int i = 0; i < c->unitCount; i++) {
        simHp[i] = (double)c->units[i].hp; simPois[i] = c->units[i].hasPoison; simDefD[i] = c->units[i].hasDefDown;
        eo.endPos[i].x = c->posX[i * MAX_TICKS + maxTick]; eo.endPos[i].y = c->posY[i * MAX_TICKS + maxTick];
        for (int j = 0; j < c->unitCount; j++) { inC[i][j] = NO; lastH[i][j] = -100; }
    }

    const S4Unit *actU = &c->units[c->activeIdx];
    int wallB = 0; BOOL treantB = NO, hitBumper = NO;
    double utilScore = 0.0; // В эквиваленте чистого урона (1 очко utilScore = 1 ед. нанесённого урона)

    for (int t = 1; t <= maxTick; t++) {
        for (int i = 0; i < c->unitCount; i++) {
            if (!c->units[i].alive && !c->units[i].isShared) continue;
            for (int j = i + 1; j < c->unitCount; j++) {
                if (!moved[i] && !moved[j]) continue;
                if (!c->units[j].alive && !c->units[j].isShared) continue;
                const S4Unit *A = &c->units[i], *B = &c->units[j];
                double ed = hypot((double)(c->posX[i*MAX_TICKS+t] - c->posX[j*MAX_TICKS+t]),
                                  (double)(c->posY[i*MAX_TICKS+t] - c->posY[j*MAX_TICKS+t]));
                if (inC[i][j] && ed > (double)(A->radius + B->radius) + 14.0) inC[i][j] = NO;
                if (t - lastH[i][j] < 3) continue;
                if (!isRealCollision(c, i, j, t, maxTick, c->activeIdx, tf, inC[i][j])) continue;

                inC[i][j] = YES; lastH[i][j] = t;
                if (i == c->activeIdx || j == c->activeIdx) { actHitT[t] = YES; if (t > 0) actHitT[t-1] = YES; }

                // A. Объект арены
                if (A->isShared || B->isShared) {
                    int sI = A->isShared ? i : j, oI = A->isShared ? j : i;
                    if (c->units[oI].isShared) continue;
                    if (c->units[sI].sharedKind == SH_HAZARD) {
                        if (c->units[oI].isEnemy && simHp[oI] > 0.0) {
                            simHp[oI] -= fmax((double)c->units[oI].maxHp * 0.22, (double)actU->damage * 0.90);
                            hitsTaken[oI]++; eo.hitMask[oI] = YES;
                        } else if (c->units[oI].isAlly) {
                            utilScore -= (double)c->units[oI].maxHp * 0.35;
                        }
                    } else if (c->units[sI].sharedKind == SH_BUFF) {
                        if (c->units[oI].isAlly) utilScore += (double)actU->damage * 1.1;
                        else if (c->units[oI].isEnemy) utilScore -= (double)actU->damage * 0.8;
                    } else if (c->units[sI].sharedKind == SH_BUMPER) {
                        if (oI == c->activeIdx) { wallB++; hitBumper = YES; }
                    }
                    continue;
                }

                // Взрыв поджога Арсониста (враг в врага)
                if (A->isEnemy && B->isEnemy) {
                    if (simIgn[i] || simIgn[j]) {
                        double fd = (double)actU->damage * 0.70;
                        if (simHp[i] > 0.0) { simHp[i] -= fd; eo.hitMask[i] = YES; }
                        if (simHp[j] > 0.0) { simHp[j] -= fd; eo.hitMask[j] = YES; }
                    }
                    continue;
                }

                // B. НАШ ГЕРОЙ (АКТИВНЫЙ ИЛИ СОЮЗНИК) <-> ВРАГ
                if ((A->isAlly && B->isEnemy) || (B->isAlly && A->isEnemy)) {
                    int attI = A->isAlly ? i : j, defI = A->isAlly ? j : i;
                    if (simHp[defI] <= 0.0) continue;
                    const S4Unit *att = &c->units[attI], *def = &c->units[defI];
                    BOOL isAct = (attI == c->activeIdx);
                    double dmg = (double)att->damage;
                    hitsDealt[attI]++; int hN = hitsDealt[attI];

                    if (att->flags & HF_BARBARIAN) dmg *= (1.0 + 0.42 * (double)(hN - 1));
                    if (isAct && (att->flags & HF_GOBLIN) && wallB > 0) dmg *= (1.0 + 0.62 * (double)wallB);
                    if (isAct && (att->flags & HF_WALL_BONUS) && wallB > 0) dmg *= (1.0 + 0.40 * (double)wallB);
                    if (!isAct && (att->flags & HF_ASSASSIN)) dmg *= 2.45;
                    if (att->flags & HF_GENIE_PCT) dmg = (double)def->maxHp * 0.20 + dmg * 0.10;
                    if ((att->flags & HF_NAGA_ENCH) && (def->hasEnchant || simPois[defI] || simDefD[defI] || simAtkD[defI])) dmg *= 1.70;
                    if (isAct && (att->flags & HF_YETI_RAMP) && hN >= 2) dmg *= 1.55;
                    if (isAct && (att->flags & HF_FIRST_STRIKE)) {
                        if (keyHas(att->key, "jaguar") && def->isNextEnemy) dmg *= 1.60;
                        else if (hN == 1) dmg *= 1.60;
                    }
                    if (isAct && (att->flags & HF_MULTI_DMG) && hN >= 2) dmg *= 1.25;
                    if (isAct && treantB) dmg *= 1.65;
                    if (simDefD[defI]) dmg *= 1.40;
                    if (strikerSt[defI] > 0) dmg += (double)actU->damage * 0.45 * (double)strikerSt[defI];
                    if (def->defence > 0) dmg -= fmin((double)def->defence, dmg * 0.60);
                    if ((def->flags & HF_KNIGHT_SHIELD) && hitsTaken[defI] == 0) dmg *= 0.50;
                    if (dmg < 1.0) dmg = 1.0;

                    simHp[defI] -= dmg; hitsTaken[defI]++; eo.hitMask[defI] = YES;
                    if (!isAct) { eo.allyComboHits++; eo.allyComboMask[attI] = YES; }

                    // Способности отравления / дебафов / самоотхила
                    if ((att->flags & HF_POISON_DOT) && !simPois[defI] && simHp[defI] > 0.0) {
                        simPois[defI] = YES;
                        utilScore += fmin(simHp[defI], (double)att->damage * 1.95);
                    }
                    if (att->flags & HF_ARSONIST) simIgn[defI] = YES;
                    if ((att->flags & HF_DEF_DOWN) && !simDefD[defI] && simHp[defI] > 0.0) {
                        simDefD[defI] = YES;
                        utilScore += fmin(simHp[defI] * 0.42, (double)att->damage * 1.85);
                    }
                    if (att->flags & HF_STRIKER_STACK) strikerSt[defI]++;
                    if ((att->flags & HF_ATK_DOWN) && !simAtkD[defI] && simHp[defI] > 0.0) {
                        simAtkD[defI] = YES;
                        utilScore += (double)def->damage * (def->isNextEnemy ? 1.85 : 1.05);
                    }
                    if ((att->flags & HF_FROSTFOX) && def->hasEnchant) {
                        utilScore += fmin((double)(att->maxHp - att->hp), (double)att->damage * 1.0) * 1.1 + 18.0;
                    }
                    if ((att->flags & HF_VAMPIRE) && att->hp < att->maxHp) {
                        double heal = fmin((double)(att->maxHp - att->hp), (double)att->damage * 0.70);
                        simHp[attI] = fmin((double)att->maxHp, simHp[attI] + heal);
                        utilScore += heal * 0.85;
                    }
                    if (att->flags & HF_MICE_MARKS) {
                        if (miceM[defI] < 3) { miceM[defI]++; miceDmg[defI] = (double)att->damage * 0.75; }
                    }

                    // Сплеш / Маг / Стрелы / Цепная молния
                    double ex = c->posX[defI*MAX_TICKS+t], ey = c->posY[defI*MAX_TICKS+t];
                    if (isAct && (att->flags & HF_WIZARD_PCT)) {
                        double sr = (att->splashRadius > 200) ? (double)att->splashRadius : 850.0;
                        for (int k = 0; k < c->unitCount; k++) {
                            if (!c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                            if (k == defI || hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey) <= sr) {
                                simHp[k] -= simHp[k] * 0.20;
                                if (k != defI) { hitsTaken[k]++; eo.hitMask[k] = YES; }
                            }
                        }
                    } else if (isAct && (att->flags & HF_SPLASH_FLAT)) {
                        double sr = (att->splashRadius > 200) ? (double)att->splashRadius : 800.0;
                        for (int k = 0; k < c->unitCount; k++) {
                            if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                            if (hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey) <= sr) {
                                simHp[k] -= dmg * 0.65; hitsTaken[k]++; eo.hitMask[k] = YES;
                            }
                        }
                    } else if (isAct && (att->flags & HF_ARCHER_ARROWS) && hN == 1) {
                        double iAng = atan2(ey - (double)c->posY[attI*MAX_TICKS+t-1], ex - (double)c->posX[attI*MAX_TICKS+t-1]);
                        double aD = (double)att->damage * 0.65; double offA[3] = { -0.50, 0.0, 0.50 };
                        for (int fi = 0; fi < 3; fi++) {
                            double rx = cos(iAng + offA[fi]), ry = sin(iAng + offA[fi]);
                            for (int k = 0; k < c->unitCount; k++) {
                                if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                                if (rayHitsCircle(ex, ey, rx, ry, c->posX[k*MAX_TICKS+t], c->posY[k*MAX_TICKS+t], c->units[k].radius + 35.0, 1700.0)) {
                                    simHp[k] -= aD; hitsTaken[k]++; eo.hitMask[k] = YES; break;
                                }
                            }
                        }
                        if (fabs(ex) > c->arenaHalfW - def->radius - 220.0 || fabs(ey) > c->arenaHalfH - def->radius - 220.0) simHp[defI] -= aD * 1.35;
                    } else if (isAct && (att->flags & HF_THUNDER_CHAIN)) {
                        int bN = -1; double bD = 1200.0;
                        for (int k = 0; k < c->unitCount; k++) {
                            if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                            double d = hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey);
                            if (d < bD) { bD = d; bN = k; }
                        }
                        if (bN >= 0) { simHp[bN] -= (double)att->damage * 0.75; hitsTaken[bN]++; eo.hitMask[bN] = YES; }
                    }
                    continue;
                }

                // C. КАСАНИЕ СОЮЗНИКА (УМНОЕ ИСЦЕЛЕНИЕ + БАФЫ + ТРЕНТ + КОНГ!)
                if (A->isAlly && B->isAlly) {
                    int oA = (i == c->activeIdx) ? j : ((j == c->activeIdx) ? i : -1);
                    if (oA >= 0) {
                        const S4Unit *al = &c->units[oA];
                        if (al->flags & HF_TREANT) treantB = YES;
                        if (keyHas(al->key, "rocketeer") && !simBuf[oA]) { simBuf[oA] = YES; utilScore += (double)al->damage * 1.1; }
                        // Паладин / Лягушка-Мистик: реальный приоритет спасения раненых союзников!
                        if ((actU->flags & HF_HEAL_ON_HIT) && !simHeal[oA]) {
                            simHeal[oA] = YES;
                            double miss = (double)al->maxHp - simHp[oA];
                            if (miss > 5.0) {
                                double hAmt = fmin(miss, (double)actU->damage * 1.35);
                                simHp[oA] += hAmt;
                                double hpFrac = (double)al->hp / (double)(al->maxHp > 0 ? al->maxHp : 1);
                                double urg = (hpFrac < 0.35) ? 2.10 : ((hpFrac < 0.65) ? 1.45 : 0.90);
                                utilScore += hAmt * urg;
                                if (al->flags & HF_KONG_HEAL_AOE) {
                                    double cx = c->posX[oA*MAX_TICKS+t], cy = c->posY[oA*MAX_TICKS+t];
                                    for (int e = 0; e < c->unitCount; e++) {
                                        if (c->units[e].isEnemy && c->units[e].alive && simHp[e] > 0.0 &&
                                            hypot(c->posX[e*MAX_TICKS+t] - cx, c->posY[e*MAX_TICKS+t] - cy) < 1050.0) {
                                            simHp[e] -= (double)al->damage * 1.15; hitsTaken[e]++; eo.hitMask[e] = YES;
                                        }
                                    }
                                }
                            }
                        }
                        // Баферы (Чародейка / Банши / Кузнец / Военачальник / Архонт)
                        if ((actU->flags & HF_ALLY_BUFF) && !simBuf[oA] && !al->hasEnchant) {
                            simBuf[oA] = YES;
                            double mult = keyHas(al->key, "satyr") ? 2.6 : (keyHas(actU->key, "enchantress") ? 2.1 : 1.65);
                            utilScore += (double)al->damage * mult;
                        }
                    }
                }
            }
        }
        // Отскок активного от стены
        if (t < maxTick && !actHitT[t] && !actHitT[t-1]) {
            const int32_t *pxa = c->posX + c->activeIdx * MAX_TICKS, *pya = c->posY + c->activeIdx * MAX_TICKS;
            double vx0 = pxa[t]-pxa[t-1], vy0 = pya[t]-pya[t-1], vx1 = pxa[t+1]-pxa[t], vy1 = pya[t+1]-pya[t];
            double l0 = hypot(vx0, vy0), l1 = hypot(vx1, vy1);
            if (l0 > 12.0 && l1 > 12.0 && (vx0*vx1 + vy0*vy1)/(l0*l1) < 0.88) wallB++;
        }
    }

    // === ЭФФЕКТЫ КОНЦА ХОДА ===
    // 1. Взрыв меток Мышей-Бандитов
    for (int i = 0; i < c->unitCount; i++) {
        if (miceM[i] > 0 && c->units[i].isEnemy && c->units[i].alive && simHp[i] > 0.0) {
            simHp[i] -= miceDmg[i] * (double)miceM[i]; eo.hitMask[i] = YES;
        }
    }
    // 2. Жрец (Priest): ЛЕЧИТ ВСЕХ РАНЕНЫХ СОЮЗНИКОВ В АУРЕ В КОНЦЕ ХОДА!
    if (actU->flags & HF_HEAL_AURA_END) {
        double mx = eo.endPos[c->activeIdx].x, my = eo.endPos[c->activeIdx].y;
        double hRad = (actU->splashRadius > 200) ? (double)actU->splashRadius : 920.0;
        for (int a = 0; a < c->unitCount; a++) {
            if (!c->units[a].isAlly || !c->units[a].alive || a == c->activeIdx) continue;
            if (hypot((double)eo.endPos[a].x - mx, (double)eo.endPos[a].y - my) <= hRad) {
                double miss = (double)c->units[a].maxHp - simHp[a];
                if (miss > 5.0) {
                    double hAmt = fmin(miss, (double)actU->damage * 1.25);
                    simHp[a] += hAmt;
                    double hpFrac = (double)c->units[a].hp / (double)(c->units[a].maxHp > 0 ? c->units[a].maxHp : 1);
                    utilScore += hAmt * ((hpFrac < 0.40) ? 2.0 : 1.35);
                    if (c->units[a].flags & HF_KONG_HEAL_AOE) {
                        for (int e = 0; e < c->unitCount; e++) {
                            if (c->units[e].isEnemy && c->units[e].alive && simHp[e] > 0.0 &&
                                hypot(eo.endPos[e].x - eo.endPos[a].x, eo.endPos[e].y - eo.endPos[a].y) < 1050.0) {
                                simHp[e] -= (double)c->units[a].damage * 1.15; hitsTaken[e]++; eo.hitMask[e] = YES;
                            }
                        }
                    }
                }
            }
        }
    }
    // 3. Гигант AoE в конце хода
    if (actU->flags & HF_GIANT_AOE) {
        double mx = eo.endPos[c->activeIdx].x, my = eo.endPos[c->activeIdx].y;
        double aR = (actU->splashRadius > 200) ? (double)actU->splashRadius : 760.0;
        for (int i = 0; i < c->unitCount; i++) {
            if (c->units[i].isEnemy && c->units[i].alive && simHp[i] > 0.0 &&
                hypot((double)eo.endPos[i].x - mx, (double)eo.endPos[i].y - my) <= aR) {
                simHp[i] -= (double)actU->damage * 0.75; hitsTaken[i]++; eo.hitMask[i] = YES;
            }
        }
    }
    // 4. Голем / Друид в конце хода
    if (actU->flags & HF_GOLEM_BOULDER) {
        int clE = -1; double bD = 1e9;
        for (int i = 0; i < c->unitCount; i++) {
            if (c->units[i].isEnemy && c->units[i].alive && simHp[i] > 0.0) {
                double d = hypot(eo.endPos[i].x - eo.endPos[c->activeIdx].x, eo.endPos[i].y - eo.endPos[c->activeIdx].y);
                if (d < bD) { bD = d; clE = i; }
            }
        }
        if (clE >= 0) { simHp[clE] -= (double)actU->damage * 0.85; eo.hitMask[clE] = YES; }
    }

    // === ИТОГОВАЯ ОЦЕНКА 1-ГО ХОДА ===
    int kills = 0, totalDmg = 0, totalHits = 0;
    double score = utilScore * 2.60;

    for (int i = 0; i < c->unitCount; i++) {
        eo.postHp[i] = simHp[i];
        if (!c->units[i].isEnemy || !c->units[i].alive) continue;
        double rem = simHp[i] > 0.0 ? simHp[i] : 0.0;
        double dealt = (double)c->units[i].hp - rem;
        if (dealt > 0.0) {
            totalDmg += (int)llround(dealt); totalHits += hitsTaken[i];
            double threat = 1.0 + (double)c->units[i].damage / 50.0 + (c->units[i].isNextEnemy ? 0.30 : 0.0);
            score += dealt * 2.80 * threat;
            if (simHp[i] <= 0.0) {
                kills++; eo.killedMask[i] = YES;
                double kV = (260.0 + (double)c->units[i].damage * 3.5) * (c->units[i].isNextEnemy ? 1.55 : 1.0);
                if (c->units[i].flags & HF_REVIVER) kV *= 0.78;
                score += kV - fmin((-simHp[i]) * 0.20, 40.0);
                if (c->units[i].flags & HF_DEATH_BOMB) {
                    for (int a = 0; a < c->unitCount; a++) {
                        if (c->units[a].isAlly && c->units[a].alive &&
                            hypot(eo.endPos[a].x - eo.endPos[i].x, eo.endPos[a].y - eo.endPos[i].y) < 820.0) score -= 110.0;
                    }
                }
            }
        }
    }
    if (kills >= c->totalAliveEnemies && c->totalAliveEnemies > 0) score += 500000.0;
    else if (kills >= 2) score += (double)(kills * kills) * 180.0;
    if (hitBumper && kills == 0) score *= 0.85; // Лёгкий штраф за непредсказуемый сверх-отскок от гриба
    if (totalHits == 0 && utilScore < 5.0) score -= 10000.0;

    eo.score = score; eo.netScore = score;
    eo.kills = kills; eo.totalDmg = totalDmg; eo.enemyHits = totalHits;

    // Записываем траектории ДО возможного вызова evalOpponentReply (который перезапишет posX/posY!)
    if (recOut) {
        int st = (maxTick > MAX_PATH_PTS - 2) ? (maxTick / (MAX_PATH_PTS - 2)) : 1; if (st < 1) st = 1;
        int pL = 0;
        for (int t = 0; t <= maxTick && pL < MAX_PATH_PTS; t++) if ((t % st == 0) || t == maxTick) {
            recOut->path[pL].x = c->posX[c->activeIdx*MAX_TICKS+t]; recOut->path[pL].y = c->posY[c->activeIdx*MAX_TICKS+t]; pL++;
        }
        recOut->pathLen = pL; recOut->allyPathCount = 0; recOut->enemyPathCount = 0;
        int ss = (maxTick > 44) ? (maxTick / 44) : 1; if (ss < 1) ss = 1;
        for (int u = 0; u < c->unitCount; u++) {
            if (u == c->activeIdx || !moved[u]) continue;
            if (c->units[u].isAlly && recOut->allyPathCount < 4) {
                int sl = recOut->allyPathCount++, n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) if ((t % ss == 0) || t == maxTick) { recOut->allyPaths[sl][n] = (S4Vec2Int){c->posX[u*MAX_TICKS+t], c->posY[u*MAX_TICKS+t]}; n++; }
                recOut->allyPathLens[sl] = n;
            } else if (c->units[u].isEnemy && recOut->enemyPathCount < 4) {
                int sl = recOut->enemyPathCount++, n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) if ((t % ss == 0) || t == maxTick) { recOut->enemyPaths[sl][n] = (S4Vec2Int){c->posX[u*MAX_TICKS+t], c->posY[u*MAX_TICKS+t]}; n++; }
                recOut->enemyPathLens[sl] = n;
            }
        }
    }

    // 2-ХОДОВЫЙ MINIMAX: вычитаем опасность лучшего ответного хода соперника!
    if (withReply && kills < c->totalAliveEnemies && score > -5000.0) {
        eo.oppPenalty = evalOpponentReply(c, cloned, &eo, &eo.oppReplyDmg, simCounter);
        eo.netScore = eo.score - eo.oppPenalty;
    }

    if (owns) {
        void *rem[1] = { &cid }; callCached(c->m_worldSceneRemove, c->world, rem, NULL);
        if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cloned, NULL, NULL);
    }
    return eo;
}

static void addAng(double *arr, int *cnt, int mx, double ang, double sep) {
    if (*cnt >= mx) return;
    while (ang > M_PI) ang -= 2.0 * M_PI;
    while (ang < -M_PI) ang += 2.0 * M_PI;
    for (int i = 0; i < *cnt; i++) if (fabs(atan2(sin(ang - arr[i]), cos(ang - arr[i]))) < sep) return;
    arr[(*cnt)++] = ang;
}

static S4MoveRes computeSmartMove(void) {
    S4MoveRes res = {0};
    if (!initIL2API()) { snprintf(res.status, sizeof(res.status), "Нет IL2CPP API"); return res; }
    double t0 = nowMs();
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng) { snprintf(res.status, sizeof(res.status), "Зайди в матч"); return res; }

    int16_t ownerIdx = callI16(eng, "get_OwnerIndex");
    void *uOn = callM(eng, "get_UnitOnTurn", 0, NULL, NULL);
    void *mm = fPtr(eng, "matchModel"), *ts = fPtr(eng, "turnState"), *phx = fPtr(eng, "physics");
    void *wld = phx ? fPtr(phx, "world") : NULL, *scn = phx ? fPtr(phx, "scene") : NULL;
    if (!uOn || !ts || !wld || !scn) { snprintf(res.status, sizeof(res.status), "Жду арену..."); return res; }

    S4Ctx c = {0};
    c.engine = eng; c.world = wld; c.origScene = scn; c.reusableCloneID = -1;
    c.activeRawUnit = uOn; c.activeIdx = -1; c.activeActorID = -1;
    c.arenaHalfW = 1900.0; c.arenaHalfH = 2600.0;
    c.posX = calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    c.posY = calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    if (!c.posX || !c.posY) { free(c.posX); free(c.posY); snprintf(res.status, sizeof(res.status), "Нет памяти"); return res; }

    if (mm) {
        void *tSetup = fPtr(mm, "tableSetup");
        if (tSetup) {
            int32_t tw = callInt(tSetup, "get_Width"), th = callInt(tSetup, "get_Height");
            if (tw > 1000 && tw < 20000) c.arenaHalfW = tw * 0.5;
            if (th > 1000 && th < 20000) c.arenaHalfH = th * 0.5;
        }
    }
    int16_t nextOpp0 = -1, nextOpp1 = -1;
    if (mm) {
        int32_t oppP = (ownerIdx == 0) ? 1 : 0, z0 = 0, z1 = 1;
        void *n0 = callM(mm, "GetNextUnitInInitiative", 2, (void*[2]){&oppP, &z0}, NULL);
        void *n1 = callM(mm, "GetNextUnitInInitiative", 2, (void*[2]){&oppP, &z1}, NULL);
        if (n0) nextOpp0 = callI16(n0, "get_UnitIndex");
        if (n1) nextOpp1 = callI16(n1, "get_UnitIndex");
    }

    int16_t actUid = callI16(uOn, "get_UnitIndex");
    int32_t uCnt = callInt(ts, "get_MatchUnitCount");
    for (int32_t i = 0; i <= uCnt + 3 && c.unitCount < MAX_UNITS; i++) {
        void *u = callM(ts, "GetUnitAt", 1, (void*[1]){&i}, NULL); if (!u) continue;
        int16_t uid = callI16(u, "get_UnitIndex");
        BOOL dup = NO; for (int k = 0; k < c.unitCount; k++) if (c.units[k].unitIndex == uid) { dup = YES; break; }
        if (dup) continue;

        S4Unit inf = {0};
        inf.unitIndex = uid; inf.playerIndex = callI16(u, "get_PlayerIndex");
        inf.hp = callInt(u, "get_Health"); inf.maxHp = callInt(u, "get_TotalHealth");
        inf.damage = callInt(u, "get_Damage"); inf.defence = callAttr(u, 6); inf.splashRadius = callAttr(u, 8);
        inf.mass = callInt(u, "get_Mass"); inf.radius = callInt(u, "get_Diameter") / 2;
        inf.pos = callV2(u, "get_Position");
        inf.alive = callBool(u, "get_IsAlive") && (inf.hp > 0);
        inf.playable = callBool(u, "get_IsPlayable");
        inf.isShared = callBool(u, "get_IsSharedUnit") || (!inf.playable && inf.maxHp <= 0);
        inf.isAlly = !inf.isShared && (inf.playerIndex == ownerIdx);
        inf.isEnemy = !inf.isShared && (inf.playerIndex != ownerIdx);
        inf.isNextEnemy = (inf.isEnemy && uid == nextOpp0);
        inf.isSecondEnemy = (inf.isEnemy && uid == nextOpp1);
        inf.rawUnit = u;
        il2Str(callM(u, "get_Key", 0, NULL, NULL), inf.key, sizeof(inf.key));
        inf.flags = classifyHero(inf.key);

        void *ench = callM(u, "get_Enchant", 0, NULL, NULL);
        if (ench) {
            inf.hasEnchant = YES;
            void *ek = callM(ench, "get_EnchantDescriptionKey", 0, NULL, NULL) ?: callM(ench, "get_EnchantShorthandKey", 0, NULL, NULL);
            il2Str(ek, inf.enchantKey, sizeof(inf.enchantKey));
            if (keyHas(inf.enchantKey, "poison") || keyHas(inf.enchantKey, "burn") || keyHas(inf.enchantKey, "curse")) inf.hasPoison = YES;
            if (keyHas(inf.enchantKey, "def") || keyHas(inf.enchantKey, "vuln") || keyHas(inf.enchantKey, "sorc")) inf.hasDefDown = YES;
        }
        int32_t uid32 = uid; void *act = callM(ts, "GetUnitActor", 1, (void*[1]){&uid32}, NULL);
        inf.actorID = act ? callInt(act, "get_ID") : -1;
        inf.cb = act ? callInt(act, "get_CollisionBehaviour") : 0;
        if (inf.isShared) {
            BOOL isPass = callBool(u, "get_IsPassable");
            BOOL isSol  = act ? (callBool(act, "get_IsSolid") || callBool(act, "get_IsSuperSolid")) : NO;
            inf.sharedKind = classifyShared(inf.key, isPass, isSol, inf.cb);
            if (inf.radius <= 0) inf.radius = 220;
        }
        int sl = c.unitCount++; c.units[sl] = inf;
        if (uid == actUid) { c.activeIdx = sl; c.activeActorID = inf.actorID; }
        if (inf.isEnemy && inf.alive) c.totalAliveEnemies++;
        if (inf.isAlly  && inf.alive) c.totalAliveAllies++;
    }
    if (c.activeIdx < 0 || c.activeActorID < 0 || c.totalAliveEnemies == 0) {
        free(c.posX); free(c.posY); snprintf(res.status, sizeof(res.status), "Нет цели"); return res;
    }

    void *eC = gApi.obj_get_class(eng), *wC = gApi.obj_get_class(wld), *sC = gApi.obj_get_class(scn);
    c.m_transformForce   = gApi.cls_get_method(eC, "TransformForce", 2);
    c.m_worldSceneAdd    = gApi.cls_get_method(wC, "SceneAdd", 1);
    c.m_worldSceneRemove = gApi.cls_get_method(wC, "SceneRemove", 1);
    c.m_worldRunSim      = gApi.cls_get_method(wC, "RunSimulation", 6);
    c.m_sceneClone       = gApi.cls_get_method(sC, "Clone", 0);
    c.m_sceneUpdateClone = gApi.cls_get_method(sC, "UpdateSimulationClone", 1);
    c.m_sceneDestroy     = gApi.cls_get_method(sC, "Destroy", 0);
    c.m_sceneGetActor    = gApi.cls_get_method(sC, "GetActor", 1);
    c.m_sceneClearEvents = gApi.cls_get_method(sC, "ClearLastEvents", 0);

    int32_t aid0 = c.activeActorID;
    void *origB = callCached(c.m_sceneGetActor, scn, (void*[1]){&aid0}, NULL);
    if (origB) {
        void *bC = gApi.obj_get_class(origB);
        c.m_ballGetPos     = gApi.cls_get_method(bC, "get_Position", 0);
        c.m_actorSetActive = gApi.cls_get_method(bC, "set_IsActive", 1);
    }
    if (!initShotObj(&c) || !c.m_worldRunSim) { free(c.posX); free(c.posY); snprintf(res.status, sizeof(res.status), "Нет RunSim"); return res; }

    if (c.m_sceneClone && c.m_sceneUpdateClone && c.m_worldSceneAdd) {
        BOOL okC = NO; void *rc = callCached(c.m_sceneClone, scn, NULL, &okC);
        if (okC && rc) {
            if (!*(void **)((uint8_t *)rc + 0x70)) *(void **)((uint8_t *)rc + 0x70) = *(void **)((uint8_t *)scn + 0x70);
            void *rID = callCached(c.m_worldSceneAdd, wld, (void*[1]){rc}, &okC);
            if (okC && rID) { c.reusableClone = rc; c.reusableCloneID = *(int32_t *)gApi.unbox(rID); c.canReuseClone = YES; }
        }
    }

    S4Vec2Int actP = c.units[c.activeIdx].pos;
    int simCnt = 0;
    if (c.canReuseClone && c.m_ballGetPos) {
        evaluateMove(&c, atan2(-actP.y, -actP.x), NO, NULL, &simCnt);
        callCached(c.m_sceneUpdateClone, c.reusableClone, (void*[1]){scn}, NULL);
        void *bA = callCached(c.m_sceneGetActor, c.reusableClone, (void*[1]){&aid0}, NULL);
        BOOL okP = NO; void *rp = bA ? callCached(c.m_ballGetPos, bA, NULL, &okP) : NULL;
        if (!okP || !rp) c.canReuseClone = NO;
        else { S4Vec2Int pr = *(S4Vec2Int *)gApi.unbox(rp); if (abs(pr.x - actP.x) > 4 || abs(pr.y - actP.y) > 4) c.canReuseClone = NO; }
    }

    // === ЭТАП 1: БИЛЬЯРД + РИКОШЕТЫ + 360° КАЖДЫЕ 1.5° (240 ЛУЧЕЙ) ===
    double cands[420]; int nC = 0;
    double eW = c.arenaHalfW - c.units[c.activeIdx].radius, eH = c.arenaHalfH - c.units[c.activeIdx].radius;
    for (int e = 0; e < c.unitCount; e++) {
        if (!c.units[e].isEnemy || !c.units[e].alive) continue;
        double ex = c.units[e].pos.x, ey = c.units[e].pos.y, aE = atan2(ey - actP.y, ex - actP.x);
        addAng(cands, &nC, 420, aE, 0.012);
        addAng(cands, &nC, 420, aE + 0.045, 0.012); addAng(cands, &nC, 420, aE - 0.045, 0.012);
        double mx[4] = { -2*eW-ex, 2*eW-ex, ex, ex }, my[4] = { ey, ey, -2*eH-ey, 2*eH-ey };
        for (int w = 0; w < 4; w++) addAng(cands, &nC, 420, atan2(my[w] - actP.y, mx[w] - actP.x), 0.012);
        double hDE = c.units[c.activeIdx].radius + c.units[e].radius;
        for (int a = 0; a < c.unitCount; a++) {
            if (!c.units[a].isAlly || !c.units[a].alive || a == c.activeIdx) continue;
            double dx = c.units[a].pos.x - ex, dy = c.units[a].pos.y - ey, d = hypot(dx, dy);
            if (d > 10.0) addAng(cands, &nC, 420, atan2((ey - dy/d*hDE) - actP.y, (ex - dx/d*hDE) - actP.x), 0.012);
        }
    }
    for (int a = 0; a < c.unitCount; a++) {
        if (!c.units[a].isAlly || !c.units[a].alive || a == c.activeIdx) continue;
        double ax = c.units[a].pos.x, ay = c.units[a].pos.y;
        addAng(cands, &nC, 420, atan2(ay - actP.y, ax - actP.x), 0.012);
        double hDA = c.units[c.activeIdx].radius + c.units[a].radius;
        for (int e = 0; e < c.unitCount; e++) {
            if (!c.units[e].isEnemy || !c.units[e].alive) continue;
            double dx = c.units[e].pos.x - ax, dy = c.units[e].pos.y - ay, d = hypot(dx, dy);
            if (d > 10.0) addAng(cands, &nC, 420, atan2((ay - dy/d*hDA) - actP.y, (ax - dx/d*hDA) - actP.x), 0.012);
        }
    }
    for (int k = 0; k < 240; k++) addAng(cands, &nC, 420, (double)k * 1.5 * M_PI / 180.0, 0.012);

    double topS[8], topA[8]; for (int t = 0; t < 8; t++) { topS[t] = -1e9; topA[t] = 0; }
    for (int i = 0; i < nC; i++) {
        if (i >= 240 && nowMs() - t0 > 460.0) break;
        S4Eval eo = evaluateMove(&c, cands[i], NO, NULL, &simCnt);
        for (int t = 0; t < 8; t++) {
            if (eo.score > topS[t]) {
                BOOL nr = NO; for (int p = 0; p < t; p++) if (fabs(atan2(sin(cands[i]-topA[p]), cos(cands[i]-topA[p]))) < 0.06) { nr = YES; break; }
                if (!nr) { for (int s = 7; s > t; s--) { topS[s] = topS[s-1]; topA[s] = topA[s-1]; } topS[t] = eo.score; topA[t] = cands[i]; }
                break;
            }
        }
    }

    // === ЭТАП 2: ЗУМ ПО ТОП-8 ПИКАМ (±0.9°, ШАГ 0.18°) -> ОТБОР ТОП-5 РАЗНЫХ ХОДОВ ===
    double finA[5], finS[5]; for (int k = 0; k < 5; k++) { finA[k] = topA[0]; finS[k] = -1e9; }
    for (int t = 0; t < 8; t++) {
        if (topS[t] <= -1e8) continue;
        double pkA = topA[t], pkS = topS[t];
        for (int st = -5; st <= 5; st++) {
            if (st == 0 || nowMs() - t0 > 720.0) continue;
            double ang = topA[t] + (double)st * (0.18 * M_PI / 180.0);
            S4Eval eo = evaluateMove(&c, ang, NO, NULL, &simCnt);
            if (eo.score > pkS) { pkS = eo.score; pkA = ang; }
        }
        for (int k = 0; k < 5; k++) {
            if (pkS > finS[k]) {
                BOOL nr = NO; for (int p = 0; p < k; p++) if (fabs(atan2(sin(pkA-finA[p]), cos(pkA-finA[p]))) < 0.05) { nr = YES; break; }
                if (!nr) { for (int s = 4; s > k; s--) { finS[s] = finS[s-1]; finA[s] = finA[s-1]; } finS[k] = pkS; finA[k] = pkA; }
                break;
            }
        }
    }

    // === ЭТАП 3: УМНЫЙ 2-ХОДОВЫЙ MINIMAX ПО ТОП-5 КАНДИДАТАМ (УЧИТЫВАЕМ ОТВЕТ ВРАГА!) ===
    double bestNet = -1e9, bestAng = finA[0];
    for (int k = 0; k < 5; k++) {
        if (finS[k] <= -1e8) continue;
        if (k > 0 && nowMs() - t0 > 1050.0) break;
        // Мини-стабилизация угла (±0.04°) перед оценкой ответа
        double locA = finA[k], locBest = -1e9;
        for (int st = -2; st <= 2; st++) {
            double ang = finA[k] + (double)st * (0.04 * M_PI / 180.0);
            S4Eval e1 = evaluateMove(&c, ang, NO, NULL, &simCnt);
            if (e1.score > locBest) { locBest = e1.score; locA = ang; }
        }
        S4Eval e2 = evaluateMove(&c, locA, YES, NULL, &simCnt);
        if (e2.netScore > bestNet) { bestNet = e2.netScore; bestAng = locA; }
    }

    // Финальный прогон чемпиона с записью траекторий
    S4Eval finalEo = evaluateMove(&c, bestAng, YES, &res, &simCnt);

    if (c.reusableCloneID >= 0 && c.m_worldSceneRemove) callCached(c.m_worldSceneRemove, wld, (void*[1]){&c.reusableCloneID}, NULL);
    if (c.reusableClone && c.m_sceneDestroy) callCached(c.m_sceneDestroy, c.reusableClone, NULL, NULL);
    free(c.posX); free(c.posY);

    res.ok = YES; res.bestAngle = bestAng; res.bestScore = finalEo.netScore;
    res.kills = finalEo.kills; res.totalDmg = finalEo.totalDmg; res.enemyHits = finalEo.enemyHits;
    res.allyComboHits = finalEo.allyComboHits; res.oppReplyDmg = finalEo.oppReplyDmg; res.simCount = simCnt;
    res.ownerIdx = ownerIdx; res.activeIdx = c.activeIdx; res.unitCount = c.unitCount;
    memcpy(res.units, c.units, sizeof(res.units));
    memcpy(res.killedMask, finalEo.killedMask, sizeof(res.killedMask));
    memcpy(res.hitMask, finalEo.hitMask, sizeof(res.hitMask));
    memcpy(res.allyComboMask, finalEo.allyComboMask, sizeof(res.allyComboMask));

    snprintf(res.status, sizeof(res.status), "%s | Уб:%d Ур:%d Отв:-%d | %dсл %.0fмс",
             c.units[c.activeIdx].key, finalEo.kills, finalEo.totalDmg, finalEo.oppReplyDmg, simCnt, nowMs() - t0);
    return res;
}

// ================= ЭМУЛЯЦИЯ СВАЙПА И ИНТЕРФЕЙС =================
@interface S4FakeTouch : UITouch
@property (nonatomic, assign) CGPoint s4Loc, s4Prev;
@property (nonatomic, assign) UITouchPhase s4Phase;
@property (nonatomic, assign) NSTimeInterval s4Time;
@property (nonatomic, weak) UIWindow *s4Win; @property (nonatomic, weak) UIView *s4View;
@end
@implementation S4FakeTouch
- (CGPoint)locationInView:(UIView *)v { return (!v || !self.s4Win) ? self.s4Loc : [v convertPoint:self.s4Loc fromView:self.s4Win]; }
- (CGPoint)previousLocationInView:(UIView *)v { return (!v || !self.s4Win) ? self.s4Prev : [v convertPoint:self.s4Prev fromView:self.s4Win]; }
- (UITouchPhase)phase { return self.s4Phase; } - (NSTimeInterval)timestamp { return self.s4Time; }
- (NSUInteger)tapCount { return 1; } - (UIWindow *)window { return self.s4Win; } - (UIView *)view { return self.s4View; }
- (UITouchType)type { return UITouchTypeDirect; } - (CGFloat)majorRadius { return 16.0; }
- (CGFloat)majorRadiusTolerance { return 5.0; } - (CGFloat)force { return 0.0; } - (CGFloat)maximumPossibleForce { return 0.0; }
@end

@interface S4FakeEvent : UIEvent
@property (nonatomic, strong) NSSet<UITouch *> *s4Touches;
@property (nonatomic, assign) NSTimeInterval s4Time;
@end
@implementation S4FakeEvent
- (UIEventType)type { return UIEventTypeTouches; } - (UIEventSubtype)subtype { return UIEventSubtypeNone; }
- (NSTimeInterval)timestamp { return self.s4Time; } - (NSSet<UITouch *> *)allTouches { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForWindow:(UIWindow *)w { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForView:(UIView *)v { return self.s4Touches; }
- (NSArray<UITouch *> *)coalescedTouchesForTouch:(UITouch *)t { return t ? @[t] : @[]; }
- (NSArray<UITouch *> *)predictedTouchesForTouch:(UITouch *)t { return @[]; }
@end

@interface S4PassView : UIView
@end
@implementation S4PassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *h = [super hitTest:p withEvent:e]; return (h == self) ? nil : h; }
@end

@interface S4GodBot : NSObject
@property (nonatomic, strong) S4PassView *overlay;
@property (nonatomic, strong) CAShapeLayer *pathLayer, *allyPathLayer, *enemyPathLayer, *dotLayer, *killLayer, *allyLayer;
@property (nonatomic, strong) UIButton *goBtn, *lineBtn, *cfgBtn, *autoPlayBtn;
@property (nonatomic, strong) UILabel *statusLbl; @property (nonatomic, strong) UIView *panel;
@property (nonatomic, weak) UIWindow *gameWindow; @property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL busy, autoPlay; @property (nonatomic, assign) int16_t lastAutoTurnID;
@end

static IMP gOrigSendEvent = NULL;
@implementation S4GodBot
+ (instancetype)shared { static S4GodBot *s = nil; static dispatch_once_t o; dispatch_once(&o, ^{ s = [S4GodBot new]; }); return s; }
- (instancetype)init { if (self = [super init]) { _autoPlay = NO; _lastAutoTurnID = -999; } return self; }

- (UIButton *)mkBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s bg:(UIColor *)c {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem]; b.frame = f;
    [b setTitle:t forState:UIControlStateNormal]; [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5]; b.backgroundColor = c; b.layer.cornerRadius = 8;
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside]; return b;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.gameWindow = win;
    self.overlay = [[S4PassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    self.enemyPathLayer = [CAShapeLayer layer]; self.enemyPathLayer.fillColor = UIColor.clearColor.CGColor;
    self.enemyPathLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.55 blue:0.1 alpha:0.85].CGColor;
    self.enemyPathLayer.lineWidth = 2.2; self.enemyPathLayer.lineDashPattern = @[@5, @4];
    [self.overlay.layer addSublayer:self.enemyPathLayer];

    self.allyPathLayer = [CAShapeLayer layer]; self.allyPathLayer.fillColor = UIColor.clearColor.CGColor;
    self.allyPathLayer.strokeColor = [UIColor colorWithRed:0.15 green:0.88 blue:1.0 alpha:0.9].CGColor;
    self.allyPathLayer.lineWidth = 2.6; self.allyPathLayer.lineDashPattern = @[@6, @3];
    [self.overlay.layer addSublayer:self.allyPathLayer];

    self.pathLayer = [CAShapeLayer layer]; self.pathLayer.fillColor = UIColor.clearColor.CGColor;
    self.pathLayer.strokeColor = [UIColor colorWithRed:0.15 green:1.0 blue:0.35 alpha:0.96].CGColor;
    self.pathLayer.lineWidth = 3.2; self.pathLayer.lineCap = kCALineCapRound; self.pathLayer.lineJoin = kCALineJoinRound;
    [self.overlay.layer addSublayer:self.pathLayer];

    self.killLayer = [CAShapeLayer layer]; self.killLayer.fillColor = [UIColor colorWithRed:1.0 green:0.15 blue:0.15 alpha:0.25].CGColor;
    self.killLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.2 blue:0.2 alpha:0.95].CGColor; self.killLayer.lineWidth = 2.6;
    [self.overlay.layer addSublayer:self.killLayer];

    self.allyLayer = [CAShapeLayer layer]; self.allyLayer.fillColor = [UIColor colorWithRed:0.1 green:0.85 blue:1.0 alpha:0.2].CGColor;
    self.allyLayer.strokeColor = [UIColor colorWithRed:0.1 green:0.88 blue:1.0 alpha:0.95].CGColor; self.allyLayer.lineWidth = 2.4;
    [self.overlay.layer addSublayer:self.allyLayer];

    self.dotLayer = [CAShapeLayer layer]; self.dotLayer.fillColor = [UIColor colorWithRed:1.0 green:0.85 blue:0.1 alpha:0.95].CGColor;
    self.dotLayer.strokeColor = UIColor.blackColor.CGColor; self.dotLayer.lineWidth = 1.2;
    [self.overlay.layer addSublayer:self.dotLayer];

    CGFloat w = win.bounds.size.width;
    self.goBtn = [self mkBtn:@"ХОД" frame:CGRectMake(w-154,52,52,30) sel:@selector(onTapGo) bg:[UIColor colorWithRed:0.1 green:0.72 blue:0.28 alpha:0.95]];
    self.goBtn.layer.cornerRadius = 15; [self.overlay addSubview:self.goBtn];
    self.lineBtn = [self mkBtn:@"ЛИН" frame:CGRectMake(w-98,52,50,30) sel:@selector(onTapLine) bg:[UIColor colorWithRed:0.15 green:0.48 blue:0.88 alpha:0.95]];
    self.lineBtn.layer.cornerRadius = 15; [self.overlay addSubview:self.lineBtn];
    self.cfgBtn = [self mkBtn:@"⚙" frame:CGRectMake(w-44,52,30,30) sel:@selector(togglePanel) bg:[UIColor colorWithWhite:0.14 alpha:0.9]];
    self.cfgBtn.layer.cornerRadius = 15; [self.overlay addSubview:self.cfgBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w-294,86,280,20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter; self.statusLbl.layer.cornerRadius = 6; self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"GOD-AI v7 (2-Ply Smart AI)";
    [self.overlay addSubview:self.statusLbl];

    self.panel = [[UIView alloc] initWithFrame:CGRectMake(w-210,112,196,74)];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92]; self.panel.layer.cornerRadius = 12; self.panel.hidden = YES;
    [self.overlay addSubview:self.panel];
    self.autoPlayBtn = [self mkBtn:@"Авто-бой: ВЫКЛ" frame:CGRectMake(10,10,176,28) sel:@selector(toggleAutoPlay) bg:[UIColor colorWithWhite:0.25 alpha:1.0]];
    [self.panel addSubview:self.autoPlayBtn];
    [self.panel addSubview:[self mkBtn:@"Скрыть линии" frame:CGRectMake(10,44,176,22) sel:@selector(clearLines) bg:[UIColor colorWithWhite:0.18 alpha:1.0]]];

    [NSTimer scheduledTimerWithTimeInterval:0.8 repeats:YES block:^(NSTimer *t) { [self autoPlayTick]; }];
}

- (void)togglePanel { self.panel.hidden = !self.panel.hidden; }
- (void)clearLines { self.pathLayer.path = NULL; self.allyPathLayer.path = NULL; self.enemyPathLayer.path = NULL; self.dotLayer.path = NULL; self.killLayer.path = NULL; self.allyLayer.path = NULL; }
- (void)toggleAutoPlay {
    self.autoPlay = !self.autoPlay;
    [self.autoPlayBtn setTitle:(self.autoPlay ? @"Авто-бой: ВКЛ" : @"Авто-бой: ВЫКЛ") forState:UIControlStateNormal];
    self.autoPlayBtn.backgroundColor = self.autoPlay ? [UIColor colorWithRed:0.82 green:0.32 blue:0.12 alpha:1.0] : [UIColor colorWithWhite:0.25 alpha:1.0];
}
- (void)recordTouch:(UIEvent *)ev window:(UIWindow *)win {
    if (!self.overlay) return;
    for (UITouch *t in [ev touchesForWindow:win]) if (t.phase == UITouchPhaseBegan && t.view && ![t.view isDescendantOfView:self.overlay]) { self.gameWindow = win; self.gameView = t.view; break; }
}
- (UIView *)findUnityViewIn:(UIView *)r {
    if ([NSStringFromClass([r class]) containsString:@"Unity"]) return r;
    for (UIView *s in r.subviews) { UIView *f = [self findUnityViewIn:s]; if (f) return f; }
    return nil;
}
- (void)autoPlayTick {
    if (!self.autoPlay || self.busy || !initIL2API()) return;
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng) { self.lastAutoTurnID = -999; return; }
    if (!callBool(eng, "get_IsOwnerOnTurn")) return;
    int16_t tid = callI16(eng, "get_TurnID"); if (tid == self.lastAutoTurnID) return;
    self.lastAutoTurnID = tid;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.autoPlay && !self.busy) [self runMove:YES];
    });
}
- (void)onTapGo { [self runMove:YES]; }
- (void)onTapLine { [self runMove:NO]; }

- (void)runMove:(BOOL)doSwipe {
    if (self.busy || !self.gameWindow) return;
    self.busy = YES; self.statusLbl.text = @"Думаю на 2 хода...";
    dispatch_async(dispatch_get_main_queue(), ^{
        S4MoveRes r = computeSmartMove();
        self.statusLbl.text = [NSString stringWithUTF8String:r.status];
        if (!r.ok) { self.busy = NO; return; }
        S4Proj pr = buildProj(r.ownerIdx, self.overlay.bounds.size);
        [self drawRes:r proj:pr];
        if (doSwipe) [self doSwipe:r proj:pr]; else self.busy = NO;
    });
}

- (void)drawRes:(S4MoveRes)r proj:(S4Proj)pr {
    [self clearLines];
    UIBezierPath *bp=[UIBezierPath bezierPath], *abp=[UIBezierPath bezierPath], *ebp=[UIBezierPath bezierPath];
    UIBezierPath *dp=[UIBezierPath bezierPath], *kp=[UIBezierPath bezierPath], *ap=[UIBezierPath bezierPath];
    for (int i = 0; i < r.pathLen; i++) {
        CGPoint pt = physToScreen(pr, r.path[i]);
        if (i == 0) { [bp moveToPoint:pt]; [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x-5,pt.y-5,10,10)]]; }
        else [bp addLineToPoint:pt];
        if (i == r.pathLen - 1) [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x-6,pt.y-6,12,12)]];
    }
    for (int s = 0; s < r.allyPathCount; s++) for (int i = 0; i < r.allyPathLens[s]; i++) { CGPoint pt = physToScreen(pr, r.allyPaths[s][i]); if (i==0) [abp moveToPoint:pt]; else [abp addLineToPoint:pt]; }
    for (int s = 0; s < r.enemyPathCount; s++) for (int i = 0; i < r.enemyPathLens[s]; i++) { CGPoint pt = physToScreen(pr, r.enemyPaths[s][i]); if (i==0) [ebp moveToPoint:pt]; else [ebp addLineToPoint:pt]; }
    for (int i = 0; i < r.unitCount; i++) {
        if (!r.units[i].alive) continue;
        if (r.units[i].isEnemy && (r.hitMask[i] || r.killedMask[i])) {
            CGPoint ep = physToScreen(pr, r.units[i].pos); CGFloat rad = r.killedMask[i] ? 22.0 : 16.0;
            [kp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(ep.x-rad, ep.y-rad, rad*2, rad*2)]];
            if (r.killedMask[i]) { [kp moveToPoint:CGPointMake(ep.x-9,ep.y-9)]; [kp addLineToPoint:CGPointMake(ep.x+9,ep.y+9)]; [kp moveToPoint:CGPointMake(ep.x+9,ep.y-9)]; [kp addLineToPoint:CGPointMake(ep.x-9,ep.y+9)]; }
        } else if (r.units[i].isAlly && r.allyComboMask[i]) {
            CGPoint pp = physToScreen(pr, r.units[i].pos);
            [ap appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pp.x-19, pp.y-19, 38, 38)]];
        }
    }
    self.pathLayer.path = bp.CGPath; self.allyPathLayer.path = abp.CGPath; self.enemyPathLayer.path = ebp.CGPath;
    self.dotLayer.path = dp.CGPath; self.killLayer.path = kp.CGPath; self.allyLayer.path = ap.CGPath;
}

- (void)doSwipe:(S4MoveRes)r proj:(S4Proj)pr {
    UIView *tv = self.gameView ?: [self findUnityViewIn:self.gameWindow] ?: self.gameWindow.rootViewController.view;
    if (!tv) { self.busy = NO; return; }
    S4Vec2Int w0 = {0, 0}, w1 = { (int32_t)llround(-cos(r.bestAngle)*1650.0), (int32_t)llround(-sin(r.bestAngle)*1650.0) };
    CGPoint sp = physToScreen(pr, w0), ep = physToScreen(pr, w1);
    CGRect b = self.gameWindow.bounds;
    double vx = ep.x - sp.x, vy = ep.y - sp.y, vl = hypot(vx, vy);
    if (vl < 60.0) { double fl = (r.ownerIdx==1)?-1.0:1.0; vx = -cos(r.bestAngle)*fl*160.0; vy = sin(r.bestAngle)*fl*160.0; sp = CGPointMake(b.size.width*0.5, b.size.height*0.5); }
    else if (vl > 175.0) { vx *= 175.0/vl; vy *= 175.0/vl; }
    double sx = 1.0, sy = 1.0;
    if (sp.x + vx < 22.0 && vx < -1e-6) sx = (22.0 - sp.x) / vx;
    if (sp.x + vx > b.size.width - 22.0 && vx > 1e-6) sx = (b.size.width - 22.0 - sp.x) / vx;
    if (sp.y + vy < 125.0 && vy < -1e-6) sy = (125.0 - sp.y) / vy;
    if (sp.y + vy > b.size.height - 165.0 && vy > 1e-6) sy = (b.size.height - 165.0 - sp.y) / vy;
    double sc = fmin(1.0, fmin(sx, sy)); if (sc > 0.35 && sc < 1.0) { vx *= sc; vy *= sc; }
    ep = CGPointMake(sp.x + (CGFloat)vx, sp.y + (CGFloat)vy);

    S4FakeTouch *t = [S4FakeTouch new]; t.s4Win = self.gameWindow; t.s4View = tv; t.s4Loc = sp; t.s4Prev = sp;
    t.s4Phase = UITouchPhaseBegan; t.s4Time = CACurrentMediaTime();
    NSSet *set = [NSSet setWithObject:t]; S4FakeEvent *ev = [S4FakeEvent new]; ev.s4Touches = set; ev.s4Time = t.s4Time;
    [tv touchesBegan:set withEvent:ev];

    __block int step = 0; const int tot = 18;
    [NSTimer scheduledTimerWithTimeInterval:0.016 repeats:YES block:^(NSTimer *tm) {
        step++; CGFloat f = (CGFloat)step / (CGFloat)tot;
        t.s4Prev = t.s4Loc; t.s4Loc = CGPointMake(sp.x + (ep.x - sp.x)*f, sp.y + (ep.y - sp.y)*f);
        t.s4Time = CACurrentMediaTime(); ev.s4Time = t.s4Time;
        if (step < tot) { t.s4Phase = UITouchPhaseMoved; [tv touchesMoved:set withEvent:ev]; }
        else {
            t.s4Phase = UITouchPhaseEnded; [tv touchesEnded:set withEvent:ev]; [tm invalidate]; self.busy = NO;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self clearLines]; });
        }
    }];
}
@end

static void swizzled_sendEvent(id self, SEL _cmd, UIEvent *e) {
    if (e.type == UIEventTypeTouches) [[S4GodBot shared] recordTouch:e window:(UIWindow *)self];
    ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, e);
}
static UIWindow *getActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}
__attribute__((constructor))
static void initS4GodBot(void) {
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    if (m) gOrigSendEvent = method_setImplementation(m, (IMP)swizzled_sendEvent);
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = getActiveWindow();
            if (w) { [[S4GodBot shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
