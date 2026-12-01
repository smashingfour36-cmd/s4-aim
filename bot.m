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

// ================= IL2CPP API =================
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

typedef struct {
    fn_domain_get domain_get;
    fn_thread_attach thread_attach;
    fn_domain_get_assemblies get_assemblies;
    fn_assembly_get_image asm_image;
    fn_image_get_name img_name;
    fn_class_from_name cls_from_name;
    fn_obj_get_class obj_get_class;
    fn_cls_get_name cls_get_name;
    fn_cls_get_method cls_get_method;
    fn_cls_get_field cls_get_field;
    fn_field_get_value field_get_value;
    fn_runtime_invoke invoke;
    fn_object_unbox unbox;
    fn_object_new object_new;

    void *m_getEngine;
    void *m_physToView;
    void *m_camGetMain;
    void *m_camGetAll;
    void *m_camWorldToScreen;
    void *m_scrW;
    void *m_scrH;
    void *c_shotStartData;
    void *m_shotStartCtor;
    void *c_vec2iBase;
    void *m_vec2iCtor;
} IL2API;

static IL2API gApi = {0};

static double nowMs(void) {
    static mach_timebase_info_data_t tb = {0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

static void *findImage(const char *dllName) {
    void *dom = gApi.domain_get();
    if (!dom) return NULL;
    size_t cnt = 0;
    void **asms = gApi.get_assemblies(dom, &cnt);
    for (size_t i = 0; i < cnt; i++) {
        void *img = gApi.asm_image(asms[i]);
        if (!img) continue;
        const char *nm = gApi.img_name(img);
        if (nm && strcasecmp(nm, dllName) == 0) return img;
    }
    return NULL;
}

static BOOL initIL2API(void) {
    if (gApi.m_getEngine) return YES;
    void *h = dlsym(RTLD_DEFAULT, "il2cpp_domain_get") ? RTLD_DEFAULT : NULL;
    if (!h) {
        uint32_t cnt = _dyld_image_count();
        for (uint32_t i = 0; i < cnt; i++) {
            const char *nm = _dyld_get_image_name(i);
            if (nm && strstr(nm, "UnityFramework")) {
                void *cand = dlopen(nm, RTLD_LAZY | RTLD_NOLOAD);
                if (cand && dlsym(cand, "il2cpp_domain_get")) { h = cand; break; }
            }
        }
    }
    if (!h) return NO;

    gApi.domain_get      = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach   = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies  = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image       = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name        = dlsym(h, "il2cpp_image_get_name");
    gApi.cls_from_name   = dlsym(h, "il2cpp_class_from_name");
    gApi.obj_get_class   = dlsym(h, "il2cpp_object_get_class");
    gApi.cls_get_name    = dlsym(h, "il2cpp_class_get_name");
    gApi.cls_get_method  = dlsym(h, "il2cpp_class_get_method_from_name");
    gApi.cls_get_field   = dlsym(h, "il2cpp_class_get_field_from_name");
    gApi.field_get_value = dlsym(h, "il2cpp_field_get_value");
    gApi.invoke          = dlsym(h, "il2cpp_runtime_invoke");
    gApi.unbox           = dlsym(h, "il2cpp_object_unbox");
    gApi.object_new      = dlsym(h, "il2cpp_object_new");

    if (!gApi.domain_get || !gApi.get_assemblies || !gApi.asm_image ||
        !gApi.cls_from_name || !gApi.obj_get_class || !gApi.cls_get_method ||
        !gApi.invoke || !gApi.unbox || !gApi.object_new) return NO;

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
            gApi.m_camGetMain       = gApi.cls_get_method(camC, "get_main", 0);
            gApi.m_camGetAll        = gApi.cls_get_method(camC, "get_allCameras", 0);
            gApi.m_camWorldToScreen = gApi.cls_get_method(camC, "WorldToScreenPoint", 1);
        }
        void *scrC = gApi.cls_from_name(uCore, "UnityEngine", "Screen");
        if (scrC) {
            gApi.m_scrW = gApi.cls_get_method(scrC, "get_width", 0);
            gApi.m_scrH = gApi.cls_get_method(scrC, "get_height", 0);
        }
    }
    return gApi.m_getEngine != NULL;
}

static void *callM(void *obj, const char *name, int argc, void **args, BOOL *ok) {
    if (ok) *ok = NO;
    if (!obj) return NULL;
    void *cls = gApi.obj_get_class(obj);
    if (!cls) return NULL;
    void *m = gApi.cls_get_method(cls, name, argc);
    if (!m) return NULL;
    void *exc = NULL;
    void *ret = gApi.invoke(m, obj, args, &exc);
    if (exc) return NULL;
    if (ok) *ok = YES;
    return ret;
}

static void *callCached(void *m, void *obj, void **args, BOOL *ok) {
    if (ok) *ok = NO;
    if (!m) return NULL;
    void *exc = NULL;
    void *ret = gApi.invoke(m, obj, args, &exc);
    if (exc) return NULL;
    if (ok) *ok = YES;
    return ret;
}

