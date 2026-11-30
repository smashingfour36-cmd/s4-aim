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
typedef void *(*fn_cls_get_type)(void *klass);
typedef void *(*fn_type_get_object)(void *type);
typedef void *(*fn_cls_get_method)(void *klass, const char *name, int argsCount);
typedef void *(*fn_cls_get_field)(void *klass, const char *name);
typedef void (*fn_field_get_value)(void *obj, void *field, void *value);
typedef void (*fn_field_static_get)(void *field, void *value);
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
    fn_cls_get_type cls_get_type;
    fn_type_get_object type_get_object;
    fn_cls_get_method cls_get_method;
    fn_cls_get_field cls_get_field;
    fn_field_get_value field_get_value;
    fn_field_static_get field_static_get;
    fn_runtime_invoke invoke;
    fn_object_unbox unbox;
    fn_object_new object_new;

    void *m_getEngine;
    void *m_applyForce;
    void *m_physToView;
    void *m_camGetMain;
    void *m_camGetAll;
    void *m_camWorldToScreen;
    void *m_scrW;
    void *m_scrH;
    void *m_findObjByType;
    void *c_shotStartData;
    void *m_shotStartCtor;
    void *c_vec2iBase;
    void *m_vec2iCtor;
    void *c_matchTableView;
    void *c_rMatchControlls;
    int32_t cachedPowerMult;
} IL2API;