static int32_t callInt(void *obj, const char *name) {
    BOOL ok = NO;
    void *r = callM(obj, name, 0, NULL, &ok);
    return (ok && r) ? *(int32_t *)gApi.unbox(r) : 0;
}

static int16_t callInt16(void *obj, const char *name) {
    BOOL ok = NO;
    void *r = callM(obj, name, 0, NULL, &ok);
    return (ok && r) ? *(int16_t *)gApi.unbox(r) : 0;
}

static uint8_t callByte(void *obj, const char *name) {
    BOOL ok = NO;
    void *r = callM(obj, name, 0, NULL, &ok);
    return (ok && r) ? *(uint8_t *)gApi.unbox(r) : 0;
}

static BOOL callBool(void *obj, const char *name) {
    BOOL ok = NO;
    void *r = callM(obj, name, 0, NULL, &ok);
    return (ok && r) ? (*(uint8_t *)gApi.unbox(r) != 0) : NO;
}

static S4Vec2Int callVec2(void *obj, const char *name) {
    S4Vec2Int z = {0, 0};
    BOOL ok = NO;
    void *r = callM(obj, name, 0, NULL, &ok);
    return (ok && r) ? *(S4Vec2Int *)gApi.unbox(r) : z;
}

static int32_t callAttrVal(void *unitObj, uint8_t attrType) {
    void *args[1] = { &attrType };
    BOOL ok = NO;
    void *r = callM(unitObj, "GetAttributeValue", 1, args, &ok);
    return (ok && r) ? *(int32_t *)gApi.unbox(r) : 0;
}

static void *readFieldPtr(void *obj, const char *fname) {
    if (!obj || !gApi.cls_get_field || !gApi.field_get_value) return NULL;
    void *cls = gApi.obj_get_class(obj);
    void *f = cls ? gApi.cls_get_field(cls, fname) : NULL;
    if (!f) return NULL;
    void *val = NULL;
    gApi.field_get_value(obj, f, &val);
    return val;
}

static void il2StrToC(void *strObj, char *buf, size_t maxLen) {
    buf[0] = '\0';
    if (!strObj) return;
    int32_t len = *(int32_t *)((uint8_t *)strObj + 0x10);
    if (len <= 0) return;
    if ((size_t)len >= maxLen) len = (int32_t)(maxLen - 1);
    const uint16_t *chars = (const uint16_t *)((uint8_t *)strObj + 0x14);
    for (int32_t i = 0; i < len; i++) {
        uint16_t c = chars[i];
        buf[i] = (c < 128) ? (char)c : '?';
    }
    buf[len] = '\0';
}

static BOOL keyHas(const char *key, const char *sub) {
    if (!key || !sub) return NO;
    return strcasestr(key, sub) != NULL;
}

// Чтение живого TurnInput.force напрямую из engine->turnState->turnInput для замкнутой доводки прицела!
static BOOL readLiveEngineAimForce(S4Vec2Int *outForce) {
    if (!outForce || !gApi.m_getEngine) return NO;
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng) return NO;
    void *ts = readFieldPtr(eng, "turnState");
    if (!ts) return NO;
    void *ti = *(void **)((uint8_t *)ts + 0x28);
    if (!ti) ti = callM(ts, "get_TurnInput", 0, NULL, NULL);
    if (!ti) return NO;
    S4Vec2Int fv = *(S4Vec2Int *)((uint8_t *)ti + 0x40);
    if (fv.x == 0 && fv.y == 0) fv = callVec2(ti, "get_Force");
    if (fv.x != 0 || fv.y != 0) {
        *outForce = fv;
        return YES;
    }
    return NO;
}

// ================= ПОЛНАЯ МАТРИЦА 75+ ГЕРОЕВ И ВСЕХ КАРТ =================
#define MAX_UNITS 28
#define MAX_STEP_TICKS 320
#define MAX_PATH_PTS 96

enum {
    HF_BARBARIAN     = 1u << 0,
    HF_GOBLIN        = 1u << 1,
    HF_WALL_BONUS    = 1u << 2,
    HF_BERSERKER     = 1u << 3,
    HF_ASSASSIN      = 1u << 4,
    HF_TREANT        = 1u << 5,
    HF_GIANT_AOE     = 1u << 6,
    HF_SPLASH_FLAT   = 1u << 7,
    HF_WIZARD_PCT    = 1u << 8,
    HF_ARCHER_ARROWS = 1u << 9,
    HF_POISON_DOT    = 1u << 10,
    HF_DEF_DOWN      = 1u << 11,
    HF_ATK_DOWN      = 1u << 12,
    HF_ALLY_HEAL     = 1u << 13,
    HF_ALLY_BUFF     = 1u << 14,
    HF_GENIE_PCT     = 1u << 15,
    HF_ENCH_KILLER   = 1u << 16,
    HF_VAMPIRE       = 1u << 17,
    HF_YETI_RAMP     = 1u << 18,
    HF_FIRST_STRIKE  = 1u << 19,
    HF_CHAIN_BURST   = 1u << 20,
    HF_KNIGHT_SHIELD = 1u << 21,
    HF_REVIVER       = 1u << 22,
    HF_DEATH_BOMB    = 1u << 23,
    HF_GO_THROUGH    = 1u << 24,
    HF_KONG_HEAL_AOE = 1u << 25,
    HF_ROCKETEER     = 1u << 26,
    HF_MULTI_DMG     = 1u << 27
};

enum {
    SHARED_NEUTRAL = 0,
    SHARED_BUMPER  = 1,
    SHARED_HAZARD  = 2,
    SHARED_BUFF    = 3
};

static uint32_t classifyHeroKey(const char *k) {
    uint32_t f = 0;
    if (!k || !k[0]) return 0;
    if (keyHas(k, "barbarian")) f |= HF_BARBARIAN;
    if (keyHas(k, "goblin") && !keyHas(k, "firegoblin")) f |= HF_GOBLIN;
    if (keyHas(k, "dragonkid") || keyHas(k, "guardian") || keyHas(k, "echo")) f |= HF_WALL_BONUS;
    if (keyHas(k, "berserker")) f |= HF_BERSERKER;
    if (keyHas(k, "assassin"))  f |= HF_ASSASSIN;
    if (keyHas(k, "treant"))    f |= HF_TREANT;
    if (keyHas(k, "giant") || keyHas(k, "golem") || keyHas(k, "klausy")) f |= HF_GIANT_AOE;
    if (keyHas(k, "wizard"))    f |= HF_WIZARD_PCT;
    if (keyHas(k, "orc") || keyHas(k, "dragon") || keyHas(k, "rocketeer") ||
        keyHas(k, "bomber") || keyHas(k, "firegoblin") || keyHas(k, "catfolk") || keyHas(k, "otter") ||
        keyHas(k, "scarecrow") || keyHas(k, "farmer") || keyHas(k, "spike")) f |= HF_SPLASH_FLAT;
    if (keyHas(k, "archer") || keyHas(k, "huntress") || keyHas(k, "laser")) f |= HF_ARCHER_ARROWS;
    if (keyHas(k, "zombie") || keyHas(k, "druid") || keyHas(k, "witch") || keyHas(k, "bloodmonk") ||
        keyHas(k, "arsonist") || keyHas(k, "slime") || keyHas(k, "mummy")) f |= HF_POISON_DOT;
    if (keyHas(k, "sorceress") || keyHas(k, "stalker") || keyHas(k, "anglerfish")) f |= HF_DEF_DOWN;
    if (keyHas(k, "shaman") || keyHas(k, "snowqueen") || keyHas(k, "glacyo")) f |= HF_ATK_DOWN;
    if (keyHas(k, "priest") || keyHas(k, "paladin") || keyHas(k, "frog")) f |= HF_ALLY_HEAL;
    if (keyHas(k, "enchantress") || keyHas(k, "banshee") || keyHas(k, "warlord") ||
        keyHas(k, "blacksmith") || keyHas(k, "archon") || keyHas(k, "avenger") || keyHas(k, "artisan")) f |= HF_ALLY_BUFF;
    if (keyHas(k, "genie")) f |= HF_GENIE_PCT;
    if (keyHas(k, "naga") || keyHas(k, "satyr") || keyHas(k, "frostfox")) f |= HF_ENCH_KILLER;
    if (keyHas(k, "vampire") || keyHas(k, "bloodbite") || keyHas(k, "pirate")) f |= HF_VAMPIRE;
    if (keyHas(k, "yeti")) f |= HF_YETI_RAMP;
    if (keyHas(k, "samurai") || keyHas(k, "jaguar") || keyHas(k, "dionel")) f |= HF_FIRST_STRIKE;
    if (keyHas(k, "thunderoni") || keyHas(k, "micebandits") || keyHas(k, "unchainedmage") || keyHas(k, "viking")) f |= HF_CHAIN_BURST;
    if (keyHas(k, "knight")) f |= HF_KNIGHT_SHIELD;
    if (keyHas(k, "skeleton") || keyHas(k, "phoenix")) f |= HF_REVIVER;
    if (keyHas(k, "bomber") || keyHas(k, "dynamite") || keyHas(k, "bomb") || keyHas(k, "robot")) f |= HF_DEATH_BOMB;
    if (keyHas(k, "wraith")) f |= HF_GO_THROUGH;
    if (keyHas(k, "kong")) f |= HF_KONG_HEAL_AOE;
    if (keyHas(k, "rocketeer")) f |= HF_ROCKETEER;
    if (keyHas(k, "monkeyking") || keyHas(k, "kage") || keyHas(k, "werewolf") || keyHas(k, "gargoyle") ||
        keyHas(k, "owl") || keyHas(k, "griffin") || keyHas(k, "cultist") || keyHas(k, "bamboosoldier") ||
        keyHas(k, "dude")) f |= HF_MULTI_DMG;
    return f;
}