static IL2API gApi = {0};
static int32_t gLearnedMaxForce = 0;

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

    gApi.domain_get       = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach    = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies   = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image        = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name         = dlsym(h, "il2cpp_image_get_name");
    gApi.cls_from_name    = dlsym(h, "il2cpp_class_from_name");
    gApi.obj_get_class    = dlsym(h, "il2cpp_object_get_class");
    gApi.cls_get_name     = dlsym(h, "il2cpp_class_get_name");
    gApi.cls_get_type     = dlsym(h, "il2cpp_class_get_type");
    gApi.type_get_object  = dlsym(h, "il2cpp_type_get_object");
    gApi.cls_get_method   = dlsym(h, "il2cpp_class_get_method_from_name");
    gApi.cls_get_field    = dlsym(h, "il2cpp_class_get_field_from_name");
    gApi.field_get_value  = dlsym(h, "il2cpp_field_get_value");
    gApi.field_static_get = dlsym(h, "il2cpp_field_static_get_value");
    gApi.invoke           = dlsym(h, "il2cpp_runtime_invoke");
    gApi.unbox            = dlsym(h, "il2cpp_object_unbox");
    gApi.object_new       = dlsym(h, "il2cpp_object_new");

    if (!gApi.domain_get || !gApi.get_assemblies || !gApi.asm_image ||
        !gApi.cls_from_name || !gApi.obj_get_class || !gApi.cls_get_method ||
        !gApi.invoke || !gApi.unbox) return NO;

    void *dom = gApi.domain_get();
    if (dom && gApi.thread_attach) gApi.thread_attach(dom);

    void *coreImg = findImage("Geewa.Playground.PoolTheFlag.FSM.CoreGame.dll");
    void *glImg   = findImage("Geewa.Multiplayer.GameLibrary.Client.dll");
    void *phxImg  = findImage("Geewa.Physics.Client.dll");
    void *asmImg  = findImage("Assembly-CSharp.dll");
    void *uCore   = findImage("UnityEngine.CoreModule.dll");

    if (coreImg) {
        void *c = gApi.cls_from_name(coreImg, "Geewa.Playground.PoolTheFlag.FSM.CoreGame.Impl", "CoreImplementation");
        if (c) gApi.m_getEngine = gApi.cls_get_method(c, "get_Engine", 0);
    }
    if (glImg) {
        void *c = gApi.cls_from_name(glImg, "Geewa.Multiplayer.Game", "PhysicsHelper");
        if (c) gApi.m_applyForce = gApi.cls_get_method(c, "ApplyForce", 2);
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

        gApi.c_matchTableView  = gApi.cls_from_name(asmImg, "Assets.Scripts.View.Match", "MatchTableView");
        gApi.c_rMatchControlls = gApi.cls_from_name(asmImg, "", "rMatchControlls");

        int32_t pm = 0;
        if (gApi.c_matchTableView && gApi.field_static_get) {
            void *f = gApi.cls_get_field(gApi.c_matchTableView, "POWER_MULTIPLICATOR");
            if (f) gApi.field_static_get(f, &pm);
        }
        if (pm <= 0 && gApi.c_rMatchControlls && gApi.field_static_get) {
            void *f = gApi.cls_get_field(gApi.c_rMatchControlls, "POWER_MULTIPLICATOR");
            if (f) gApi.field_static_get(f, &pm);
        }
        gApi.cachedPowerMult = pm;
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
        void *objC = gApi.cls_from_name(uCore, "UnityEngine", "Object");
        if (objC) {
            gApi.m_findObjByType = gApi.cls_get_method(objC, "FindFirstObjectByType", 1);
            if (!gApi.m_findObjByType) gApi.m_findObjByType = gApi.cls_get_method(objC, "FindObjectOfType", 1);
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

// Чтение живого TurnAimInput.force прямо из MatchTableView / rMatchControlls (для 100% точности свайпа)
static BOOL readLiveAimForce(S4Vec2Int *outForce) {
    if (!outForce || !gApi.m_findObjByType || !gApi.cls_get_type || !gApi.type_get_object) return NO;
    void *classes[2] = { gApi.c_rMatchControlls, gApi.c_matchTableView };
    for (int i = 0; i < 2; i++) {
        if (!classes[i]) continue;
        void *t = gApi.cls_get_type(classes[i]);
        if (!t) continue;
        void *sysType = gApi.type_get_object(t);
        if (!sysType) continue;
        void *args[1] = { sysType };
        BOOL ok = NO;
        void *ctrl = callCached(gApi.m_findObjByType, NULL, args, &ok);
        if (!ok || !ctrl) continue;
        void *ti = readFieldPtr(ctrl, "currentTurnInput");
        if (!ti) continue;
        S4Vec2Int fv = callVec2(ti, "get_Force");
        if (fv.x != 0 || fv.y != 0) {
            *outForce = fv;
            int32_t mag = (int32_t)llround(hypot((double)fv.x, (double)fv.y));
            if (mag > gLearnedMaxForce && mag <= 500000) gLearnedMaxForce = mag;
            return YES;
        }
    }
    return NO;
}

// ================= МОДЕЛЬ БОЯ И ПРОФИЛИ ВСЕХ 75+ ГЕРОЕВ =================
#define MAX_UNITS 28
#define MAX_PATH_PTS 96

enum {
    HFLAG_BARBARIAN   = 1 << 0,
    HFLAG_GOBLIN      = 1 << 1,
    HFLAG_WALL_BONUS  = 1 << 2,
    HFLAG_BERSERKER   = 1 << 3,
    HFLAG_ASSASSIN    = 1 << 4,
    HFLAG_TREANT      = 1 << 5,
    HFLAG_GIANT_AOE   = 1 << 6,
    HFLAG_SPLASH      = 1 << 7,
    HFLAG_ARCHER      = 1 << 8,
    HFLAG_ALLY_BUFFER = 1 << 9,
    HFLAG_ENEMY_ENCH  = 1 << 10,
    HFLAG_GENIE       = 1 << 11,
    HFLAG_ENCH_KILLER = 1 << 12,
    HFLAG_VAMPIRE     = 1 << 13,
    HFLAG_MULTI_RAMP  = 1 << 14,
    HFLAG_KNIGHT_SHLD = 1 << 15,
    HFLAG_JAGUAR      = 1 << 16,
    HFLAG_REVIVER     = 1 << 17,
    HFLAG_DEATH_BOMB  = 1 << 18,
    HFLAG_GO_THROUGH  = 1 << 19
};

static uint32_t classifyHeroKey(const char *k) {
    uint32_t f = 0;
    if (!k || !k[0]) return 0;
    if (keyHas(k, "barbarian")) f |= HFLAG_BARBARIAN;
    if (keyHas(k, "goblin") && !keyHas(k, "firegoblin")) f |= HFLAG_GOBLIN;
    if (keyHas(k, "dragonkid") || keyHas(k, "guardian") || keyHas(k, "echo")) f |= HFLAG_WALL_BONUS;
    if (keyHas(k, "berserker")) f |= HFLAG_BERSERKER;
    if (keyHas(k, "assassin"))  f |= HFLAG_ASSASSIN;
    if (keyHas(k, "treant"))    f |= HFLAG_TREANT;
    if (keyHas(k, "giant") || keyHas(k, "golem") || keyHas(k, "druid") || keyHas(k, "klausy")) f |= HFLAG_GIANT_AOE;
    if (keyHas(k, "orc") || keyHas(k, "wizard") || keyHas(k, "dragon") || keyHas(k, "rocketeer") ||
        keyHas(k, "bomber") || keyHas(k, "firegoblin") || keyHas(k, "catfolk") || keyHas(k, "otter") ||
        keyHas(k, "scarecrow") || keyHas(k, "farmer") || keyHas(k, "spike") || keyHas(k, "arsonist") ||
        keyHas(k, "unchainedmage")) f |= HFLAG_SPLASH;
    if (keyHas(k, "archer") || keyHas(k, "huntress") || keyHas(k, "sentinel") || keyHas(k, "laser")) f |= HFLAG_ARCHER;
    if (keyHas(k, "priest") || keyHas(k, "paladin") || keyHas(k, "enchantress") || keyHas(k, "banshee") ||
        keyHas(k, "warlord") || keyHas(k, "blacksmith") || keyHas(k, "frog") || keyHas(k, "archon") ||
        keyHas(k, "kong") || keyHas(k, "avenger") || keyHas(k, "artisan")) f |= HFLAG_ALLY_BUFFER;
    if (keyHas(k, "zombie") || keyHas(k, "sorceress") || keyHas(k, "shaman") || keyHas(k, "snowqueen") ||
        keyHas(k, "mummy") || keyHas(k, "slime") || keyHas(k, "glacyo") || keyHas(k, "witch") ||
        keyHas(k, "bloodmonk") || keyHas(k, "stalker") || keyHas(k, "anglerfish")) f |= HFLAG_ENEMY_ENCH;
    if (keyHas(k, "genie")) f |= HFLAG_GENIE;
    if (keyHas(k, "naga") || keyHas(k, "satyr") || keyHas(k, "frostfox") || keyHas(k, "striker")) f |= HFLAG_ENCH_KILLER;
    if (keyHas(k, "vampire") || keyHas(k, "bloodbite") || keyHas(k, "pirate")) f |= HFLAG_VAMPIRE;
    if (keyHas(k, "yeti") || keyHas(k, "micebandits") || keyHas(k, "thunderoni") || keyHas(k, "samurai") ||
        keyHas(k, "viking") || keyHas(k, "monkeyking") || keyHas(k, "kage") || keyHas(k, "dionel") ||
        keyHas(k, "werewolf") || keyHas(k, "gargoyle") || keyHas(k, "owl") || keyHas(k, "griffin") ||
        keyHas(k, "cultist") || keyHas(k, "bamboosoldier") || keyHas(k, "dude")) f |= HFLAG_MULTI_RAMP;
    if (keyHas(k, "knight")) f |= HFLAG_KNIGHT_SHLD;
    if (keyHas(k, "jaguar")) f |= HFLAG_JAGUAR;
    if (keyHas(k, "skeleton") || keyHas(k, "phoenix")) f |= HFLAG_REVIVER;
    if (keyHas(k, "bomber") || keyHas(k, "dynamite") || keyHas(k, "bomb") || keyHas(k, "robot")) f |= HFLAG_DEATH_BOMB;
    if (keyHas(k, "wraith")) f |= HFLAG_GO_THROUGH;
    return f;
}

typedef struct {
    int16_t unitIndex;
    int16_t playerIndex;
    int32_t actorID;
    uint8_t externalID;
    char key[40];
    uint32_t flags;
    int32_t hp;
    int32_t maxHp;
    int32_t damage;
    int32_t mass;
    int32_t radius;
    int32_t power;
    S4Vec2Int pos;
    BOOL alive;
    BOOL playable;
    BOOL isShared;
    BOOL isEnemy;
    BOOL isAlly;
    BOOL hasEnchant;
    BOOL isNextEnemy;
    void *rawUnit;
} S4UnitInfo;

typedef struct {
    BOOL ok;
    char status[148];
    double bestAngle;
    double bestPower;
    double bestScore;
    int32_t targetForceMag;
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
} S4MoveResult;

// Проекция координат физики -> экран UIWindow через Unity Camera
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

// ================= НАТИВНЫЙ СИМУЛЯТОР (БЕЗ ПЕРЕПОЛНЕНИЯ ID) =================
typedef struct {
    void *engine;
    void *world;
    void *origScene;
    void *reusableClone;
    int32_t reusableCloneID;
    BOOL canReuseClone;
    BOOL useRunSimulation;

    void *activeRawUnit;
    int activeIdx;
    int activeActorID;
    int unitCount;
    int totalAliveEnemies;
    S4UnitInfo units[MAX_UNITS];

    double arenaHalfW;
    double arenaHalfH;
    int32_t maxForceInput;

    // Кэш методов
    void *m_transformForce;
    void *m_worldSceneAdd;
    void *m_worldSceneRemove;
    void *m_worldRunSim;
    void *m_worldShoot;
    void *m_sceneClone;
    void *m_sceneUpdateClone;
    void *m_sceneDestroy;
    void *m_sceneGetActor;
    void *m_sceneStep;
    void *m_sceneGetEvents;
    void *m_sceneClearEvents;
    void *m_scenePrepare;
    void *m_ballGetPos;
    void *m_ballInvCache;

    void *m_listGetCount;
    void *m_listGetItem;

    void *shotData;
    void *shotDir;
    void *shotSpin;
} S4SimCtx;

// Поиск юнита без ограничения [256]: сначала по actorID, затем по externalID
static inline int findUnitByActor(const S4SimCtx *ctx, int32_t aid, uint8_t extId) {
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

static void ensureListMethods(void *listObj, void **outCountM, void **outItemM) {
    if (!listObj) return;
    void *cls = gApi.obj_get_class(listObj);
    if (!cls) return;
    if (outCountM && !*outCountM) *outCountM = gApi.cls_get_method(cls, "get_Count", 0);
    if (outItemM  && !*outItemM)  *outItemM  = gApi.cls_get_method(cls, "get_Item", 1);
}

static double extractPathFromShotData(S4SimCtx *ctx, void *sd, S4Vec2Int *outPath, int *outPathLen) {
    if (!sd) return 0.0;
    void *simData   = *(void **)((uint8_t *)sd + 0x10);
    void *frameCnts = *(void **)((uint8_t *)sd + 0x20);
    void *simActors = *(void **)((uint8_t *)sd + 0x28);
    if (!simData) return 0.0;

    void *mSimCnt = NULL, *mSimItem = NULL;
    ensureListMethods(simData, &mSimCnt, &mSimItem);
    if (!mSimCnt || !mSimItem) return 0.0;

    BOOL ok = NO;
    void *rTot = callCached(mSimCnt, simData, NULL, &ok);
    int32_t totalN = (ok && rTot) ? *(int32_t *)gApi.unbox(rTot) : 0;
    if (totalN <= 0) return 0.0;

    int32_t z0 = 0; void *a0[1] = { &z0 };
    void *firstElem = callCached(mSimItem, simData, a0, &ok);
    if (!ok || !firstElem) return 0.0;
    const char *firstClsName = (gApi.cls_get_name) ? gApi.cls_get_name(gApi.obj_get_class(firstElem)) : "";

    int32_t startOff = 0, myCount = totalN, actorSlot = 0;
    if (simActors && frameCnts) {
        void *mACnt = NULL, *mAItem = NULL, *mFCnt = NULL, *mFItem = NULL;
        ensureListMethods(simActors, &mACnt, &mAItem);
        ensureListMethods(frameCnts, &mFCnt, &mFItem);
        if (mACnt && mAItem && mFCnt && mFItem) {
            void *rA = callCached(mACnt, simActors, NULL, &ok);
            int32_t nA = (ok && rA) ? *(int32_t *)gApi.unbox(rA) : 0;
            int32_t offAcc = 0;
            for (int32_t k = 0; k < nA; k++) {
                void *kArg[1] = { &k };
                void *aidObj = callCached(mAItem, simActors, kArg, &ok);
                int32_t aid = (ok && aidObj) ? *(int32_t *)gApi.unbox(aidObj) : -1;
                void *fcObj = callCached(mFItem, frameCnts, kArg, &ok);
                int32_t fc = (ok && fcObj) ? *(int32_t *)gApi.unbox(fcObj) : 0;
                if (aid == ctx->activeActorID) {
                    actorSlot = k;
                    startOff = offAcc;
                    myCount = fc;
                    break;
                }
                offAcc += fc;
            }
        }
    }

    void *targetList = simData;
    void *mTCnt = mSimCnt, *mTItem = mSimItem;
    if (strstr(firstClsName, "List") || strstr(firstClsName, "Collection")) {
        if (actorSlot >= totalN) actorSlot = 0;
        void *sArg[1] = { &actorSlot };
        targetList = callCached(mSimItem, simData, sArg, &ok);
        if (!ok || !targetList) return 0.0;
        mTCnt = NULL; mTItem = NULL;
        ensureListMethods(targetList, &mTCnt, &mTItem);
        if (!mTCnt || !mTItem) return 0.0;
        void *rL = callCached(mTCnt, targetList, NULL, &ok);
        startOff = 0;
        myCount = (ok && rL) ? *(int32_t *)gApi.unbox(rL) : 0;
    }

    if (myCount <= 0) return 0.0;
    if (targetList == simData && startOff + myCount > totalN) myCount = totalN - startOff;
    if (myCount <= 0) return 0.0;

    int stride = (myCount > (MAX_PATH_PTS - 2)) ? (myCount / (MAX_PATH_PTS - 2)) : 1;
    if (stride < 1) stride = 1;

    double totalDist = 0.0;
    S4Vec2Int prev = ctx->units[ctx->activeIdx].pos;
    int pLen = 0;
    if (outPath) outPath[pLen++] = prev;

    for (int32_t j = 0; j < myCount; j++) {
        int32_t idx = startOff + j;
        void *iArg[1] = { &idx };
        void *item = callCached(mTItem, targetList, iArg, &ok);
        if (!ok || !item) continue;
        void *tr = *(void **)((uint8_t *)item + 0x18);
        if (!tr) continue;
        void *vp = *(void **)((uint8_t *)tr + 0x10);
        if (!vp) continue;
        S4Vec2Int pt = { *(int32_t *)((uint8_t *)vp + 0x10), *(int32_t *)((uint8_t *)vp + 0x14) };
        double seg = hypot((double)(pt.x - prev.x), (double)(pt.y - prev.y));
        if (seg < 4000.0) totalDist += seg;
        prev = pt;
        if (outPath && ((j % stride == 0) || (j == myCount - 1)) && pLen < MAX_PATH_PTS) {
            outPath[pLen++] = pt;
        }
    }
    if (outPathLen) *outPathLen = pLen;
    return totalDist;
}

typedef struct {
    double score;
    int kills;
    int totalDmg;
    int enemyHits;
    int allyComboHits;
    double travelDist;
    BOOL killedMask[MAX_UNITS];
    BOOL hitMask[MAX_UNITS];
    BOOL allyComboMask[MAX_UNITS];
} S4EvalOut;

// Единый обработчик столкновений: ПОЛНЫЙ УРОН ОТ СОЮЗНИКОВ + СПОСОБНОСТИ ВСЕХ 75+ ГЕРОЕВ
static void processCollisionPair(const S4SimCtx *ctx, int u1, int u2,
                                 double *simHp, int *hitsTaken, int *hitsDealtByUnit,
                                 int wallBounces, BOOL *treantBuffed, BOOL *allyTouched,
                                 BOOL *hasFirstEnemyHit, int *firstHitEnemyIdx,
                                 double *bonusScore, S4EvalOut *eo) {
    const S4UnitInfo *A = &ctx->units[u1];
    const S4UnitInfo *B = &ctx->units[u2];

    // 1. Столкновение с объектом арены (шипы / огонь / лава / пушка / столбы)
    if (A->isShared || B->isShared) {
        int otherIdx = A->isShared ? u2 : u1;
        const S4UnitInfo *oth = &ctx->units[otherIdx];
        if (oth->isEnemy && simHp[otherIdx] > 0.0) {
            double hazDmg = (double)ctx->units[ctx->activeIdx].damage * 0.70;
            simHp[otherIdx] -= hazDmg;
            hitsTaken[otherIdx]++;
            eo->hitMask[otherIdx] = YES;
            *bonusScore += 48.0;
        } else if (oth->isAlly) {
            *bonusScore -= 22.0; // Не подставляем своих в ловушки
        }
        return;
    }

    // 2. Любой НАШ герой (активный ИЛИ союзник!) столкнулся с ВРАГОМ
    //    В Smashing Four союзник наносит полный урон и когда его толкнули во врага, и когда врага толкнули в него!
    if ((A->isAlly && B->isEnemy) || (B->isAlly && A->isEnemy)) {
        int attIdx = A->isAlly ? u1 : u2;
        int defIdx = A->isAlly ? u2 : u1;
        if (simHp[defIdx] <= 0.0) return;

        const S4UnitInfo *att = &ctx->units[attIdx];
        const S4UnitInfo *def = &ctx->units[defIdx];
        BOOL isActiveAtt = (attIdx == ctx->activeIdx);

        double dmg = (double)att->damage;
        hitsDealtByUnit[attIdx]++;
        int hNum = hitsDealtByUnit[attIdx];

        // Спецмеханики атакующего (работают и на активном, и на толкнутом союзнике!)
        if (att->flags & HFLAG_BARBARIAN) {
            dmg *= (1.0 + 0.42 * (double)(hNum - 1));
        }
        if (isActiveAtt && (att->flags & HFLAG_GOBLIN) && wallBounces > 0) {
            dmg *= (1.0 + 0.58 * (double)wallBounces);
        }
        if (isActiveAtt && (att->flags & HFLAG_WALL_BONUS) && wallBounces > 0) {
            dmg *= (1.0 + 0.35 * (double)wallBounces);
        }
        if (!isActiveAtt && (att->flags & HFLAG_ASSASSIN)) {
            dmg *= 2.15; // Ассасин на чужом ходу бьёт смертельно!
            *bonusScore += 35.0;
        }
        if (att->flags & HFLAG_GENIE) {
            dmg = (double)def->maxHp * 0.20 + dmg * 0.25;
        }
        if ((att->flags & HFLAG_ENCH_KILLER) && def->hasEnchant) {
            dmg *= 1.65;
        }
        if (isActiveAtt && (att->flags & HFLAG_JAGUAR) && def->isNextEnemy) {
            dmg *= 1.55;
        }
        if (isActiveAtt && (att->flags & HFLAG_MULTI_RAMP) && hNum >= 2) {
            dmg *= 1.32;
        }
        if (isActiveAtt && *treantBuffed) {
            dmg *= 1.65; // Баф Трента за касание на этом ходу!
        }

        // Щит вражеского Рыцаря режет 1-й удар по нему на этом ходу вдвое
        if ((def->flags & HFLAG_KNIGHT_SHLD) && hitsTaken[defIdx] == 0) {
            dmg *= 0.50;
        }

        simHp[defIdx] -= dmg;
        hitsTaken[defIdx]++;
        eo->hitMask[defIdx] = YES;

        if (!isActiveAtt) {
            eo->allyComboHits++;
            eo->allyComboMask[attIdx] = YES;
            *bonusScore += 18.0; // Поощряем умные комбо через союзников (пинбол / подталкивание)
        } else if (!*hasFirstEnemyHit) {
            *hasFirstEnemyHit = YES;
            *firstHitEnemyIdx = defIdx;
        }

        if ((att->flags & HFLAG_ENEMY_ENCH) && !def->hasEnchant) *bonusScore += 28.0;
        if ((att->flags & HFLAG_VAMPIRE) && att->hp < att->maxHp) *bonusScore += 18.0;
        return;
    }

    // 3. Касание между НАШИМИ героями (Трент, хилеры, баферы, зарядка Ракетчика)
    if (A->isAlly && B->isAlly) {
        int otherAlly = (u1 == ctx->activeIdx) ? u2 : ((u2 == ctx->activeIdx) ? u1 : -1);
        if (otherAlly >= 0) {
            allyTouched[otherAlly] = YES;
            const S4UnitInfo *act  = &ctx->units[ctx->activeIdx];
            const S4UnitInfo *ally = &ctx->units[otherAlly];
            if (ally->flags & HFLAG_TREANT) {
                *treantBuffed = YES;
                *bonusScore += 24.0;
            }
            if (keyHas(ally->key, "rocketeer")) {
                *bonusScore += 25.0;
            }
            if (act->flags & HFLAG_ALLY_BUFFER) {
                *bonusScore += (ally->hp < ally->maxHp || !ally->hasEnchant) ? 34.0 : 12.0;
            }
        }
    }
}

static S4EvalOut evaluateShot(S4SimCtx *ctx, double angle, double powerFrac,
                              S4Vec2Int *outPath, int *outPathLen) {
    S4EvalOut eo = {0};
    eo.score = -1e9;
    if (outPathLen) *outPathLen = 0;

    int32_t fx = (int32_t)llround(cos(angle) * (double)ctx->maxForceInput * powerFrac);
    int32_t fy = (int32_t)llround(sin(angle) * (double)ctx->maxForceInput * powerFrac);
    S4Vec2Int rawF = { fx, fy };

    S4Vec2Int tf = rawF;
    if (ctx->m_transformForce && ctx->activeRawUnit) {
        void *tfArgs[2] = { &rawF, ctx->activeRawUnit };
        BOOL tfOk = NO;
        void *r = callCached(ctx->m_transformForce, ctx->engine, tfArgs, &tfOk);
        if (tfOk && r) tf = *(S4Vec2Int *)gApi.unbox(r);
    }

    // Берём либо переиспользуемый клон (сброшенный через UpdateSimulationClone), либо свежий клон
    BOOL ok = NO;
    void *cloned = NULL;
    int32_t cloneID = -1;
    BOOL ownsClone = NO;

    if (ctx->canReuseClone && ctx->reusableClone && ctx->reusableCloneID >= 0) {
        void *uArg[1] = { ctx->origScene };
        callCached(ctx->m_sceneUpdateClone, ctx->reusableClone, uArg, &ok);
        if (ctx->m_sceneClearEvents) callCached(ctx->m_sceneClearEvents, ctx->reusableClone, NULL, NULL);
        cloned = ctx->reusableClone;
        cloneID = ctx->reusableCloneID;
    } else {
        cloned = callCached(ctx->m_sceneClone, ctx->origScene, NULL, &ok);
        if (!ok || !cloned) return eo;
        if (!*(void **)((uint8_t *)cloned + 0x70)) {
            *(void **)((uint8_t *)cloned + 0x70) = *(void **)((uint8_t *)ctx->origScene + 0x70);
        }
        ownsClone = YES;
    }

    double simHp[MAX_UNITS];
    int hitsTaken[MAX_UNITS] = {0};
    int hitsDealtByUnit[MAX_UNITS] = {0};
    BOOL allyTouched[MAX_UNITS] = {0};
    int pairLastTick[MAX_UNITS][MAX_UNITS];
    for (int i = 0; i < ctx->unitCount; i++) {
        simHp[i] = (double)ctx->units[i].hp;
        for (int j = 0; j < ctx->unitCount; j++) pairLastTick[i][j] = -100;
    }

    const S4UnitInfo *actU = &ctx->units[ctx->activeIdx];
    int wallBounces = 0;
    BOOL treantBuffed = NO;
    BOOL hasFirstEnemyHit = NO;
    int firstHitEnemyIdx = -1;
    double bonusScore = 0.0;

    // === ЗАПУСК РОДНОГО World.RunSimulation ===
    BOOL ranNative = NO;
    void *sd = NULL;

    if (ctx->useRunSimulation && ctx->m_worldRunSim && ctx->shotData) {
        if (cloneID < 0 && ctx->m_worldSceneAdd) {
            void *addArg[1] = { cloned };
            void *rID = callCached(ctx->m_worldSceneAdd, ctx->world, addArg, &ok);
            if (ok && rID) cloneID = *(int32_t *)gApi.unbox(rID);
        }
        if (cloneID >= 0) {
            *(int32_t *)((uint8_t *)ctx->shotDir  + 0x10) = tf.x;
            *(int32_t *)((uint8_t *)ctx->shotDir  + 0x14) = tf.y;
            *(int32_t *)((uint8_t *)ctx->shotSpin + 0x10) = 0;
            *(int32_t *)((uint8_t *)ctx->shotSpin + 0x14) = 0;
            *(int32_t *)((uint8_t *)ctx->shotData + 0x20) = ctx->activeActorID;

            int32_t fps = 60;
            void *runArgs[6] = { &cloneID, &fps, ctx->shotData, NULL, NULL, NULL };
            sd = callCached(ctx->m_worldRunSim, ctx->world, runArgs, &ok);
            if (ok && sd) ranNative = YES;
        }
    }

    if (ranNative) {
        void *evList = *(void **)((uint8_t *)sd + 0x18);
        if (evList) {
            ensureListMethods(evList, &ctx->m_listGetCount, &ctx->m_listGetItem);
            void *rCnt = ctx->m_listGetCount ? callCached(ctx->m_listGetCount, evList, NULL, &ok) : NULL;
            int32_t evCnt = (ok && rCnt) ? *(int32_t *)gApi.unbox(rCnt) : 0;

            for (int32_t ei = 0; ei < evCnt; ei++) {
                void *iArg[1] = { &ei };
                void *ev = callCached(ctx->m_listGetItem, evList, iArg, &ok);
                if (!ok || !ev) continue;

                uint8_t evType = *(uint8_t *)((uint8_t *)ev + 0x10);
                int32_t ticks  = *(int32_t *)((uint8_t *)ev + 0x14);
                int32_t aid1   = *(int32_t *)((uint8_t *)ev + 0x18);
                int32_t aid2   = *(int32_t *)((uint8_t *)ev + 0x1C);
                uint8_t ext1   = *(uint8_t *)((uint8_t *)ev + 0x20);
                uint8_t ext2   = *(uint8_t *)((uint8_t *)ev + 0x21);

                int u1 = findUnitByActor(ctx, aid1, ext1);
                int u2 = findUnitByActor(ctx, aid2, ext2);

                if (evType == 2 || (u1 == ctx->activeIdx && u2 < 0) || (u2 == ctx->activeIdx && u1 < 0)) {
                    if (u1 == ctx->activeIdx || u2 == ctx->activeIdx) wallBounces++;
                    continue;
                }
                if (u1 >= 0 && u2 >= 0 && u1 != u2) {
                    int lo = u1 < u2 ? u1 : u2, hi = u1 < u2 ? u2 : u1;
                    if (ticks - pairLastTick[lo][hi] < 3) continue;
                    pairLastTick[lo][hi] = ticks;
                    processCollisionPair(ctx, u1, u2, simHp, hitsTaken, hitsDealtByUnit,
                                         wallBounces, &treantBuffed, allyTouched,
                                         &hasFirstEnemyHit, &firstHitEnemyIdx, &bonusScore, &eo);
                }
            }
        }
        if (outPath || outPathLen) {
            eo.travelDist = extractPathFromShotData(ctx, sd, outPath, outPathLen);
        }
    } else {
        // Резервный пошаговый прогон (если RunSimulation недоступен)
        if (ctx->m_worldShoot && ctx->shotData) {
            *(int32_t *)((uint8_t *)ctx->shotDir  + 0x10) = tf.x;
            *(int32_t *)((uint8_t *)ctx->shotDir  + 0x14) = tf.y;
            *(int32_t *)((uint8_t *)ctx->shotData + 0x20) = ctx->activeActorID;
            void *shArgs[2] = { cloned, ctx->shotData };
            callCached(ctx->m_worldShoot, ctx->world, shArgs, &ok);
        }
        int32_t aid = ctx->activeActorID;
        void *idArg[1] = { &aid };
        void *actBall = callCached(ctx->m_sceneGetActor, cloned, idArg, NULL);
        if (actBall && (!ok || *(uint8_t *)((uint8_t *)actBall + 0x7C) != 0)) {
            if (gApi.m_applyForce) {
                void *afArgs[2] = { actBall, &tf };
                callCached(gApi.m_applyForce, NULL, afArgs, NULL);
            } else {
                *(S4Vec2Int *)((uint8_t *)actBall + 0x3C) = tf;
            }
            *(int32_t *)((uint8_t *)actBall + 0x38) = 1;
            *(uint8_t *)((uint8_t *)actBall + 0x7C) = 0;
            if (ctx->m_ballInvCache) callCached(ctx->m_ballInvCache, actBall, NULL, NULL);
            if (ctx->m_scenePrepare) callCached(ctx->m_scenePrepare, cloned, NULL, NULL);
        }

        int pLen = 0;
        S4Vec2Int prevP = actU->pos;
        if (outPath) outPath[pLen++] = prevP;
        int32_t fps = 60; uint8_t b0 = 0, b1 = 0;
        void *stArgs[3] = { &fps, &b0, &b1 };

        for (int step = 0; step < 150; step++) {
            callCached(ctx->m_sceneStep, cloned, stArgs, NULL);
            void *evList = ctx->m_sceneGetEvents ? callCached(ctx->m_sceneGetEvents, cloned, NULL, NULL) : NULL;
            if (evList) {
                void *mEC = NULL, *mEI = NULL;
                ensureListMethods(evList, &mEC, &mEI);
                void *rc = mEC ? callCached(mEC, evList, NULL, &ok) : NULL;
                int32_t evCnt = (ok && rc) ? *(int32_t *)gApi.unbox(rc) : 0;
                for (int32_t ei = 0; ei < evCnt; ei++) {
                    void *iA[1] = { &ei };
                    void *ev = callCached(mEI, evList, iA, NULL);
                    if (!ev) continue;
                    int32_t aid1 = callInt(ev, "get_SphereID");
                    int32_t aid2 = callInt(ev, "get_OtherID");
                    uint8_t ext1 = (uint8_t)callInt(ev, "get_SphereExternalID");
                    uint8_t ext2 = (uint8_t)callInt(ev, "get_OtherExternalID");
                    int u1 = findUnitByActor(ctx, aid1, ext1);
                    int u2 = findUnitByActor(ctx, aid2, ext2);
                    if ((u1 == ctx->activeIdx && u2 < 0) || (u2 == ctx->activeIdx && u1 < 0)) {
                        wallBounces++;
                    } else if (u1 >= 0 && u2 >= 0 && u1 != u2) {
                        int lo = u1 < u2 ? u1 : u2, hi = u1 < u2 ? u2 : u1;
                        if (step - pairLastTick[lo][hi] < 4) continue;
                        pairLastTick[lo][hi] = step;
                        processCollisionPair(ctx, u1, u2, simHp, hitsTaken, hitsDealtByUnit,
                                             wallBounces, &treantBuffed, allyTouched,
                                             &hasFirstEnemyHit, &firstHitEnemyIdx, &bonusScore, &eo);
                    }
                }
                if (ctx->m_sceneClearEvents) callCached(ctx->m_sceneClearEvents, cloned, NULL, NULL);
            }
            if (actBall && ctx->m_ballGetPos) {
                void *rp = callCached(ctx->m_ballGetPos, actBall, NULL, &ok);
                if (ok && rp) {
                    S4Vec2Int cp = *(S4Vec2Int *)gApi.unbox(rp);
                    eo.travelDist += hypot((double)(cp.x - prevP.x), (double)(cp.y - prevP.y));
                    prevP = cp;
                    if (outPath && (step % 2 == 0) && pLen < MAX_PATH_PTS - 1) outPath[pLen++] = cp;
                }
                if (step >= 10 && (step % 4 == 0) && *(uint8_t *)((uint8_t *)actBall + 0x7C) != 0) break;
            }
        }
        if (outPathLen) *outPathLen = pLen;
    }

    // Финальные позиции героев после удара (для AoE, сплеша и позиционной защиты!)
    S4Vec2Int endPos[MAX_UNITS];
    for (int i = 0; i < ctx->unitCount; i++) {
        endPos[i] = ctx->units[i].pos;
        if (ctx->units[i].actorID >= 0 && ctx->m_sceneGetActor && ctx->m_ballGetPos) {
            int32_t aid = ctx->units[i].actorID;
            void *aArg[1] = { &aid };
            void *b = callCached(ctx->m_sceneGetActor, cloned, aArg, &ok);
            if (ok && b) {
                void *rp = callCached(ctx->m_ballGetPos, b, NULL, &ok);
                if (ok && rp) endPos[i] = *(S4Vec2Int *)gApi.unbox(rp);
            }
        }
    }
    if (eo.travelDist < 1.0) {
        eo.travelDist = hypot((double)(endPos[ctx->activeIdx].x - actU->pos.x),
                              (double)(endPos[ctx->activeIdx].y - actU->pos.y));
    }

    // AoE конца хода (Гигант / Голем / Друид) и Сплеш / Стрелы (Орк / Маг / Стрелок / Бомбер / Дракон)
    if (actU->flags & HFLAG_GIANT_AOE) {
        S4Vec2Int myEnd = endPos[ctx->activeIdx];
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].isEnemy && ctx->units[i].alive && simHp[i] > 0.0) {
                if (hypot((double)(endPos[i].x - myEnd.x), (double)(endPos[i].y - myEnd.y)) < 980.0) {
                    simHp[i] -= (double)actU->damage * 0.72;
                    hitsTaken[i]++;
                    eo.hitMask[i] = YES;
                    bonusScore += 34.0;
                }
            }
        }
    }
    if (((actU->flags & HFLAG_SPLASH) || (actU->flags & HFLAG_ARCHER)) && hasFirstEnemyHit && firstHitEnemyIdx >= 0) {
        S4Vec2Int fp = ctx->units[firstHitEnemyIdx].pos;
        double rad = (actU->flags & HFLAG_ARCHER) ? 1120.0 : 880.0;
        for (int i = 0; i < ctx->unitCount; i++) {
            if (i != firstHitEnemyIdx && ctx->units[i].isEnemy && ctx->units[i].alive && simHp[i] > 0.0) {
                if (hypot((double)(ctx->units[i].pos.x - fp.x), (double)(ctx->units[i].pos.y - fp.y)) < rad) {
                    simHp[i] -= (double)actU->damage * ((actU->flags & HFLAG_ARCHER) ? 0.50 : 0.60);
                    hitsTaken[i]++;
                    eo.hitMask[i] = YES;
                    bonusScore += 25.0;
                }
            }
        }
    }

    // Освобождаем временный клон, если не в режиме переиспользования
    if (ownsClone) {
        if (cloneID >= 0 && ctx->m_worldSceneRemove) {
            void *remArg[1] = { &cloneID };
            callCached(ctx->m_worldSceneRemove, ctx->world, remArg, NULL);
        }
        if (ctx->m_sceneDestroy) callCached(ctx->m_sceneDestroy, cloned, NULL, NULL);
    }

    // === ОЦЕНКА УРОВНЯ БОГА (ПОБЕДА > МУЛЬТИКИЛЛ > СРЫВ ХОДА ВРАГА > УРОН > ПОЗИЦИЯ) ===
    int kills = 0, totalDmg = 0, totalEnemyHits = 0;
    double score = bonusScore;

    for (int i = 0; i < ctx->unitCount; i++) {
        if (!ctx->units[i].isEnemy || !ctx->units[i].alive) continue;
        double remHp = (simHp[i] > 0.0) ? simHp[i] : 0.0;
        double dealt = (double)ctx->units[i].hp - remHp;
        if (dealt > 0.0) {
            totalDmg += (int)llround(dealt);
            totalEnemyHits += hitsTaken[i];
            double maxH = (double)(ctx->units[i].maxHp > 0 ? ctx->units[i].maxHp : 1);
            double threat = 1.0 + (double)ctx->units[i].damage / 32.0 + (ctx->units[i].isNextEnemy ? 0.50 : 0.0);

            score += (dealt / maxH * 155.0 + dealt * 1.65) * threat;

            if (simHp[i] <= 0.0) {
                kills++;
                eo.killedMask[i] = YES;
                double killVal = (300.0 + (double)ctx->units[i].damage * 3.2) * (ctx->units[i].isNextEnemy ? 1.50 : 1.0);
                if (ctx->units[i].flags & HFLAG_REVIVER) killVal *= 0.85;
                score += killVal;

                // Анти-оверкилл: при равных убийствах лучше потратить лишний удар на живого врага
                double overkill = -simHp[i];
                score -= fmin(overkill * 0.22, 40.0);

                // Осторожно: взрыв Бомбера/Робота после смерти по нашим рядом стоящим союзникам
                if (ctx->units[i].flags & HFLAG_DEATH_BOMB) {
                    for (int a = 0; a < ctx->unitCount; a++) {
                        if (ctx->units[a].isAlly && ctx->units[a].alive) {
                            if (hypot((double)(endPos[a].x - endPos[i].x), (double)(endPos[a].y - endPos[i].y)) < 850.0) {
                                score -= 55.0;
                            }
                        }
                    }
                }
            } else if (remHp < maxH * 0.20) {
                score += 28.0;
            }
        }
    }

    // Мгновенная победа в матче (убили ВСЕХ оставшихся врагов) — абсолютный приоритет!
    if (kills >= ctx->totalAliveEnemies && ctx->totalAliveEnemies > 0) {
        score += 50000.0;
    } else if (kills >= 2) {
        score += (double)(kills * kills) * 140.0;
    }

    // Комбо-бонусы за серии ударов и отскоки от стен
    if (totalEnemyHits >= 2) {
        score += (double)(totalEnemyHits * totalEnemyHits) * ((actU->flags & HFLAG_BARBARIAN) ? 24.0 : 12.0);
    }
    if (((actU->flags & HFLAG_GOBLIN) || (actU->flags & HFLAG_WALL_BONUS)) && wallBounces >= 1 && hitsDealtByUnit[ctx->activeIdx] >= 1) {
        score += 32.0 * (double)wallBounces;
    }

    // Позиционная защита: не ставим своих кучкой прямо под следующего врага (если не выиграли на этом ходу)
    if (kills < ctx->totalAliveEnemies) {
        for (int e = 0; e < ctx->unitCount; e++) {
            if (!ctx->units[e].isEnemy || !ctx->units[e].alive || simHp[e] <= 0.0 || !ctx->units[e].isNextEnemy) continue;
            int closeAllies = 0;
            for (int a = 0; a < ctx->unitCount; a++) {
                if (ctx->units[a].isAlly && ctx->units[a].alive) {
                    if (hypot((double)(endPos[a].x - endPos[e].x), (double)(endPos[a].y - endPos[e].y)) < 680.0) {
                        closeAllies++;
                    }
                }
            }
            if (closeAllies >= 2) score -= 24.0 * (double)(closeAllies - 1);
        }
    }

    // Жёсткий штраф за пустой ход (никого не ударили и не бафнули)
    if (totalEnemyHits == 0 && !(actU->flags & HFLAG_ALLY_BUFFER)) {
        score -= 800.0;
    }

    eo.score = score;
    eo.kills = kills;
    eo.totalDmg = totalDmg;
    eo.enemyHits = totalEnemyHits;
    return eo;
}