static int classifySharedObject(const char *k, int32_t cb) {
    if (k && k[0]) {
        if (keyHas(k, "mushroom") || keyHas(k, "bumper") || keyHas(k, "spring") ||
            keyHas(k, "bounce") || keyHas(k, "push") || keyHas(k, "pad") || keyHas(k, "disk")) {
            return SHARED_BUMPER;
        }
        if (keyHas(k, "fire") || keyHas(k, "lava") || keyHas(k, "spike") || keyHas(k, "saw") ||
            keyHas(k, "cannon") || keyHas(k, "bomb") || keyHas(k, "poison") || keyHas(k, "acid") ||
            keyHas(k, "vent") || keyHas(k, "trap") || keyHas(k, "dragon") || keyHas(k, "steam") ||
            keyHas(k, "forge") || keyHas(k, "pit") || keyHas(k, "geyser") || keyHas(k, "beam") ||
            keyHas(k, "skull") || keyHas(k, "puddle") || keyHas(k, "mine")) {
            return SHARED_HAZARD;
        }
        if (keyHas(k, "heal") || keyHas(k, "salve") || keyHas(k, "potion") || keyHas(k, "boost") || keyHas(k, "buff")) {
            return SHARED_BUFF;
        }
        if (keyHas(k, "pillar") || keyHas(k, "wall") || keyHas(k, "cage") || keyHas(k, "statue")) {
            return SHARED_BUMPER;
        }
    }
    if ((cb & 18) == 0) return SHARED_HAZARD;
    return SHARED_NEUTRAL;
}

typedef struct {
    int16_t unitIndex;
    int16_t playerIndex;
    int32_t actorID;
    uint8_t externalID;
    int32_t collisionBehaviour;
    int sharedKind;
    char key[40];
    char enchantKey[40];
    uint32_t flags;
    BOOL hasAbilities;
    int32_t hp;
    int32_t maxHp;
    int32_t damage;
    int32_t defence;
    int32_t shield;
    int32_t splashRadius;
    int32_t mass;
    int32_t radius;
    S4Vec2Int pos;
    BOOL alive;
    BOOL playable;
    BOOL isShared;
    BOOL isEnemy;
    BOOL isAlly;
    BOOL hasEnchant;
    BOOL hasPoison;
    BOOL hasDefDown;
    BOOL isNextEnemy;
    void *rawUnit;
} S4UnitInfo;

typedef struct {
    BOOL ok;
    char status[176];
    double bestAngle;
    double bestScore;
    int kills;
    int totalDmg;
    int enemyHits;
    int allyComboHits;
    int simCount;
    int16_t ownerIdx;
    int activeIdx;
    int unitCount;
    S4UnitInfo units[MAX_UNITS];
    BOOL killedMask[MAX_UNITS];
    BOOL hitMask[MAX_UNITS];
    BOOL allyComboMask[MAX_UNITS];
    int pathLen;
    S4Vec2Int path[MAX_PATH_PTS];
    int allyPathCount;
    int allyPathLens[4];
    S4Vec2Int allyPaths[4][48];
    int enemyPathCount;
    int enemyPathLens[4];
    S4Vec2Int enemyPaths[4][48];
} S4MoveResult;

typedef struct {
    void *cam;
    float unitScale;
    int scrW, scrH;
    float winW, winH;
    float flip;
    BOOL useCamera;
} S4Proj;

static S4Proj buildProjection(int16_t ownerIdx, CGSize winSize) {
    S4Proj p = {0};
    p.winW = (float)winSize.width;
    p.winH = (float)winSize.height;
    p.flip = (ownerIdx == 1) ? -1.0f : 1.0f;
    p.useCamera = NO;

    if (!gApi.m_physToView || !gApi.m_camWorldToScreen || !gApi.m_scrW || !gApi.m_scrH) return p;

    int32_t oneK = 1000;
    void *a1[1] = { &oneK };
    BOOL ok = NO;
    void *rU = callCached(gApi.m_physToView, NULL, a1, &ok);
    if (!ok || !rU) return p;
    float viewPer1000 = *(float *)gApi.unbox(rU);
    if (fabsf(viewPer1000) < 1e-6f) return p;
    p.unitScale = viewPer1000 / 1000.0f;

    void *rw = callCached(gApi.m_scrW, NULL, NULL, &ok);
    int sw = (ok && rw) ? *(int32_t *)gApi.unbox(rw) : 0;
    void *rh = callCached(gApi.m_scrH, NULL, NULL, &ok);
    int sh = (ok && rh) ? *(int32_t *)gApi.unbox(rh) : 0;
    if (sw <= 0 || sh <= 0) return p;
    p.scrW = sw; p.scrH = sh;

    void *cands[16];
    int nCands = 0;
    if (gApi.m_camGetAll) {
        void *arr = callCached(gApi.m_camGetAll, NULL, NULL, &ok);
        if (ok && arr) {
            uint64_t len = *(uint64_t *)((uint8_t *)arr + 0x18);
            if (len > 16) len = 16;
            void **elems = (void **)((uint8_t *)arr + 0x20);
            for (uint64_t i = 0; i < len; i++) if (elems[i]) cands[nCands++] = elems[i];
        }
    }
    if (nCands == 0 && gApi.m_camGetMain) {
        void *mc = callCached(gApi.m_camGetMain, NULL, NULL, &ok);
        if (ok && mc) cands[nCands++] = mc;
    }

    for (int i = 0; i < nCands; i++) {
        S4Vec3 v0 = {0, 0, 0};
        S4Vec3 v1 = {viewPer1000, 0, 0};
        void *p0[1] = { &v0 }; void *p1[1] = { &v1 };
        void *s0 = callCached(gApi.m_camWorldToScreen, cands[i], p0, &ok);
        if (!ok || !s0) continue;
        S4Vec3 sp0 = *(S4Vec3 *)gApi.unbox(s0);
        void *s1 = callCached(gApi.m_camWorldToScreen, cands[i], p1, &ok);
        if (!ok || !s1) continue;
        S4Vec3 sp1 = *(S4Vec3 *)gApi.unbox(s1);
        float dx = fabsf(sp1.x - sp0.x) / (float)sw;
        if (dx > 0.10f && dx < 0.55f && sp0.x > sw * 0.25f && sp0.x < sw * 0.75f && sp0.y > sh * 0.20f && sp0.y < sh * 0.80f) {
            p.cam = cands[i];
            p.useCamera = YES;
            break;
        }
    }
    return p;
}

static CGPoint physToScreen(S4Proj p, S4Vec2Int pos) {
    if (p.useCamera && p.cam) {
        S4Vec3 wv = { (float)pos.x * p.unitScale * p.flip, (float)pos.y * p.unitScale * p.flip, 0.0f };
        void *args[1] = { &wv };
        BOOL ok = NO;
        void *sr = callCached(gApi.m_camWorldToScreen, p.cam, args, &ok);
        if (ok && sr) {
            S4Vec3 sp = *(S4Vec3 *)gApi.unbox(sr);
            return CGPointMake((CGFloat)(sp.x / (float)p.scrW) * p.winW,
                               (CGFloat)(1.0f - sp.y / (float)p.scrH) * p.winH);
        }
    }
    double nx = 0.5 + ((double)pos.x * p.flip) / 3850.0;
    double ny = 0.50 - ((double)pos.y * p.flip) / 9600.0;
    return CGPointMake((CGFloat)(nx * p.winW), (CGFloat)(ny * p.winH));
}

// ================= ПОШАГОВЫЙ НАТИВНЫЙ СИМУЛЯТОР (Scene.Step + EventCollector) =================
typedef struct {
    void *engine;
    void *world;
    void *origScene;
    void *reusableClone;
    BOOL canReuseClone;
    BOOL rawEventFastOK;

    void *activeRawUnit;
    int activeIdx;
    int activeActorID;
    int unitCount;
    int totalAliveEnemies;
    S4UnitInfo units[MAX_UNITS];
    void *cloneBalls[MAX_UNITS];

    double arenaHalfW;
    double arenaHalfH;

    void *m_transformForce;
    void *m_worldShoot;
    void *m_sceneClone;
    void *m_sceneUpdateClone;
    void *m_sceneDestroy;
    void *m_sceneGetActor;
    void *m_sceneStep;
    void *m_sceneClearEvents;
    void *m_scenePrepare;
    void *m_ballInvCache;

    void *shotData;
    void *shotDir;
    void *shotSpin;
} S4SimCtx;

static inline int findUnitByActorID(const S4SimCtx *ctx, int32_t aid, uint8_t extId) {
    if (aid >= 0) {
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].actorID == aid) return i;
        }
    }
    if (extId > 0) {
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].externalID == extId) return i;
        }
    }
    return -1;
}

static inline S4Vec2Int readBallPosFast(void *ball, S4Vec2Int fallback) {
    if (!ball) return fallback;
    void *cc = *(void **)((uint8_t *)ball + 0x30); // CircleCollider ccollider
    if (!cc) return fallback;
    return *(S4Vec2Int *)((uint8_t *)cc + 0x18); // Vector2Int center
}

static inline BOOL rayHitsCircle(double ox, double oy, double dx, double dy,
                                 double cx, double cy, double r, double maxDist) {
    double fx = cx - ox, fy = cy - oy;
    double proj = fx * dx + fy * dy;
    if (proj < 0.0 || proj > maxDist) return NO;
    double perpSq = (fx * fx + fy * fy) - proj * proj;
    return perpSq <= r * r;
}

static BOOL initReusableShotData(S4SimCtx *ctx) {
    if (!gApi.object_new || !gApi.c_shotStartData || !gApi.c_vec2iBase) return NO;
    ctx->shotDir  = gApi.object_new(gApi.c_vec2iBase);
    ctx->shotSpin = gApi.object_new(gApi.c_vec2iBase);
    ctx->shotData = gApi.object_new(gApi.c_shotStartData);
    if (!ctx->shotDir || !ctx->shotSpin || !ctx->shotData) return NO;

    int32_t z = 0;
    void *vArgs[2] = { &z, &z };
    if (gApi.m_vec2iCtor) {
        callCached(gApi.m_vec2iCtor, ctx->shotDir, vArgs, NULL);
        callCached(gApi.m_vec2iCtor, ctx->shotSpin, vArgs, NULL);
    }
    if (gApi.m_shotStartCtor) {
        int32_t aid = ctx->activeActorID;
        void *sArgs[3] = { ctx->shotDir, ctx->shotSpin, &aid };
        callCached(gApi.m_shotStartCtor, ctx->shotData, sArgs, NULL);
    } else {
        *(void **)((uint8_t *)ctx->shotData + 0x10) = ctx->shotSpin;
        *(void **)((uint8_t *)ctx->shotData + 0x18) = ctx->shotDir;
        *(int32_t *)((uint8_t *)ctx->shotData + 0x20) = ctx->activeActorID;
    }
    return YES;
}