static void addUniqueAngle(double *arr, int *cnt, int maxCnt, double ang) {
    if (*cnt >= maxCnt) return;
    while (ang > M_PI)  ang -= 2.0 * M_PI;
    while (ang < -M_PI) ang += 2.0 * M_PI;
    for (int i = 0; i < *cnt; i++) {
        double d = fabs(atan2(sin(ang - arr[i]), cos(ang - arr[i])));
        if (d < 0.014) return;
    }
    arr[(*cnt)++] = ang;
}

static S4MoveResult computeGodMove(double forceUserMult) {
    S4MoveResult res = {0};
    if (!initIL2API()) {
        snprintf(res.status, sizeof(res.status), "Нет IL2CPP API");
        return res;
    }

    double tStart = nowMs();
    void *engine = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!engine) {
        snprintf(res.status, sizeof(res.status), "Зайди в матч");
        return res;
    }

    int16_t ownerIdx = callInt16(engine, "get_OwnerIndex");
    void *unitOnTurn = callM(engine, "get_UnitOnTurn", 0, NULL, NULL);
    void *matchModel = readFieldPtr(engine, "matchModel");
    void *turnState  = readFieldPtr(engine, "turnState");
    void *physics    = readFieldPtr(engine, "physics");
    void *world      = physics ? readFieldPtr(physics, "world") : NULL;
    void *scene      = physics ? readFieldPtr(physics, "scene") : NULL;

    if (!unitOnTurn || !turnState || !world || !scene) {
        snprintf(res.status, sizeof(res.status), "Жду арену...");
        return res;
    }

    S4SimCtx ctx = {0};
    ctx.engine = engine;
    ctx.world = world;
    ctx.origScene = scene;
    ctx.reusableCloneID = -1;
    ctx.activeRawUnit = unitOnTurn;
    ctx.activeIdx = -1;
    ctx.activeActorID = -1;
    ctx.arenaHalfW = 1780.0;
    ctx.arenaHalfH = 2450.0;

    if (matchModel) {
        void *ts = readFieldPtr(matchModel, "tableSetup");
        if (ts) {
            int32_t tw = callInt(ts, "get_Width");
            int32_t th = callInt(ts, "get_Height");
            if (tw > 1000 && tw < 20000) ctx.arenaHalfW = (double)tw * 0.5;
            if (th > 1000 && th < 20000) ctx.arenaHalfH = (double)th * 0.5;
        }
    }

    int16_t nextEnemyUnitIdx = -1;
    if (matchModel) {
        int32_t oppIdx = (ownerIdx == 0) ? 1 : 0;
        int32_t zero = 0;
        void *iArgs[2] = { &oppIdx, &zero };
        void *nextOpp = callM(matchModel, "GetNextUnitInInitiative", 2, iArgs, NULL);
        if (nextOpp) nextEnemyUnitIdx = callInt16(nextOpp, "get_UnitIndex");
    }

    int16_t activeUIdx = callInt16(unitOnTurn, "get_UnitIndex");
    int32_t uCount = callInt(turnState, "get_MatchUnitCount");
    int nEnemies = 0;

    for (int32_t i = 0; i <= uCount + 3 && ctx.unitCount < MAX_UNITS; i++) {
        void *arg[1] = { &i };
        void *u = callM(turnState, "GetUnitAt", 1, arg, NULL);
        if (!u) continue;
        int16_t uid = callInt16(u, "get_UnitIndex");
        BOOL dup = NO;
        for (int k = 0; k < ctx.unitCount; k++) if (ctx.units[k].unitIndex == uid) { dup = YES; break; }
        if (dup) continue;

        S4UnitInfo info = {0};
        info.unitIndex   = uid;
        info.playerIndex = callInt16(u, "get_PlayerIndex");
        info.hp          = callInt(u, "get_Health");
        info.maxHp       = callInt(u, "get_TotalHealth");
        info.damage      = callInt(u, "get_Damage");
        info.mass        = callInt(u, "get_Mass");
        info.radius      = callInt(u, "get_Diameter") / 2;
        info.power       = callInt(u, "get_Power");
        info.pos         = callVec2(u, "get_Position");
        info.alive       = callBool(u, "get_IsAlive") && (info.hp > 0);
        info.playable    = callBool(u, "get_IsPlayable");
        info.isShared    = callBool(u, "get_IsSharedUnit") || (!info.playable && info.maxHp <= 0);
        info.isAlly      = !info.isShared && (info.playerIndex == ownerIdx);
        info.isEnemy     = !info.isShared && (info.playerIndex != ownerIdx);
        info.hasEnchant  = (callM(u, "get_Enchant", 0, NULL, NULL) != NULL);
        info.isNextEnemy = (info.isEnemy && uid == nextEnemyUnitIdx);
        info.rawUnit     = u;
        il2StrToC(callM(u, "get_Key", 0, NULL, NULL), info.key, sizeof(info.key));
        info.flags = classifyHeroKey(info.key);

        int32_t uid32 = uid;
        void *aArg[1] = { &uid32 };
        void *actor = callM(turnState, "GetUnitActor", 1, aArg, NULL);
        info.actorID    = actor ? callInt(actor, "get_ID") : -1;
        info.externalID = actor ? callByte(actor, "get_ExternalIdentifier") : 0;

        int slot = ctx.unitCount++;
        ctx.units[slot] = info;
        if (uid == activeUIdx) { ctx.activeIdx = slot; ctx.activeActorID = info.actorID; }
        if (info.isEnemy && info.alive) nEnemies++;
    }
    ctx.totalAliveEnemies = nEnemies;

    if (ctx.activeIdx < 0 || ctx.activeActorID < 0 || nEnemies == 0) {
        snprintf(res.status, sizeof(res.status), "Нет цели (вр:%d)", nEnemies);
        return res;
    }

    // Кэшируем методы движка
    void *engCls = gApi.obj_get_class(engine);
    void *wldCls = gApi.obj_get_class(world);
    void *scnCls = gApi.obj_get_class(scene);
    ctx.m_transformForce   = gApi.cls_get_method(engCls, "TransformForce", 2);
    ctx.m_worldSceneAdd    = gApi.cls_get_method(wldCls, "SceneAdd", 1);
    ctx.m_worldSceneRemove = gApi.cls_get_method(wldCls, "SceneRemove", 1);
    ctx.m_worldRunSim      = gApi.cls_get_method(wldCls, "RunSimulation", 6);
    ctx.m_worldShoot       = gApi.cls_get_method(wldCls, "Shoot", 2);
    ctx.m_sceneClone       = gApi.cls_get_method(scnCls, "Clone", 0);
    ctx.m_sceneUpdateClone = gApi.cls_get_method(scnCls, "UpdateSimulationClone", 1);
    ctx.m_sceneDestroy     = gApi.cls_get_method(scnCls, "Destroy", 0);
    ctx.m_sceneGetActor    = gApi.cls_get_method(scnCls, "GetActor", 1);
    ctx.m_sceneStep        = gApi.cls_get_method(scnCls, "Step", 3);
    ctx.m_sceneGetEvents   = gApi.cls_get_method(scnCls, "GetLastEvents", 0);
    ctx.m_sceneClearEvents = gApi.cls_get_method(scnCls, "ClearLastEvents", 0);
    ctx.m_scenePrepare     = gApi.cls_get_method(scnCls, "PrepareActors", 0);

    int32_t aid0 = ctx.activeActorID;
    void *idArg0[1] = { &aid0 };
    void *origBall = callCached(ctx.m_sceneGetActor, scene, idArg0, NULL);
    if (origBall) {
        void *bc = gApi.obj_get_class(origBall);
        ctx.m_ballGetPos   = gApi.cls_get_method(bc, "get_Position", 0);
        ctx.m_ballInvCache = gApi.cls_get_method(bc, "InvalidateUpdateCache", 0);
    }

    ctx.useRunSimulation = initReusableShotData(&ctx) && (ctx.m_worldRunSim != NULL);

    // Пытаемся создать ОДИН переиспользуемый клон (ускоряет поиск в 5 раз!)
    if (ctx.m_sceneClone && ctx.m_sceneUpdateClone && ctx.m_worldSceneAdd) {
        BOOL okC = NO;
        void *rc = callCached(ctx.m_sceneClone, scene, NULL, &okC);
        if (okC && rc) {
            if (!*(void **)((uint8_t *)rc + 0x70)) {
                *(void **)((uint8_t *)rc + 0x70) = *(void **)((uint8_t *)scene + 0x70);
            }
            void *aA[1] = { rc };
            void *rID = callCached(ctx.m_worldSceneAdd, world, aA, &okC);
            if (okC && rID) {
                ctx.reusableClone = rc;
                ctx.reusableCloneID = *(int32_t *)gApi.unbox(rID);
                ctx.canReuseClone = YES;
            }
        }
    }

    // Автокалибровка реальной 100% силы броска
    S4Vec2Int actP = ctx.units[ctx.activeIdx].pos;
    double centerAngle = atan2((double)(-actP.y), (double)(-actP.x));
    int32_t baseF = 10000;
    if (gLearnedMaxForce >= 1000 && gLearnedMaxForce <= 300000) baseF = gLearnedMaxForce;
    else if (gApi.cachedPowerMult >= 1000 && gApi.cachedPowerMult <= 300000) baseF = gApi.cachedPowerMult;
    ctx.maxForceInput = (int32_t)llround((double)baseF * forceUserMult);

    int dummyLen = 0;
    S4EvalOut probe = evaluateShot(&ctx, centerAngle, 1.0, NULL, &dummyLen);

    // Самопроверка переиспользования клона: сбрасывается ли позиция назад?
    if (ctx.canReuseClone && ctx.reusableClone && ctx.m_ballGetPos) {
        void *uA[1] = { scene };
        callCached(ctx.m_sceneUpdateClone, ctx.reusableClone, uA, NULL);
        void *bAfter = callCached(ctx.m_sceneGetActor, ctx.reusableClone, idArg0, NULL);
        if (bAfter) {
            BOOL okP = NO;
            void *rp = callCached(ctx.m_ballGetPos, bAfter, NULL, &okP);
            if (!okP || !rp) {
                ctx.canReuseClone = NO;
            } else {
                S4Vec2Int pReset = *(S4Vec2Int *)gApi.unbox(rp);
                if (abs(pReset.x - actP.x) > 5 || abs(pReset.y - actP.y) > 5) {
                    ctx.canReuseClone = NO;
                }
            }
        } else {
            ctx.canReuseClone = NO;
        }
    }

    if (probe.travelDist < 10.0 && ctx.useRunSimulation) {
        ctx.useRunSimulation = NO;
        probe = evaluateShot(&ctx, centerAngle, 1.0, NULL, &dummyLen);
    }
    // Если мы ещё не знаем реальный maxForce от свайпа — автоподбираем реалистичный 100% пробег (~5500..9000 ед.)
    if (gLearnedMaxForce == 0 && probe.travelDist > 10.0 && probe.travelDist < 3200.0) {
        int32_t savedF = ctx.maxForceInput;
        int32_t mults[3] = { 3, 6, 10 };
        double bestDist = probe.travelDist;
        int32_t bestF = savedF;
        for (int mi = 0; mi < 3; mi++) {
            ctx.maxForceInput = savedF * mults[mi];
            S4EvalOut p2 = evaluateShot(&ctx, centerAngle, 1.0, NULL, &dummyLen);
            if (p2.travelDist > bestDist * 1.15) {
                bestDist = p2.travelDist;
                bestF = ctx.maxForceInput;
                if (bestDist >= 5500.0) break;
            } else {
                break; // TransformForce уже упёрся в потолок скорости
            }
        }
        ctx.maxForceInput = bestF;
    }

    // === ГЕНЕРАЦИЯ БОЖЕСТВЕННЫХ КАНДИДАТОВ ===
    double candAngles[420];
    int nCand = 0;

    // 1. Прямые удары + тонкие резки по каждому врагу (двойные отскоки и рикошеты)
    const double cutsDeg[11] = { 0.0, -2.2, 2.2, -5.0, 5.0, -8.5, 8.5, -13.0, 13.0, -19.0, 19.0 };
    for (int i = 0; i < ctx.unitCount; i++) {
        if (!ctx.units[i].isEnemy || !ctx.units[i].alive) continue;
        double aE = atan2((double)(ctx.units[i].pos.y - actP.y), (double)(ctx.units[i].pos.x - actP.x));
        for (int c = 0; c < 11; c++) {
            addUniqueAngle(candAngles, &nCand, 420, aE + cutsDeg[c] * M_PI / 180.0);
        }
    }

    // 2. ТОЛКНУТЬ ВРАГА В СОЮЗНИКА (фантомный шар позади врага по линии Союзник -> Враг!)
    for (int e = 0; e < ctx.unitCount; e++) {
        if (!ctx.units[e].isEnemy || !ctx.units[e].alive) continue;
        double ex = (double)ctx.units[e].pos.x, ey = (double)ctx.units[e].pos.y;
        double hitDist = (double)(ctx.units[ctx->activeIdx].radius + ctx.units[e].radius);
        for (int a = 0; a < ctx.unitCount; a++) {
            if (!ctx.units[a].isAlly || !ctx.units[a].alive || a == ctx.activeIdx) continue;
            double dx = (double)ctx.units[a].pos.x - ex;
            double dy = (double)ctx.units[a].pos.y - ey;
            double d = hypot(dx, dy);
            if (d > 10.0) {
                double gx = ex - (dx / d) * hitDist;
                double gy = ey - (dy / d) * hitDist;
                double ang = atan2(gy - (double)actP.y, gx - (double)actP.x);
                addUniqueAngle(candAngles, &nCand, 420, ang);
                addUniqueAngle(candAngles, &nCand, 420, ang + 2.5 * M_PI / 180.0);
                addUniqueAngle(candAngles, &nCand, 420, ang - 2.5 * M_PI / 180.0);
            }
        }
    }

    // 3. ТОЛКНУТЬ СОЮЗНИКА ВО ВРАГА (бильярдный запуск союзника строго во врага!)
    for (int a = 0; a < ctx.unitCount; a++) {
        if (!ctx.units[a].isAlly || !ctx.units[a].alive || a == ctx.activeIdx) continue;
        double ax = (double)ctx.units[a].pos.x, ay = (double)ctx.units[a].pos.y;
        double aA = atan2(ay - (double)actP.y, ax - (double)actP.x);
        addUniqueAngle(candAngles, &nCand, 420, aA);
        double hitDist = (double)(ctx.units[ctx->activeIdx].radius + ctx.units[a].radius);
        for (int e = 0; e < ctx.unitCount; e++) {
            if (!ctx.units[e].isEnemy || !ctx.units[e].alive) continue;
            double dx = (double)ctx.units[e].pos.x - ax;
            double dy = (double)ctx.units[e].pos.y - ay;
            double d = hypot(dx, dy);
            if (d > 10.0) {
                double gx = ax - (dx / d) * hitDist;
                double gy = ay - (dy / d) * hitDist;
                double ang = atan2(gy - (double)actP.y, gx - (double)actP.x);
                addUniqueAngle(candAngles, &nCand, 420, ang);
                addUniqueAngle(candAngles, &nCand, 420, ang + 2.5 * M_PI / 180.0);
                addUniqueAngle(candAngles, &nCand, 420, ang - 2.5 * M_PI / 180.0);
            }
        }
    }

    // 4. РИКОШЕТЫ ОТ ВСЕХ 4 СТЕН (зеркальные отражения целей)
    double effW = ctx.arenaHalfW - (double)ctx.units[ctx->activeIdx].radius;
    double effH = ctx.arenaHalfH - (double)ctx.units[ctx->activeIdx].radius;
    for (int i = 0; i < ctx.unitCount; i++) {
        if (!ctx.units[i].isEnemy || !ctx.units[i].alive) continue;
        double ex = (double)ctx.units[i].pos.x, ey = (double)ctx.units[i].pos.y;
        double mx[4] = { -2.0 * effW - ex,  2.0 * effW - ex, ex,               ex              };
        double my[4] = { ey,                ey,              -2.0 * effH - ey, 2.0 * effH - ey };
        for (int w = 0; w < 4; w++) {
            double aB = atan2(my[w] - (double)actP.y, mx[w] - (double)actP.x);
            addUniqueAngle(candAngles, &nCand, 420, aB);
            addUniqueAngle(candAngles, &nCand, 420, aB + 2.2 * M_PI / 180.0);
            addUniqueAngle(candAngles, &nCand, 420, aB - 2.2 * M_PI / 180.0);
        }
    }

    // 5. Пинбол в зазоры между парами врагов / враг+союзник
    for (int i = 0; i < ctx.unitCount; i++) {
        if (!ctx.units[i].isEnemy || !ctx.units[i].alive) continue;
        for (int j = 0; j < ctx.unitCount; j++) {
            if (j == i || j == ctx.activeIdx || !ctx.units[j].alive || ctx.units[j].isShared) continue;
            double mx = 0.5 * ((double)ctx.units[i].pos.x + (double)ctx.units[j].pos.x);
            double my = 0.5 * ((double)ctx.units[i].pos.y + (double)ctx.units[j].pos.y);
            addUniqueAngle(candAngles, &nCand, 420, atan2(my - (double)actP.y, mx - (double)actP.x));
        }
    }

    // 6. Полный круговой скан 360° (каждые 4° — ловит любые 2-3 стенные трикшоты!)
    for (int deg = 0; deg < 360; deg += 4) {
        addUniqueAngle(candAngles, &nCand, 420, (double)deg * M_PI / 180.0);
    }

    // === ЭТАП 1: Прогон всех кандидатов ===
    double topScores[8];
    double topAngles[8];
    for (int t = 0; t < 8; t++) { topScores[t] = -1e9; topAngles[t] = 0.0; }

    S4EvalOut bestEo = {0};
    bestEo.score = -1e9;
    double bestAngle = candAngles[0];
    double bestPower = 1.0;
    int simCount = 0;

    for (int c = 0; c < nCand; c++) {
        if (c >= 90 && nowMs() - tStart > 420.0) break;
        S4EvalOut eo = evaluateShot(&ctx, candAngles[c], 1.0, NULL, NULL);
        simCount++;
        if (eo.score > bestEo.score) {
            bestEo = eo;
            bestAngle = candAngles[c];
            bestPower = 1.0;
        }
        for (int t = 0; t < 8; t++) {
            if (eo.score > topScores[t]) {
                BOOL near = NO;
                for (int prev = 0; prev < t; prev++) {
                    double diff = fabs(atan2(sin(candAngles[c] - topAngles[prev]), cos(candAngles[c] - topAngles[prev])));
                    if (diff < 0.075) { near = YES; break; }
                }
                if (!near) {
                    for (int s = 7; s > t; s--) { topScores[s] = topScores[s-1]; topAngles[s] = topAngles[s-1]; }
                    topScores[t] = eo.score;
                    topAngles[t] = candAngles[c];
                }
                break;
            }
        }
    }

    // === ЭТАП 2: Точная доводка Топ-8 пиков (±3° шаг 0.6° и 3 силы броска) ===
    const double powers[3] = { 1.0, 0.78, 0.56 };
    for (int t = 0; t < 8; t++) {
        if (topScores[t] <= -1e8) continue;
        for (int st = -5; st <= 5; st++) {
            if (nowMs() - tStart > 650.0) break;
            double ang = topAngles[t] + (double)st * (0.6 * M_PI / 180.0);
            int pMax = (t < 4 && abs(st) <= 2) ? 3 : 1;
            for (int pi = 0; pi < pMax; pi++) {
                if (st == 0 && pi == 0) continue;
                S4EvalOut eo = evaluateShot(&ctx, ang, powers[pi], NULL, NULL);
                simCount++;
                if (eo.score > bestEo.score) {
                    bestEo = eo;
                    bestAngle = ang;
                    bestPower = powers[pi];
                }
            }
        }
    }

    // === ЭТАП 3: Хирургическая микро-доводка ±0.9° (шаг 0.15°) + фильтр стабильности ===
    double microAngles[13];
    S4EvalOut microEos[13];
    int mCnt = 0;
    double centerBest = bestAngle;
    for (int st = -6; st <= 6; st++) {
        if (nowMs() - tStart > 760.0) break;
        double ang = centerBest + (double)st * (0.15 * M_PI / 180.0);
        microAngles[mCnt] = ang;
        microEos[mCnt] = evaluateShot(&ctx, ang, bestPower, NULL, NULL);
        simCount++;
        mCnt++;
    }
    if (mCnt >= 3) {
        double bestRobust = -1e9;
        for (int i = 0; i < mCnt; i++) {
            double left  = (i > 0) ? microEos[i - 1].score : microEos[i].score;
            double right = (i + 1 < mCnt) ? microEos[i + 1].score : microEos[i].score;
            double robust = microEos[i].score * 0.74 + (left + right) * 0.13;
            if (robust > bestRobust) {
                bestRobust = robust;
                bestEo = microEos[i];
                bestAngle = microAngles[i];
            }
        }
    }

    // Гарантированный fallback: никогда не бить в пустую стену на 0°
    if (bestEo.enemyHits == 0 && bestEo.score < 5.0) {
        double bestTargetMetric = -1e9;
        for (int i = 0; i < ctx.unitCount; i++) {
            if (!ctx.units[i].isEnemy || !ctx.units[i].alive) continue;
            double d = hypot((double)(ctx.units[i].pos.x - actP.x), (double)(ctx.units[i].pos.y - actP.y));
            double m = 10000.0 / (double)(ctx.units[i].hp + 10) - d * 0.02;
            if (m > bestTargetMetric) {
                bestTargetMetric = m;
                bestAngle = atan2((double)(ctx.units[i].pos.y - actP.y), (double)(ctx.units[i].pos.x - actP.x));
                bestPower = 1.0;
            }
        }
    }

    // Финальный прогон победителя с записью точной траектории
    S4EvalOut finalEo = evaluateShot(&ctx, bestAngle, bestPower, res.path, &res.pathLen);

    // Освобождаем переиспользуемый клон
    if (ctx.reusableCloneID >= 0 && ctx.m_worldSceneRemove) {
        void *remArg[1] = { &ctx.reusableCloneID };
        callCached(ctx.m_worldSceneRemove, world, remArg, NULL);
    }
    if (ctx.reusableClone && ctx.m_sceneDestroy) {
        callCached(ctx.m_sceneDestroy, ctx.reusableClone, NULL, NULL);
    }

    res.ok = YES;
    res.bestAngle = bestAngle;
    res.bestPower = bestPower;
    res.bestScore = finalEo.score;
    res.targetForceMag = (int32_t)llround((double)ctx.maxForceInput * bestPower);
    res.kills = finalEo.kills;
    res.totalDmg = finalEo.totalDmg;
    res.enemyHits = finalEo.enemyHits;
    res.allyComboHits = finalEo.allyComboHits;
    res.simCount = simCount;
    res.ownerIdx = ownerIdx;
    res.activeIdx = ctx.activeIdx;
    res.unitCount = ctx.unitCount;
    memcpy(res.units, ctx.units, sizeof(res.units));
    memcpy(res.killedMask, finalEo.killedMask, sizeof(res.killedMask));
    memcpy(res.hitMask, finalEo.hitMask, sizeof(res.hitMask));
    memcpy(res.allyComboMask, finalEo.allyComboMask, sizeof(res.allyComboMask));

    double elapsed = nowMs() - tStart;
    snprintf(res.status, sizeof(res.status), "%s | Уб:%d Ур:%d С:%d | %dсл %.0fмс",
             ctx.units[ctx.activeIdx].key, finalEo.kills, finalEo.totalDmg, finalEo.allyComboHits, simCount, elapsed);
    return res;
}