static void bindCloneBalls(S4SimCtx *ctx, void *cloned) {
    for (int i = 0; i < ctx->unitCount; i++) {
        ctx->cloneBalls[i] = NULL;
        if (ctx->units[i].actorID >= 0 && ctx->m_sceneGetActor) {
            int32_t aid = ctx->units[i].actorID;
            void *a[1] = { &aid };
            BOOL ok = NO;
            void *act = callCached(ctx->m_sceneGetActor, cloned, a, &ok);
            if (ok && act) {
                ctx->cloneBalls[i] = act;
                if (ctx->units[i].isShared && ctx->units[i].sharedKind == SHARED_BUMPER &&
                    (ctx->units[i].collisionBehaviour & 18) == 0) {
                    *(int32_t *)((uint8_t *)act + 0x24) = 17; // Static | SuperSolid
                }
            }
        }
    }
}

typedef struct {
    double score;
    int kills;
    int totalDmg;
    int enemyHits;
    int allyComboHits;
    int wallBounces;
    BOOL killedMask[MAX_UNITS];
    BOOL hitMask[MAX_UNITS];
    BOOL allyComboMask[MAX_UNITS];
} S4EvalOut;

static S4EvalOut evaluateAngleStep(S4SimCtx *ctx, double angle, S4MoveResult *recordOut) {
    S4EvalOut eo = {0};
    eo.score = -1e9;

    S4Vec2Int rawF = {
        (int32_t)llround(cos(angle) * 10000.0),
        (int32_t)llround(sin(angle) * 10000.0)
    };
    S4Vec2Int tf = rawF;
    if (ctx->m_transformForce && ctx->activeRawUnit) {
        void *tfArgs[2] = { &rawF, ctx->activeRawUnit };
        BOOL tfOk = NO;
        void *r = callCached(ctx->m_transformForce, ctx->engine, tfArgs, &tfOk);
        if (tfOk && r) tf = *(S4Vec2Int *)gApi.unbox(r);
    }

    BOOL ok = NO;
    void *cloned = NULL;
    BOOL ownsClone = NO;

    if (ctx->canReuseClone && ctx->reusableClone) {
        void *uArg[1] = { ctx->origScene };
        callCached(ctx->m_sceneUpdateClone, ctx->reusableClone, uArg, &ok);
        if (ctx->m_sceneClearEvents) callCached(ctx->m_sceneClearEvents, ctx->reusableClone, NULL, NULL);
        cloned = ctx->reusableClone;
    } else {
        cloned = callCached(ctx->m_sceneClone, ctx->origScene, NULL, &ok);
        if (!ok || !cloned) return eo;
        if (!*(void **)((uint8_t *)cloned + 0x70)) {
            *(void **)((uint8_t *)cloned + 0x70) = *(void **)((uint8_t *)ctx->origScene + 0x70);
        }
        ownsClone = YES;
        bindCloneBalls(ctx, cloned);
    }

    *(int32_t *)((uint8_t *)ctx->shotDir  + 0x10) = tf.x;
    *(int32_t *)((uint8_t *)ctx->shotDir  + 0x14) = tf.y;
    *(int32_t *)((uint8_t *)ctx->shotSpin + 0x10) = 0;
    *(int32_t *)((uint8_t *)ctx->shotSpin + 0x14) = 0;
    *(int32_t *)((uint8_t *)ctx->shotData + 0x20) = ctx->activeActorID;

    void *shArgs[2] = { cloned, ctx->shotData };
    callCached(ctx->m_worldShoot, ctx->world, shArgs, &ok);
    if (!ok) {
        if (ownsClone && ctx->m_sceneDestroy) callCached(ctx->m_sceneDestroy, cloned, NULL, NULL);
        return eo;
    }
    void *actBall = ctx->cloneBalls[ctx->activeIdx];
    if (actBall && *(uint8_t *)((uint8_t *)actBall + 0x7C) != 0) {
        *(uint8_t *)((uint8_t *)actBall + 0x7C) = 0;
        if (ctx->m_scenePrepare) callCached(ctx->m_scenePrepare, cloned, NULL, NULL);
    }

    double simHp[MAX_UNITS];
    int hitsTaken[MAX_UNITS] = {0};
    int hitsDealt[MAX_UNITS] = {0};
    BOOL simPoisoned[MAX_UNITS] = {0};
    BOOL simDefDown[MAX_UNITS] = {0};
    BOOL simAtkDown[MAX_UNITS] = {0};
    BOOL simAllyBuffed[MAX_UNITS] = {0};
    BOOL simAllyHealed[MAX_UNITS] = {0};
    BOOL miceMarked[MAX_UNITS] = {0};
    BOOL movedUnit[MAX_UNITS] = {0};
    int lastPairStep[MAX_UNITS][MAX_UNITS];

    for (int i = 0; i < ctx->unitCount; i++) {
        simHp[i] = (double)ctx->units[i].hp;
        simPoisoned[i] = ctx->units[i].hasPoison;
        simDefDown[i]  = ctx->units[i].hasDefDown;
        for (int j = 0; j < ctx->unitCount; j++) lastPairStep[i][j] = -100;
    }
    movedUnit[ctx->activeIdx] = YES;

    const S4UnitInfo *actU = &ctx->units[ctx->activeIdx];
    int wallBounces = 0;
    int lastWallStep = -10;
    BOOL treantBuffed = NO;
    BOOL yetiBoosted = NO;
    double abilityValueEq = 0.0;

    int recPathLen = 0;
    S4Vec2Int recAlly[4][48]; int recAllyLen[4] = {0}; int recAllyIdx[4] = {-1,-1,-1,-1}; int nRecAlly = 0;
    S4Vec2Int recEnemy[4][48]; int recEnemyLen[4] = {0}; int recEnemyIdx[4] = {-1,-1,-1,-1}; int nRecEnemy = 0;
    if (recordOut) {
        recordOut->path[recPathLen++] = actU->pos;
        for (int i = 0; i < ctx->unitCount; i++) {
            if (i == ctx->activeIdx || !ctx->units[i].alive) continue;
            if (ctx->units[i].isAlly && nRecAlly < 4) {
                recAllyIdx[nRecAlly] = i;
                recAlly[nRecAlly][recAllyLen[nRecAlly]++] = ctx->units[i].pos;
                nRecAlly++;
            } else if (ctx->units[i].isEnemy && nRecEnemy < 4) {
                recEnemyIdx[nRecEnemy] = i;
                recEnemy[nRecEnemy][recEnemyLen[nRecEnemy]++] = ctx->units[i].pos;
                nRecEnemy++;
            }
        }
    }

    int32_t fps = 60;
    uint8_t b0 = 0, b1 = 0;
    void *stepArgs[3] = { &fps, &b0, &b1 };

    for (int step = 1; step <= MAX_STEP_TICKS; step++) {
        callCached(ctx->m_sceneStep, cloned, stepArgs, &ok);
        if (!ok) break;

        // Читаем РЕАЛЬНЫЕ столкновения прямо из Scene->eventCollector (+0x30)
        void *evList = *(void **)((uint8_t *)cloned + 0x30);
        int32_t evCnt = 0;
        void **evElems = NULL;

        if (evList && ctx->rawEventFastOK) {
            evCnt = *(int32_t *)((uint8_t *)evList + 0x18);
            void *arr = *(void **)((uint8_t *)evList + 0x10);
            if (arr && evCnt > 0 && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)evCnt) {
                evElems = (void **)((uint8_t *)arr + 0x20);
            } else {
                evCnt = 0;
            }
        }

        for (int32_t ei = 0; ei < evCnt; ei++) {
            void *ev = evElems[ei];
            if (!ev) continue;
            void *col = *(void **)((uint8_t *)ev + 0x20);
            if (!col) continue;
            void *a1Obj = *(void **)((uint8_t *)col + 0x10);
            void *a2Obj = *(void **)((uint8_t *)col + 0x18);
            if (!a1Obj || !a2Obj) continue;

            int32_t aid1 = *(int32_t *)((uint8_t *)a1Obj + 0x10);
            uint8_t ext1 = *(uint8_t *)((uint8_t *)a1Obj + 0x14);
            int32_t aid2 = *(int32_t *)((uint8_t *)a2Obj + 0x10);
            uint8_t ext2 = *(uint8_t *)((uint8_t *)a2Obj + 0x14);
            S4Vec2Int colNormal  = *(S4Vec2Int *)((uint8_t *)col + 0x20);
            S4Vec2Int colContact = *(S4Vec2Int *)((uint8_t *)col + 0x28);

            int u1 = findUnitByActorID(ctx, aid1, ext1);
            int u2 = findUnitByActorID(ctx, aid2, ext2);

            // 1) Отскок активного от стены / статического препятствия
            if ((u1 == ctx->activeIdx && u2 < 0) || (u2 == ctx->activeIdx && u1 < 0)) {
                if (step - lastWallStep >= 2) {
                    wallBounces++;
                    lastWallStep = step;
                }
                continue;
            }
            if (u1 < 0 || u2 < 0 || u1 == u2) continue;

            int lo = (u1 < u2) ? u1 : u2;
            int hi = (u1 < u2) ? u2 : u1;
            if (step - lastPairStep[lo][hi] < 3) continue;
            lastPairStep[lo][hi] = step;

            movedUnit[u1] = YES;
            movedUnit[u2] = YES;

            const S4UnitInfo *A = &ctx->units[u1];
            const S4UnitInfo *B = &ctx->units[u2];

            // 2) Объект карты (гриб / бампер / огонь / лава / шипы / баф)
            if (A->isShared || B->isShared) {
                int sIdx = A->isShared ? u1 : u2;
                int oIdx = A->isShared ? u2 : u1;
                const S4UnitInfo *S = &ctx->units[sIdx];
                const S4UnitInfo *O = &ctx->units[oIdx];
                if (O->isShared) continue;

                if (S->sharedKind == SHARED_BUMPER) {
                    if (oIdx == ctx->activeIdx) wallBounces++;
                    void *ob = ctx->cloneBalls[oIdx];
                    if (ob) {
                        S4Vec2Int op = readBallPosFast(ob, O->pos);
                        double rx = (double)(op.x - S->pos.x);
                        double ry = (double)(op.y - S->pos.y);
                        double rl = hypot(rx, ry);
                        if (rl > 1.0) {
                            rx /= rl; ry /= rl;
                            S4Vec2Int *vel = (S4Vec2Int *)((uint8_t *)ob + 0x3C);
                            vel->x += (int32_t)llround(rx * 1350.0);
                            vel->y += (int32_t)llround(ry * 1350.0);
                            if (ctx->m_ballInvCache) callCached(ctx->m_ballInvCache, ob, NULL, NULL);
                        }
                    }
                } else if (S->sharedKind == SHARED_HAZARD) {
                    if (O->isEnemy && simHp[oIdx] > 0.0) {
                        double hDmg = fmax((double)O->maxHp * 0.22, (double)actU->damage * 0.90);
                        simHp[oIdx] -= hDmg;
                        hitsTaken[oIdx]++;
                        eo.hitMask[oIdx] = YES;
                    } else if (O->isAlly) {
                        abilityValueEq -= (double)O->maxHp * 0.30;
                    }
                } else if (S->sharedKind == SHARED_BUFF) {
                    if (O->isAlly) abilityValueEq += (double)actU->damage * 0.85;
                    else if (O->isEnemy) abilityValueEq -= (double)actU->damage * 0.70;
                }
                continue;
            }

            // 3) НАШ ГЕРОЙ (АКТИВНЫЙ ИЛИ СОЮЗНИК!) СТОЛКНУЛСЯ С ВРАГОМ
            if ((A->isAlly && B->isEnemy) || (B->isAlly && A->isEnemy)) {
                int attIdx = A->isAlly ? u1 : u2;
                int defIdx = A->isAlly ? u2 : u1;
                if (simHp[defIdx] <= 0.0) continue;

                const S4UnitInfo *att = &ctx->units[attIdx];
                const S4UnitInfo *def = &ctx->units[defIdx];
                BOOL isActiveAtt = (attIdx == ctx->activeIdx);
                BOOL attAbil = att->hasAbilities;
                BOOL defAbil = def->hasAbilities;

                double dmg = (double)att->damage;
                hitsDealt[attIdx]++;
                int hNum = hitsDealt[attIdx];

                if (attAbil) {
                    if (att->flags & HF_BARBARIAN) dmg *= (1.0 + 0.42 * (double)(hNum - 1));
                    if (isActiveAtt && (att->flags & HF_GOBLIN) && wallBounces > 0) dmg *= (1.0 + 0.62 * (double)wallBounces);
                    if (isActiveAtt && (att->flags & HF_WALL_BONUS) && wallBounces > 0) dmg *= (1.0 + 0.40 * (double)wallBounces);
                    if (!isActiveAtt && (att->flags & HF_ASSASSIN)) dmg *= 2.35;
                    if (att->flags & HF_GENIE_PCT) dmg = (double)def->maxHp * 0.20 + dmg * 0.12;
                    if ((att->flags & HF_ENCH_KILLER) && (def->hasEnchant || simPoisoned[defIdx] || simDefDown[defIdx] || simAtkDown[defIdx])) {
                        dmg *= 1.70;
                    }
                    if (isActiveAtt && (att->flags & HF_YETI_RAMP)) {
                        if (hNum == 2 && !yetiBoosted && ctx->cloneBalls[attIdx]) {
                            yetiBoosted = YES;
                            S4Vec2Int *vel = (S4Vec2Int *)((uint8_t *)ctx->cloneBalls[attIdx] + 0x3C);
                            vel->x = (int32_t)llround((double)vel->x * 1.45);
                            vel->y = (int32_t)llround((double)vel->y * 1.45);
                            if (ctx->m_ballInvCache) callCached(ctx->m_ballInvCache, ctx->cloneBalls[attIdx], NULL, NULL);
                        }
                        if (hNum >= 2) dmg *= 1.55;
                    }
                    if (isActiveAtt && (att->flags & HF_FIRST_STRIKE)) {
                        if (keyHas(att->key, "jaguar") && def->isNextEnemy) dmg *= 1.60;
                        else if (hNum == 1) dmg *= 1.50;
                    }
                    if (isActiveAtt && (att->flags & HF_MULTI_DMG) && hNum >= 2) dmg *= 1.28;
                }
                if (isActiveAtt && treantBuffed) dmg *= 1.65;

                if (simDefDown[defIdx]) dmg *= 1.40;
                if (def->defence > 0) {
                    double red = (double)def->defence;
                    if (red > dmg * 0.6) red = dmg * 0.6;
                    dmg -= red;
                }
                if (defAbil && (def