// ================= ЭМУЛЯЦИЯ КАСАНИЙ С ЗАМКНУТОЙ ДОВОДКОЙ (CLOSED-LOOP) =================
@interface S4FakeTouch : UITouch
@property (nonatomic, assign) CGPoint s4Loc;
@property (nonatomic, assign) CGPoint s4Prev;
@property (nonatomic, assign) UITouchPhase s4Phase;
@property (nonatomic, assign) NSTimeInterval s4Time;
@property (nonatomic, weak) UIWindow *s4Win;
@property (nonatomic, weak) UIView *s4View;
@end

@implementation S4FakeTouch
- (CGPoint)locationInView:(UIView *)v {
    return (!v || !self.s4Win) ? self.s4Loc : [v convertPoint:self.s4Loc fromView:self.s4Win];
}
- (CGPoint)previousLocationInView:(UIView *)v {
    return (!v || !self.s4Win) ? self.s4Prev : [v convertPoint:self.s4Prev fromView:self.s4Win];
}
- (UITouchPhase)phase { return self.s4Phase; }
- (NSTimeInterval)timestamp { return self.s4Time; }
- (NSUInteger)tapCount { return 1; }
- (UIWindow *)window { return self.s4Win; }
- (UIView *)view { return self.s4View; }
- (UITouchType)type { return UITouchTypeDirect; }
- (CGFloat)majorRadius { return 16.0; }
- (CGFloat)majorRadiusTolerance { return 5.0; }
- (CGFloat)force { return 0.0; }
- (CGFloat)maximumPossibleForce { return 0.0; }
@end

@interface S4FakeEvent : UIEvent
@property (nonatomic, strong) NSSet<UITouch *> *s4Touches;
@property (nonatomic, assign) NSTimeInterval s4Time;
@end

@implementation S4FakeEvent
- (UIEventType)type { return UIEventTypeTouches; }
- (UIEventSubtype)subtype { return UIEventSubtypeNone; }
- (NSTimeInterval)timestamp { return self.s4Time; }
- (NSSet<UITouch *> *)allTouches { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForWindow:(UIWindow *)w { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForView:(UIView *)v { return self.s4Touches; }
- (NSArray<UITouch *> *)coalescedTouchesForTouch:(UITouch *)t { return t ? @[t] : @[]; }
- (NSArray<UITouch *> *)predictedTouchesForTouch:(UITouch *)t { return @[]; }
@end

@interface S4PassView : UIView
@end
@implementation S4PassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *hit = [super hitTest:p withEvent:e];
    return (hit == self) ? nil : hit;
}
@end

@interface S4GodBot : NSObject
@property (nonatomic, strong) S4PassView *overlay;
@property (nonatomic, strong) CAShapeLayer *pathLayer;
@property (nonatomic, strong) CAShapeLayer *dotLayer;
@property (nonatomic, strong) CAShapeLayer *killLayer;
@property (nonatomic, strong) CAShapeLayer *allyLayer;
@property (nonatomic, strong) UIButton *goBtn;
@property (nonatomic, strong) UIButton *lineBtn;
@property (nonatomic, strong) UIButton *cfgBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIButton *autoPlayBtn;
@property (nonatomic, strong) UILabel *forceLbl;
@property (nonatomic, weak) UIWindow *gameWindow;
@property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL autoPlay;
@property (nonatomic, assign) double forceMult;
@property (nonatomic, assign) int16_t lastAutoTurnID;
@end

static IMP gOrigSendEvent = NULL;

@implementation S4GodBot

+ (instancetype)shared {
    static S4GodBot *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [S4GodBot new]; });
    return inst;
}

- (instancetype)init {
    if (self = [super init]) {
        _autoPlay = NO;
        _lastAutoTurnID = -999;
        float saved = [[NSUserDefaults standardUserDefaults] floatForKey:@"s4_god_force_v3"];
        _forceMult = (saved >= 0.3f && saved <= 5.0f) ? (double)saved : 1.0;
    }
    return self;
}

- (UIButton *)mkBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s bg:(UIColor *)c {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    b.backgroundColor = c;
    b.layer.cornerRadius = 8;
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)attachToWindow:(UIWindow *)window {
    if (self.overlay || !window) return;
    self.gameWindow = window;

    self.overlay = [[S4PassView alloc] initWithFrame:window.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:self.overlay];

    self.pathLayer = [CAShapeLayer layer];
    self.pathLayer.fillColor = [UIColor clearColor].CGColor;
    self.pathLayer.strokeColor = [UIColor colorWithRed:0.15 green:1.0 blue:0.35 alpha:0.95].CGColor;
    self.pathLayer.lineWidth = 3.2;
    self.pathLayer.lineCap = kCALineCapRound;
    self.pathLayer.lineJoin = kCALineJoinRound;
    [self.overlay.layer addSublayer:self.pathLayer];

    self.killLayer = [CAShapeLayer layer];
    self.killLayer.fillColor = [UIColor colorWithRed:1.0 green:0.15 blue:0.15 alpha:0.25].CGColor;
    self.killLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.2 blue:0.2 alpha:0.95].CGColor;
    self.killLayer.lineWidth = 2.6;
    [self.overlay.layer addSublayer:self.killLayer];

    self.allyLayer = [CAShapeLayer layer];
    self.allyLayer.fillColor = [UIColor colorWithRed:0.1 green:0.85 blue:1.0 alpha:0.20].CGColor;
    self.allyLayer.strokeColor = [UIColor colorWithRed:0.1 green:0.88 blue:1.0 alpha:0.95].CGColor;
    self.allyLayer.lineWidth = 2.4;
    [self.overlay.layer addSublayer:self.allyLayer];

    self.dotLayer = [CAShapeLayer layer];
    self.dotLayer.fillColor = [UIColor colorWithRed:1.0 green:0.85 blue:0.1 alpha:0.95].CGColor;
    self.dotLayer.strokeColor = [UIColor blackColor].CGColor;
    self.dotLayer.lineWidth = 1.2;
    [self.overlay.layer addSublayer:self.dotLayer];

    CGFloat w = window.bounds.size.width;
    self.goBtn = [self mkBtn:@"ХОД" frame:CGRectMake(w - 154, 52, 52, 30)
                         sel:@selector(onTapGo)
                          bg:[UIColor colorWithRed:0.1 green:0.72 blue:0.28 alpha:0.95]];
    self.goBtn.layer.cornerRadius = 15;
    [self.overlay addSubview:self.goBtn];

    self.lineBtn = [self mkBtn:@"ЛИН" frame:CGRectMake(w - 98, 52, 50, 30)
                           sel:@selector(onTapLine)
                            bg:[UIColor colorWithRed:0.15 green:0.48 blue:0.88 alpha:0.95]];
    self.lineBtn.layer.cornerRadius = 15;
    [self.overlay addSubview:self.lineBtn];

    self.cfgBtn = [self mkBtn:@"⚙" frame:CGRectMake(w - 44, 52, 30, 30)
                          sel:@selector(togglePanel)
                           bg:[UIColor colorWithWhite:0.14 alpha:0.9]];
    self.cfgBtn.layer.cornerRadius = 15;
    [self.overlay addSubview:self.cfgBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 266, 86, 252, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.84];
    self.statusLbl.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"GOD-AI v3 (Full Combo)";
    [self.overlay addSubview:self.statusLbl];

    self.panel = [[UIView alloc] initWithFrame:CGRectMake(w - 216, 112, 202, 108)];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    self.panel.layer.cornerRadius = 12;
    self.panel.hidden = YES;
    [self.overlay addSubview:self.panel];

    self.autoPlayBtn = [self mkBtn:@"Авто-бой: ВЫКЛ" frame:CGRectMake(10, 10, 182, 28)
                               sel:@selector(toggleAutoPlay)
                                bg:[UIColor colorWithWhite:0.25 alpha:1.0]];
    [self.panel addSubview:self.autoPlayBtn];

    [self.panel addSubview:[self mkBtn:@"-" frame:CGRectMake(10, 46, 36, 26)
                                   sel:@selector(forceMinus) bg:[UIColor colorWithWhite:0.25 alpha:1.0]]];
    self.forceLbl = [[UILabel alloc] initWithFrame:CGRectMake(50, 46, 102, 26)];
    self.forceLbl.textColor = [UIColor whiteColor];
    self.forceLbl.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.forceLbl.textAlignment = NSTextAlignmentCenter;
    self.forceLbl.text = [NSString stringWithFormat:@"Сила: %.0f%%", self.forceMult * 100.0];
    [self.panel addSubview:self.forceLbl];
    [self.panel addSubview:[self mkBtn:@"+" frame:CGRectMake(156, 46, 36, 26)
                                   sel:@selector(forcePlus) bg:[UIColor colorWithWhite:0.25 alpha:1.0]]];

    [self.panel addSubview:[self mkBtn:@"Скрыть линию" frame:CGRectMake(10, 78, 182, 22)
                                   sel:@selector(clearLines) bg:[UIColor colorWithWhite:0.18 alpha:1.0]]];

    [NSTimer scheduledTimerWithTimeInterval:0.8 repeats:YES block:^(NSTimer *t) {
        [self autoPlayTick];
    }];
}

- (void)togglePanel { self.panel.hidden = !self.panel.hidden; }
- (void)clearLines {
    self.pathLayer.path = NULL;
    self.dotLayer.path  = NULL;
    self.killLayer.path = NULL;
    self.allyLayer.path = NULL;
}

- (void)toggleAutoPlay {
    self.autoPlay = !self.autoPlay;
    [self.autoPlayBtn setTitle:(self.autoPlay ? @"Авто-бой: ВКЛ" : @"Авто-бой: ВЫКЛ") forState:UIControlStateNormal];
    self.autoPlayBtn.backgroundColor = self.autoPlay
        ? [UIColor colorWithRed:0.82 green:0.32 blue:0.12 alpha:1.0]
        : [UIColor colorWithWhite:0.25 alpha:1.0];
}

- (void)forceMinus { self.forceMult = fmax(0.35, self.forceMult - 0.15); [self saveForce]; }
- (void)forcePlus  { self.forceMult = fmin(4.00, self.forceMult + 0.15); [self saveForce]; }
- (void)saveForce {
    self.forceLbl.text = [NSString stringWithFormat:@"Сила: %.0f%%", self.forceMult * 100.0];
    [[NSUserDefaults standardUserDefaults] setFloat:(float)self.forceMult forKey:@"s4_god_force_v3"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)recordTouch:(UIEvent *)event window:(UIWindow *)window {
    if (!self.overlay) return;
    for (UITouch *t in [event touchesForWindow:window]) {
        if (t.phase == UITouchPhaseBegan && t.view && ![t.view isDescendantOfView:self.overlay]) {
            self.gameWindow = window;
            self.gameView = t.view;
            break;
        }
    }
}

- (UIView *)findUnityViewIn:(UIView *)root {
    if ([NSStringFromClass([root class]) containsString:@"Unity"]) return root;
    for (UIView *sub in root.subviews) {
        UIView *f = [self findUnityViewIn:sub];
        if (f) return f;
    }
    return nil;
}

- (void)autoPlayTick {
    if (!self.autoPlay || self.busy || !initIL2API()) return;
    void *engine = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!engine) { self.lastAutoTurnID = -999; return; }
    if (!callBool(engine, "get_IsOwnerOnTurn")) return;
    int16_t tid = callInt16(engine, "get_TurnID");
    if (tid == self.lastAutoTurnID) return;
    self.lastAutoTurnID = tid;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.autoPlay && !self.busy) [self executeMoveWithSwipe:YES];
    });
}

- (void)onTapGo   { [self executeMoveWithSwipe:YES]; }
- (void)onTapLine { [self executeMoveWithSwipe:NO];  }

- (void)executeMoveWithSwipe:(BOOL)doSwipe {
    if (self.busy || !self.gameWindow) return;
    self.busy = YES;
    self.statusLbl.text = @"Считаю God-Mode...";

    dispatch_async(dispatch_get_main_queue(), ^{
        S4MoveResult res = computeGodMove(self.forceMult);
        self.statusLbl.text = [NSString stringWithUTF8String:res.status];

        if (!res.ok) {
            self.busy = NO;
            return;
        }

        S4Proj proj = buildProjection(res.ownerIdx, self.overlay.bounds.size);
        [self drawResult:res proj:proj];

        if (doSwipe) {
            [self performPreciseSwipe:res proj:proj];
        } else {
            self.busy = NO;
        }
    });
}

- (void)drawResult:(S4MoveResult)res proj:(S4Proj)proj {
    [self clearLines];
    UIBezierPath *bp = [UIBezierPath bezierPath];
    UIBezierPath *dp = [UIBezierPath bezierPath];
    UIBezierPath *kp = [UIBezierPath bezierPath];
    UIBezierPath *ap = [UIBezierPath bezierPath];

    if (res.pathLen >= 2) {
        for (int i = 0; i < res.pathLen; i++) {
            CGPoint pt = physToScreen(proj, res.path[i]);
            if (i == 0) {
                [bp moveToPoint:pt];
                [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x - 5, pt.y - 5, 10, 10)]];
            } else {
                [bp addLineToPoint:pt];
            }
            if (i == res.pathLen - 1) {
                [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x - 6, pt.y - 6, 12, 12)]];
            }
        }
    }

    for (int i = 0; i < res.unitCount; i++) {
        if (!res.units[i].alive) continue;
        if (res.units[i].isEnemy && (res.hitMask[i] || res.killedMask[i])) {
            CGPoint ep = physToScreen(proj, res.units[i].pos);
            CGFloat r = res.killedMask[i] ? 22.0 : 16.0;
            [kp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(ep.x - r, ep.y - r, r * 2, r * 2)]];
            if (res.killedMask[i]) {
                [kp moveToPoint:CGPointMake(ep.x - 9, ep.y - 9)];
                [kp addLineToPoint:CGPointMake(ep.x + 9, ep.y + 9)];
                [kp moveToPoint:CGPointMake(ep.x + 9, ep.y - 9)];
                [kp addLineToPoint:CGPointMake(ep.x - 9, ep.y + 9)];
            }
        } else if (res.units[i].isAlly && res.allyComboMask[i]) {
            CGPoint pp = physToScreen(proj, res.units[i].pos);
            [ap appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pp.x - 19, pp.y - 19, 38, 38)]];
        }
    }

    self.pathLayer.path = bp.CGPath;
    self.dotLayer.path  = dp.CGPath;
    self.killLayer.path = kp.CGPath;
    self.allyLayer.path = ap.CGPath;
}

- (void)performPreciseSwipe:(S4MoveResult)res proj:(S4Proj)proj {
    UIView *targetView = self.gameView ?: [self findUnityViewIn:self.gameWindow] ?: self.gameWindow.rootViewController.view;
    if (!targetView) { self.busy = NO; return; }

    S4Vec2Int p0 = res.units[res.activeIdx].pos;
    S4Vec2Int p1 = {
        p0.x + (int32_t)llround(cos(res.bestAngle) * 1000.0),
        p0.y + (int32_t)llround(sin(res.bestAngle) * 1000.0)
    };
    CGPoint s0 = physToScreen(proj, p0);
    CGPoint s1 = physToScreen(proj, p1);
    double dx = (double)(s1.x - s0.x), dy = (double)(s1.y - s0.y);
    double len = hypot(dx, dy);
    if (len < 1e-3) {
        double flip = (res.ownerIdx == 1) ? -1.0 : 1.0;
        dx = cos(res.bestAngle) * flip;
        dy = -sin(res.bestAngle) * flip;
        len = 1.0;
    }
    dx /= len; dy /= len;

    CGRect b = self.gameWindow.bounds;
    CGFloat minX = 24.0, maxX = b.size.width - 24.0;
    CGFloat minY = 135.0, maxY = b.size.height - 170.0;
    CGFloat cx = b.size.width * 0.5;
    CGFloat cy = b.size.height * 0.50;
    __block CGFloat pull = (CGFloat)(165.0 * res.bestPower);

    CGPoint startPt = CGPointMake(cx + (CGFloat)dx * pull * 0.45, cy + (CGFloat)dy * pull * 0.45);
    startPt.x = fmin(fmax(startPt.x, minX + 10.0), maxX - 10.0);
    startPt.y = fmin(fmax(startPt.y, minY + 10.0), maxY - 10.0);

    __block CGPoint dragVec = CGPointMake((CGFloat)(-dx * pull), (CGFloat)(-dy * pull));

    S4FakeTouch *t = [S4FakeTouch new];
    t.s4Win = self.gameWindow; t.s4View = targetView;
    t.s4Loc = startPt; t.s4Prev = startPt;
    t.s4Phase = UITouchPhaseBegan; t.s4Time = CACurrentMediaTime();

    NSSet *set = [NSSet setWithObject:t];
    S4FakeEvent *ev = [S4FakeEvent new];
    ev.s4Touches = set; ev.s4Time = t.s4Time;

    [targetView touchesBegan:set withEvent:ev];

    __block int step = 0;
    const int rampSteps = 8;
    const int tuneSteps = 10; // Шаги замкнутой самодоводки по реальному currentTurnInput.force!
    const int totalSteps = rampSteps + tuneSteps;
    double targetAngle = res.bestAngle;
    double targetPower = res.bestPower;

    [NSTimer scheduledTimerWithTimeInterval:0.020 repeats:YES block:^(NSTimer *timer) {
        step++;
        if (step <= rampSteps) {
            CGFloat f = (CGFloat)step / (CGFloat)rampSteps;
            CGPoint nextPt = CGPointMake(startPt.x + dragVec.x * f, startPt.y + dragVec.y * f);
            nextPt.x = fmin(fmax(nextPt.x, minX), maxX);
            nextPt.y = fmin(fmax(nextPt.y, minY), maxY);
            t.s4Prev = t.s4Loc;
            t.s4Loc = nextPt;
            t.s4Phase = UITouchPhaseMoved;
            t.s4Time = CACurrentMediaTime();
            ev.s4Time = t.s4Time;
            [targetView touchesMoved:set withEvent:ev];
        } else if (step < totalSteps) {
            // Замкнутая самодоводка: читаем живой вектор силы игры и докручиваем до <0.3°!
            S4Vec2Int liveF = {0, 0};
            if (readLiveAimForce(&liveF)) {
                double liveAng = atan2((double)liveF.y, (double)liveF.x);
                double errAng = atan2(sin(targetAngle - liveAng), cos(targetAngle - liveAng));

                // В экранных координатах (+Y вниз) поворот физ. угла на +errAng = поворот экрана на -errAng
                double rot = -errAng * 0.72;
                double cr = cos(rot), sr = sin(rot);
                CGFloat vx = t.s4Loc.x - startPt.x;
                CGFloat vy = t.s4Loc.y - startPt.y;
                CGFloat nx = (CGFloat)(vx * cr - vy * sr);
                CGFloat ny = (CGFloat)(vx * sr + vy * cr);

                // Если сила не 100%, подгоняем и длину натяжения
                if (targetPower < 0.98 && gLearnedMaxForce > 500) {
                    double liveMag = hypot((double)liveF.x, (double)liveF.y);
                    double wantMag = (double)gLearnedMaxForce * targetPower;
                    if (liveMag > 10.0) {
                        double ratio = fmin(fmax(wantMag / liveMag, 0.85), 1.15);
                        nx *= (CGFloat)(1.0 + (ratio - 1.0) * 0.55);
                        ny *= (CGFloat)(1.0 + (ratio - 1.0) * 0.55);
                    }
                }

                CGPoint nextPt = CGPointMake(startPt.x + nx, startPt.y + ny);
                nextPt.x = fmin(fmax(nextPt.x, minX), maxX);
                nextPt.y = fmin(fmax(nextPt.y, minY), maxY);
                t.s4Prev = t.s4Loc;
                t.s4Loc = nextPt;

                // Если уже попали идеально (< 0.25°), не ждём оставшиеся тики — сразу бьём!
                if (fabs(errAng) < 0.0045 && step >= rampSteps + 3) {
                    step = totalSteps - 1;
                }
            }
            t.s4Phase = UITouchPhaseMoved;
            t.s4Time = CACurrentMediaTime();
            ev.s4Time = t.s4Time;
            [targetView touchesMoved:set withEvent:ev];
        } else {
            t.s4Phase = UITouchPhaseEnded;
            t.s4Time = CACurrentMediaTime();
            ev.s4Time = t.s4Time;
            [targetView touchesEnded:set withEvent:ev];
            [timer invalidate];
            self.busy = NO;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self clearLines];
            });
        }
    }];
}

@end

static void swizzled_sendEvent(id self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) [[S4GodBot shared] recordTouch:event window:(UIWindow *)self];
    ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, event);
}

static UIWindow *getActiveWindow(void) {
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (s.activationState == UISceneActivationStateForegroundActive && [s isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)s;
            for (UIWindow *w in ws.windows) if (w.isKeyWindow) return w;
            if (ws.windows.count) return ws.windows.firstObject;
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

__attribute__((constructor))
static void initS4GodBot(void) {
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    if (m) gOrigSendEvent = method_setImplementation(m, (IMP)swizzled_sendEvent);
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIWindow *w = getActiveWindow();
            if (w) { [[S4GodBot shared] attachToWindow:w]; [timer invalidate]; }
        }];
    });
}
