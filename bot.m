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
    fn_cls_get_method cls_get_method;
    fn_cls_get_field cls_get_field;
    fn_field_get_value field_get_value;
    fn_field_static_get field_static_get;
    fn_runtime_invoke invoke;
    fn_object_unbox unbox;
    fn_object_new object_new;

    // Cached classes & methods
    void *m_getEngine;
    void *m_applyForce;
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
    int32_t cachedPowerMult;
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

    gApi.domain_get       = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach    = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies   = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image        = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name         = dlsym(h, "il2cpp_image_get_name");
    gApi.cls_from_name    = dlsym(h, "il2cpp_class_from_name");
    gApi.obj_get_class    = dlsym(h, "il2cpp_object_get_class");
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

        int32_t pm = 0;
        void *mtv = gApi.cls_from_name(asmImg, "Assets.Scripts.View.Match", "MatchTableView");
        if (mtv && gApi.field_static_get) {
            void *f = gApi.cls_get_field(mtv, "POWER_MULTIPLICATOR");
            if (f) gApi.field_static_get(f, &pm);
        }
        if (pm <= 0) {
            void *rmc = gApi.cls_from_name(asmImg, "", "rMatchControlls");
            if (rmc && gApi.field_static_get) {
                void *f = gApi.cls_get_field(rmc, "POWER_MULTIPLICATOR");
                if (f) gApi.field_static_get(f, &pm);
            }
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

// ================= МОДЕЛЬ БОЯ И СПОСОБНОСТЕЙ 75+ ГЕРОЕВ =================
#define MAX_UNITS 24
#define MAX_PATH_PTS 64

typedef struct {
    int16_t unitIndex;
    int16_t playerIndex;
    int32_t actorID;
    char key[40];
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
    void *rawUnit;
} S4UnitInfo;

typedef struct {
    BOOL ok;
    char status[128];
    double bestAngle;
    double bestPower;
    double bestScore;
    int kills;
    int totalDmg;
    int enemyHits;
    int simCount;
    int16_t ownerIdx;
    int activeIdx;
    int unitCount;
    S4UnitInfo units[MAX_UNITS];
    int pathLen;
    S4Vec2Int path[MAX_PATH_PTS];
} S4MoveResult;

static BOOL keyHas(const char *key, const char *sub) {
    if (!key || !sub) return NO;
    return strcasestr(key, sub) != NULL;
}

// Преобразование координат физики -> экран UIWindow (через Unity Camera)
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

    // Выбираем игровую камеру (ту, где сдвиг на 1000 ед. физики даёт 10%..55% ширины экрана)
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
    // Резервное линейное преобразование (откалибровано по реальному бою)
    double nx = 0.5 + ((double)pos.x * p.flip) / 3850.0;
    double ny = 0.50 - ((double)pos.y * p.flip) / 9600.0;
    return CGPointMake((CGFloat)(nx * p.winW), (CGFloat)(ny * p.winH));
}

// Контекст быстрого симулятора поверх родного Geewa.Physics
typedef struct {
    void *engine;
    void *world;
    void *origScene;
    void *clonedScene;
    void *activeRawUnit;
    int activeIdx;
    int activeActorID;
    int unitCount;
    S4UnitInfo units[MAX_UNITS];
    int actorToUnit[256];

    // Кэшированные методы сцены/мира/событий для максимальной скорости
    void *m_transformForce;
    void *m_worldShoot;
    void *m_sceneUpdateClone;
    void *m_sceneGetActor;
    void *m_sceneStep;
    void *m_sceneGetEvents;
    void *m_sceneClearEvents;
    void *m_scenePrepare;
    void *m_ballGetPos;
    void *m_ballSetState;
    void *m_listGetCount;
    void *m_listGetItem;
    void *m_evSphereID;
    void *m_evOtherID;
    void *m_evCollision;
    void *m_colIsStatic;
    void *m_colContact;

    void *reusableShotData;
    void *reusableDir;
    void *reusableSpin;

    int32_t maxForceInput;
    BOOL useApplyForceFallback;
} S4SimCtx;

static BOOL launchBallInClone(S4SimCtx *ctx, S4Vec2Int tfForce) {
    // 1. Сбрасываем клон сцены в исходное состояние боя
    if (ctx->m_sceneUpdateClone) {
        void *uArg[1] = { ctx->origScene };
        BOOL ok = NO;
        callCached(ctx->m_sceneUpdateClone, ctx->clonedScene, uArg, &ok);
    }

    // 2. Запускаем шар родным World.Shoot
    if (!ctx->useApplyForceFallback && ctx->m_worldShoot && ctx->reusableShotData && ctx->reusableDir && ctx->reusableSpin) {
        *(int32_t *)((uint8_t *)ctx->reusableDir  + 0x10) = tfForce.x;
        *(int32_t *)((uint8_t *)ctx->reusableDir  + 0x14) = tfForce.y;
        *(int32_t *)((uint8_t *)ctx->reusableSpin + 0x10) = 0;
        *(int32_t *)((uint8_t *)ctx->reusableSpin + 0x14) = 0;
        *(int32_t *)((uint8_t *)ctx->reusableShotData + 0x20) = ctx->activeActorID;

        void *sArgs[2] = { ctx->clonedScene, ctx->reusableShotData };
        BOOL ok = NO;
        callCached(ctx->m_worldShoot, ctx->world, sArgs, &ok);
        if (ok) return YES;
    }

    // 3. Резерв: PhysicsHelper.ApplyForce + перевод состояния в Sliding (1) + PrepareActors
    void *idArg[1] = { &ctx->activeActorID };
    void *ball = callCached(ctx->m_sceneGetActor, ctx->clonedScene, idArg, NULL);
    if (!ball) return NO;
    if (gApi.m_applyForce) {
        void *afArgs[2] = { ball, &tfForce };
        callCached(gApi.m_applyForce, NULL, afArgs, NULL);
    } else {
        *(S4Vec2Int *)((uint8_t *)ball + 0x3C) = tfForce;
    }
    *(int32_t *)((uint8_t *)ball + 0x38) = 1; // State.Sliding
    *(uint8_t *)((uint8_t *)ball + 0x7C) = 0; // isSleeping = false
    if (ctx->m_scenePrepare) callCached(ctx->m_scenePrepare, ctx->clonedScene, NULL, NULL);
    return YES;
}

static double evaluateShotNative(S4SimCtx *ctx, double angle, double powerFrac,
                                 int *outKills, int *outDmg, int *outEnemyHits,
                                 S4Vec2Int *outPath, int *outPathLen) {
    int32_t fx = (int32_t)llround(cos(angle) * (double)ctx->maxForceInput * powerFrac);
    int32_t fy = (int32_t)llround(sin(angle) * (double)ctx->maxForceInput * powerFrac);
    S4Vec2Int rawF = { fx, fy };

    // Переводим силу в реальный вектор скорости через родной PTFEngine.TransformForce
    S4Vec2Int tf = rawF;
    if (ctx->m_transformForce && ctx->activeRawUnit) {
        void *tfArgs[2] = { &rawF, ctx->activeRawUnit };
        BOOL tfOk = NO;
        void *r = callCached(ctx->m_transformForce, ctx->engine, tfArgs, &tfOk);
        if (tfOk && r) tf = *(S4Vec2Int *)gApi.unbox(r);
    }

    if (!launchBallInClone(ctx, tf)) return -1e9;

    // Получаем указатели на динамические шары в клоне
    void *ballPtrs[MAX_UNITS] = {0};
    for (int i = 0; i < ctx->unitCount; i++) {
        if (ctx->units[i].actorID >= 0 && ctx->units[i].alive) {
            int32_t aid = ctx->units[i].actorID;
            void *aArg[1] = { &aid };
            ballPtrs[i] = callCached(ctx->m_sceneGetActor, ctx->clonedScene, aArg, NULL);
        }
    }
    void *actBall = ballPtrs[ctx->activeIdx];
    if (!actBall) return -1e9;

    // Состояние урона и спецэффектов для симуляции
    double simHp[MAX_UNITS];
    int hitsTaken[MAX_UNITS] = {0};
    int hitsDealtByActive = 0;
    int allyTouchesByActive = 0;
    int wallBouncesActive = 0;
    int sharedHitsEnemy = 0;
    int sharedHitsAlly = 0;
    int pairLastStep[MAX_UNITS][MAX_UNITS];
    for (int i = 0; i < ctx->unitCount; i++) {
        simHp[i] = (double)ctx->units[i].hp;
        for (int j = 0; j < ctx->unitCount; j++) pairLastStep[i][j] = -10;
    }

    const S4UnitInfo *actU = &ctx->units[ctx->activeIdx];
    BOOL isBarbarian   = keyHas(actU->key, "barbarian");
    BOOL isGoblin      = keyHas(actU->key, "goblin");
    BOOL isBerserker   = keyHas(actU->key, "berserker");
    BOOL isGiant       = keyHas(actU->key, "giant");
    BOOL isArcher      = keyHas(actU->key, "archer") || keyHas(actU->key, "huntress");
    BOOL isSplash      = keyHas(actU->key, "orc") || keyHas(actU->key, "wizard") || keyHas(actU->key, "dragon") || keyHas(actU->key, "rocketeer") || keyHas(actU->key, "bomber") || keyHas(actU->key, "firegoblin") || keyHas(actU->key, "catfolk") || keyHas(actU->key, "otter");
    BOOL isAllyBuffer  = keyHas(actU->key, "priest") || keyHas(actU->key, "paladin") || keyHas(actU->key, "enchantress") || keyHas(actU->key, "banshee") || keyHas(actU->key, "warlord") || keyHas(actU->key, "blacksmith") || keyHas(actU->key, "frog") || keyHas(actU->key, "archon") || keyHas(actU->key, "kong");
    BOOL isEnemyEnch   = keyHas(actU->key, "zombie") || keyHas(actU->key, "sorceress") || keyHas(actU->key, "shaman") || keyHas(actU->key, "snowqueen") || keyHas(actU->key, "mummy") || keyHas(actU->key, "slime") || keyHas(actU->key, "glacyo");
    BOOL isGenie       = keyHas(actU->key, "genie");
    BOOL isNaga        = keyHas(actU->key, "naga");
    BOOL isVampire     = keyHas(actU->key, "vampire") || keyHas(actU->key, "bloodbite");
    BOOL isYeti        = keyHas(actU->key, "yeti");
    BOOL isJaguar      = keyHas(actU->key, "jaguar");
    BOOL isTreantHit   = NO;

    double bonusScore = 0.0;
    BOOL hasFirstEnemyHit = NO;
    S4Vec2Int firstEnemyHitPos = {0, 0};

    int pLen = 0;
    if (outPath && ctx->m_ballGetPos) {
        BOOL ok = NO;
        void *pr = callCached(ctx->m_ballGetPos, actBall, NULL, &ok);
        if (ok && pr) outPath[pLen++] = *(S4Vec2Int *)gApi.unbox(pr);
    }

    int32_t fps = 60;
    uint8_t b0 = 0, b1 = 0;
    void *stepArgs[3] = { &fps, &b0, &b1 };

    // Главный цикл родной физики (до 200 кадров = 3.3 сек реального боя)
    for (int step = 0; step < 200; step++) {
        callCached(ctx->m_sceneStep, ctx->clonedScene, stepArgs, NULL);

        // Читаем все реальные события столкновений этого кадра
        void *evList = ctx->m_sceneGetEvents ? callCached(ctx->m_sceneGetEvents, ctx->clonedScene, NULL, NULL) : NULL;
        if (evList) {
            if (!ctx->m_listGetCount) {
                void *lc = gApi.obj_get_class(evList);
                ctx->m_listGetCount = gApi.cls_get_method(lc, "get_Count", 0);
                ctx->m_listGetItem  = gApi.cls_get_method(lc, "get_Item", 1);
            }
            BOOL okC = NO;
            void *rc = callCached(ctx->m_listGetCount, evList, NULL, &okC);
            int32_t evCnt = (okC && rc) ? *(int32_t *)gApi.unbox(rc) : 0;

            for (int32_t ei = 0; ei < evCnt; ei++) {
                void *iArg[1] = { &ei };
                void *ev = callCached(ctx->m_listGetItem, evList, iArg, NULL);
                if (!ev) continue;
                if (!ctx->m_evSphereID) {
                    void *ec = gApi.obj_get_class(ev);
                    ctx->m_evSphereID  = gApi.cls_get_method(ec, "get_SphereID", 0);
                    ctx->m_evOtherID   = gApi.cls_get_method(ec, "get_OtherID", 0);
                    ctx->m_evCollision = gApi.cls_get_method(ec, "get_Collision", 0);
                }
                BOOL ok1 = NO, ok2 = NO;
                void *r1 = callCached(ctx->m_evSphereID, ev, NULL, &ok1);
                void *r2 = callCached(ctx->m_evOtherID, ev, NULL, &ok2);
                int32_t aid1 = (ok1 && r1) ? *(int32_t *)gApi.unbox(r1) : -1;
                int32_t aid2 = (ok2 && r2) ? *(int32_t *)gApi.unbox(r2) : -1;

                int u1 = (aid1 >= 0 && aid1 < 256) ? ctx->actorToUnit[aid1] : -1;
                int u2 = (aid2 >= 0 && aid2 < 256) ? ctx->actorToUnit[aid2] : -1;

                // Отскок активного героя от стены/препятствия
                if ((u1 == ctx->activeIdx && u2 < 0) || (u2 == ctx->activeIdx && u1 < 0)) {
                    wallBouncesActive++;
                    continue;
                }

                if (u1 >= 0 && u2 >= 0 && u1 != u2) {
                    int lo = u1 < u2 ? u1 : u2;
                    int hi = u1 < u2 ? u2 : u1;
                    if (step - pairLastStep[lo][hi] < 4) continue;
                    pairLastStep[lo][hi] = step;

                    const S4UnitInfo *A = &ctx->units[u1];
                    const S4UnitInfo *B = &ctx->units[u2];

                    // Проверяем попадание в объекты арены (шипы/пушка/огонь/бампер)
                    if (A->isShared || B->isShared) {
                        const S4UnitInfo *other = A->isShared ? B : A;
                        if (other->isEnemy) { sharedHitsEnemy++; bonusScore += 38.0; }
                        else if (other->isAlly) { sharedHitsAlly++; }
                        continue;
                    }

                    // Союзник (или активный) бьёт врага
                    int attIdx = -1, defIdx = -1;
                    if (A->isAlly && B->isEnemy)      { attIdx = u1; defIdx = u2; }
                    else if (B->isAlly && A->isEnemy) { attIdx = u2; defIdx = u1; }

                    if (attIdx >= 0 && defIdx >= 0 && simHp[defIdx] > 0.0) {
                        const S4UnitInfo *att = &ctx->units[attIdx];
                        const S4UnitInfo *def = &ctx->units[defIdx];
                        double dmg = (double)att->damage;

                        if (attIdx == ctx->activeIdx) {
                            hitsDealtByActive++;
                            if (isBarbarian) dmg *= (1.0 + 0.42 * (double)(hitsDealtByActive - 1));
                            if (isGoblin && wallBouncesActive > 0) dmg *= (1.0 + 0.58 * (double)wallBouncesActive);
                            if (isBerserker && actU->hp * 2 < actU->maxHp) dmg *= 1.60;
                            if (isGenie) dmg = (double)def->maxHp * 0.20 + dmg * 0.25;
                            if (isNaga && def->hasEnchant) dmg *= 1.65;
                            if (isYeti && hitsDealtByActive >= 2) dmg *= 1.55;
                            if (isJaguar) dmg *= 1.20;
                            if (isTreantHit) dmg *= 1.65;

                            if (!hasFirstEnemyHit) {
                                hasFirstEnemyHit = YES;
                                if (ballPtrs[defIdx] && ctx->m_ballGetPos) {
                                    BOOL okP = NO;
                                    void *rp = callCached(ctx->m_ballGetPos, ballPtrs[defIdx], NULL, &okP);
                                    if (okP && rp) firstEnemyHitPos = *(S4Vec2Int *)gApi.unbox(rp);
                                }
                            }
                            if (isEnemyEnch && !def->hasEnchant) bonusScore += 28.0;
                            if (isVampire && actU->hp < actU->maxHp) bonusScore += 16.0;
                            if (isSplash && ballPtrs[defIdx] && ctx->m_ballGetPos) {
                                // Сплеш по соседним врагам
                                BOOL okP = NO;
                                void *rp = callCached(ctx->m_ballGetPos, ballPtrs[defIdx], NULL, &okP);
                                if (okP && rp) {
                                    S4Vec2Int dp = *(S4Vec2Int *)gApi.unbox(rp);
                                    for (int k = 0; k < ctx->unitCount; k++) {
                                        if (k != defIdx && ctx->units[k].isEnemy && simHp[k] > 0 && ballPtrs[k]) {
                                            void *kp = callCached(ctx->m_ballGetPos, ballPtrs[k], NULL, &okP);
                                            if (okP && kp) {
                                                S4Vec2Int ep = *(S4Vec2Int *)gApi.unbox(kp);
                                                if (hypot((double)(ep.x - dp.x), (double)(ep.y - dp.y)) < 850.0) {
                                                    simHp[k] -= dmg * 0.55;
                                                    hitsTaken[k]++;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            // Союзника толкнули во врага!
                            if (keyHas(att->key, "assassin")) dmg *= 2.1; // Ассасин наносит крит на чужом ходу!
                            if (keyHas(att->key, "treant"))   dmg *= 1.3;
                            bonusScore += 14.0; // Ценим умные бильярдные комбинации через союзников
                        }

                        // Щит Рыцаря режет первый удар по нему вдвое
                        if (keyHas(def->key, "knight") && hitsTaken[defIdx] == 0) {
                            dmg *= 0.5;
                        }

                        simHp[defIdx] -= dmg;
                        hitsTaken[defIdx]++;
                    }
                    // Активный коснулся союзника (бафы/хил/Трент)
                    else if (A->isAlly && B->isAlly) {
                        int allyIdx = (u1 == ctx->activeIdx) ? u2 : ((u2 == ctx->activeIdx) ? u1 : -1);
                        if (allyIdx >= 0) {
                            allyTouchesByActive++;
                            const S4UnitInfo *ally = &ctx->units[allyIdx];
                            if (keyHas(ally->key, "treant")) { isTreantHit = YES; bonusScore += 22.0; }
                            if (isAllyBuffer) {
                                bonusScore += (ally->hp < ally->maxHp || !ally->hasEnchant) ? 32.0 : 14.0;
                            }
                        }
                    }
                }
            }
            if (ctx->m_sceneClearEvents) callCached(ctx->m_sceneClearEvents, ctx->clonedScene, NULL, NULL);
        }

        // Сохраняем точку траектории для отрисовки
        if (outPath && ctx->m_ballGetPos && (step % 3 == 0) && pLen < MAX_PATH_PTS - 1) {
            BOOL ok = NO;
            void *pr = callCached(ctx->m_ballGetPos, actBall, NULL, &ok);
            if (ok && pr) outPath[pLen++] = *(S4Vec2Int *)gApi.unbox(pr);
        }

        // Ранний выход, как только все шары остановились
        if (step >= 8 && (step % 4 == 0)) {
            BOOL anyMoving = NO;
            for (int i = 0; i < ctx->unitCount; i++) {
                if (ballPtrs[i] && *(uint8_t *)((uint8_t *)ballPtrs[i] + 0x7C) == 0) {
                    anyMoving = YES; break;
                }
            }
            if (!anyMoving) break;
        }
    }

    // Финальная позиция активного героя
    S4Vec2Int endActPos = actU->pos;
    if (ctx->m_ballGetPos) {
        BOOL ok = NO;
        void *pr = callCached(ctx->m_ballGetPos, actBall, NULL, &ok);
        if (ok && pr) {
            endActPos = *(S4Vec2Int *)gApi.unbox(pr);
            if (outPath && pLen < MAX_PATH_PTS) outPath[pLen++] = endActPos;
        }
    }

    // Способности конца хода: Гигант (AoE вокруг финальной точки) и Стрелок (стрелы после первого удара)
    if (isGiant && ctx->m_ballGetPos) {
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].isEnemy && simHp[i] > 0 && ballPtrs[i]) {
                BOOL ok = NO;
                void *pr = callCached(ctx->m_ballGetPos, ballPtrs[i], NULL, &ok);
                if (ok && pr) {
                    S4Vec2Int ep = *(S4Vec2Int *)gApi.unbox(pr);
                    if (hypot((double)(ep.x - endActPos.x), (double)(ep.y - endActPos.y)) < 980.0) {
                        double aoeDmg = (double)actU->damage * 0.72;
                        simHp[i] -= aoeDmg;
                        hitsTaken[i]++;
                        bonusScore += 35.0;
                    }
                }
            }
        }
    }
    if (isArcher && hasFirstEnemyHit && ctx->m_ballGetPos) {
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].isEnemy && simHp[i] > 0 && ballPtrs[i]) {
                BOOL ok = NO;
                void *pr = callCached(ctx->m_ballGetPos, ballPtrs[i], NULL, &ok);
                if (ok && pr) {
                    S4Vec2Int ep = *(S4Vec2Int *)gApi.unbox(pr);
                    if (hypot((double)(ep.x - firstEnemyHitPos.x), (double)(ep.y - firstEnemyHitPos.y)) < 1100.0) {
                        bonusScore += 28.0;
                    }
                }
            }
        }
    }

    // Итоговый расчёт оценки хода (убийства > урон по опасным > комбо > безопасность)
    int kills = 0;
    int totalDmg = 0;
    int totalEnemyHits = 0;
    double score = bonusScore;

    for (int i = 0; i < ctx->unitCount; i++) {
        if (!ctx->units[i].isEnemy || !ctx->units[i].alive) continue;
        double dealt = (double)ctx->units[i].hp - (simHp[i] > 0.0 ? simHp[i] : 0.0);
        if (dealt > 0.0) {
            totalDmg += (int)llround(dealt);
            totalEnemyHits += hitsTaken[i];
            // Доля снятого ХП + абсолютный урон
            double hpFrac = dealt / (double)(ctx->units[i].maxHp > 0 ? ctx->units[i].maxHp : 1);
            score += hpFrac * 140.0 + dealt * 1.4;

            if (simHp[i] <= 0.0) {
                kills++;
                // Огромный приоритет за убийство (особенно дамажных героев)
                score += 240.0 + (double)ctx->units[i].damage * 2.5;
            } else if (simHp[i] < (double)ctx->units[i].maxHp * 0.25) {
                score += 30.0; // Оставил на добивание
            }
        }
    }

    // Экспоненциальный бонус за дабл/трипл-килл
    if (kills >= 2) score += (double)(kills * kills) * 90.0;
    if (isBarbarian && hitsDealtByActive >= 2) score += (double)(hitsDealtByActive * hitsDealtByActive) * 22.0;
    if (isGoblin && wallBouncesActive >= 1 && hitsDealtByActive >= 1) score += 25.0 * (double)wallBouncesActive;

    // Небольшой штраф, если вообще никого не ударили и просто ткнули союзника
    if (totalEnemyHits == 0 && !isAllyBuffer) score -= 25.0 * (double)allyTouchesByActive;

    if (outKills) *outKills = kills;
    if (outDmg) *outDmg = totalDmg;
    if (outEnemyHits) *outEnemyHits = totalEnemyHits;
    if (outPathLen) *outPathLen = pLen;
    return score;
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
    ctx.activeRawUnit = unitOnTurn;
    ctx.activeIdx = -1;
    ctx.activeActorID = -1;
    for (int i = 0; i < 256; i++) ctx.actorToUnit[i] = -1;

    int16_t activeUIdx = callInt16(unitOnTurn, "get_UnitIndex");
    int32_t uCount = callInt(turnState, "get_MatchUnitCount");
    int nEnemies = 0;

    for (int32_t i = 0; i <= uCount && ctx.unitCount < MAX_UNITS; i++) {
        void *arg[1] = { &i };
        void *u = callM(turnState, "GetUnitAt", 1, arg, NULL);
        if (!u) continue;
        int16_t uid = callInt16(u, "get_UnitIndex");
        // Защита от дубликатов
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
        info.rawUnit     = u;
        il2StrToC(callM(u, "get_Key", 0, NULL, NULL), info.key, sizeof(info.key));

        int32_t uid32 = uid;
        void *aArg[1] = { &uid32 };
        void *actor = callM(turnState, "GetUnitActor", 1, aArg, NULL);
        info.actorID = actor ? callInt(actor, "get_ID") : -1;

        int slot = ctx.unitCount++;
        ctx.units[slot] = info;
        if (info.actorID >= 0 && info.actorID < 256) ctx.actorToUnit[info.actorID] = slot;
        if (uid == activeUIdx) { ctx.activeIdx = slot; ctx.activeActorID = info.actorID; }
        if (info.isEnemy && info.alive) nEnemies++;
    }

    if (ctx.activeIdx < 0 || ctx.activeActorID < 0 || nEnemies == 0) {
        snprintf(res.status, sizeof(res.status), "Нет цели (вр:%d)", nEnemies);
        return res;
    }

    // Клонируем сцену один раз и кэшируем методы
    ctx.clonedScene = callM(scene, "Clone", 0, NULL, NULL);
    if (!ctx.clonedScene) {
        snprintf(res.status, sizeof(res.status), "Clone=NULL");
        return res;
    }

    void *engCls = gApi.obj_get_class(engine);
    void *wldCls = gApi.obj_get_class(world);
    void *scnCls = gApi.obj_get_class(ctx.clonedScene);
    ctx.m_transformForce   = gApi.cls_get_method(engCls, "TransformForce", 2);
    ctx.m_worldShoot       = gApi.cls_get_method(wldCls, "Shoot", 2);
    ctx.m_sceneUpdateClone = gApi.cls_get_method(scnCls, "UpdateSimulationClone", 1);
    ctx.m_sceneGetActor    = gApi.cls_get_method(scnCls, "GetActor", 1);
    ctx.m_sceneStep        = gApi.cls_get_method(scnCls, "Step", 3);
    ctx.m_sceneGetEvents   = gApi.cls_get_method(scnCls, "GetLastEvents", 0);
    ctx.m_sceneClearEvents = gApi.cls_get_method(scnCls, "ClearLastEvents", 0);
    ctx.m_scenePrepare     = gApi.cls_get_method(scnCls, "PrepareActors", 0);

    void *idArg[1] = { &ctx.activeActorID };
    void *tmpBall = callCached(ctx.m_sceneGetActor, ctx.clonedScene, idArg, NULL);
    if (tmpBall) {
        void *bc = gApi.obj_get_class(tmpBall);
        ctx.m_ballGetPos = gApi.cls_get_method(bc, "get_Position", 0);
    }

    // Создаём переиспользуемый ShotStartDataBase для World.Shoot
    if (gApi.object_new && gApi.c_shotStartData && gApi.c_vec2iBase) {
        ctx.reusableDir      = gApi.object_new(gApi.c_vec2iBase);
        ctx.reusableSpin     = gApi.object_new(gApi.c_vec2iBase);
        ctx.reusableShotData = gApi.object_new(gApi.c_shotStartData);
        if (ctx.reusableShotData && ctx.reusableDir && ctx.reusableSpin) {
            *(void **)((uint8_t *)ctx.reusableShotData + 0x10) = ctx.reusableSpin;
            *(void **)((uint8_t *)ctx.reusableShotData + 0x18) = ctx.reusableDir;
            *(int32_t *)((uint8_t *)ctx.reusableShotData + 0x20) = ctx.activeActorID;
        }
    }

    // Автокалибровка максимальной силы броска (проверяем, режет ли TransformForce максимум сам)
    int32_t baseF = (gApi.cachedPowerMult > 100 && gApi.cachedPowerMult <= 200000) ? gApi.cachedPowerMult : 10000;
    if (ctx.m_transformForce) {
        S4Vec2Int fSmall = {0, baseF}, fHuge = {0, baseF * 20};
        void *aS[2] = { &fSmall, unitOnTurn };
        void *aH[2] = { &fHuge, unitOnTurn };
        void *rS = callCached(ctx.m_transformForce, engine, aS, NULL);
        void *rH = callCached(ctx.m_transformForce, engine, aH, NULL);
        if (rS && rH) {
            S4Vec2Int vS = *(S4Vec2Int *)gApi.unbox(rS);
            S4Vec2Int vH = *(S4Vec2Int *)gApi.unbox(rH);
            if (abs(vH.y) > abs(vS.y) && abs(vH.y) < abs(vS.y) * 10) {
                // TransformForce сам зажимает на 100% скорости!
                baseF = baseF * 20;
            }
        }
    }
    ctx.maxForceInput = (int32_t)llround((double)baseF * forceUserMult);

    // Автопроверка способа запуска шара (World.Shoot vs PhysicsHelper.ApplyForce)
    S4Vec2Int probeF = {0, ctx.maxForceInput};
    S4Vec2Int probeTf = probeF;
    if (ctx.m_transformForce) {
        void *aP[2] = { &probeF, unitOnTurn };
        void *rP = callCached(ctx.m_transformForce, engine, aP, NULL);
        if (rP) probeTf = *(S4Vec2Int *)gApi.unbox(rP);
    }
    launchBallInClone(&ctx, probeTf);
    int32_t fps = 60; uint8_t b0 = 0, b1 = 0; void *sA[3] = { &fps, &b0, &b1 };
    for (int k = 0; k < 4; k++) callCached(ctx.m_sceneStep, ctx.clonedScene, sA, NULL);
    if (ctx.m_sceneClearEvents) callCached(ctx.m_sceneClearEvents, ctx.clonedScene, NULL, NULL);
    S4Vec2Int pAfter = ctx.units[ctx.activeIdx].pos;
    if (tmpBall && ctx.m_ballGetPos) {
        void *rp = callCached(ctx.m_ballGetPos, tmpBall, NULL, NULL);
        if (rp) pAfter = *(S4Vec2Int *)gApi.unbox(rp);
    }
    if (hypot((double)(pAfter.x - ctx.units[ctx.activeIdx].pos.x),
              (double)(pAfter.y - ctx.units[ctx.activeIdx].pos.y)) < 2.0) {
        ctx.useApplyForceFallback = YES;
    }

    // === ЭТАП 1: Грубый поиск 360° (шаг 5°) + прицельные лучи по всем целям ===
    double candAngles[140];
    int nCand = 0;
    for (int deg = 0; deg < 360; deg += 5) candAngles[nCand++] = (double)deg * M_PI / 180.0;

    S4Vec2Int actP = ctx.units[ctx.activeIdx].pos;
    for (int i = 0; i < ctx.unitCount && nCand < 130; i++) {
        if (i == ctx.activeIdx || !ctx.units[i].alive || ctx.units[i].isShared) continue;
        double baseA = atan2((double)(ctx.units[i].pos.y - actP.y), (double)(ctx.units[i].pos.x - actP.x));
        candAngles[nCand++] = baseA;
        if (nCand < 138) candAngles[nCand++] = baseA + 0.08;
        if (nCand < 139) candAngles[nCand++] = baseA - 0.08;
    }

    double topScores[4] = { -1e9, -1e9, -1e9, -1e9 };
    double topAngles[4] = { 0, 0, 0, 0 };

    double bestScore = -1e9;
    double bestAngle = 0.0;
    double bestPower = 1.0;
    int bestKills = 0, bestDmg = 0, bestHits = 0;
    int simCount = 0;

    for (int c = 0; c < nCand; c++) {
        if (nowMs() - tStart > 280.0) break;
        int k = 0, d = 0, h = 0;
        double sc = evaluateShotNative(&ctx, candAngles[c], 1.0, &k, &d, &h, NULL, NULL);
        simCount++;

        if (sc > bestScore) {
            bestScore = sc; bestAngle = candAngles[c]; bestPower = 1.0;
            bestKills = k; bestDmg = d; bestHits = h;
        }
        // Запоминаем топ-4 различных угла (разнесённых хотя бы на 6°)
        for (int t = 0; t < 4; t++) {
            if (sc > topScores[t]) {
                BOOL near = NO;
                for (int prev = 0; prev < t; prev++) {
                    double diff = fabs(atan2(sin(candAngles[c] - topAngles[prev]), cos(candAngles[c] - topAngles[prev])));
                    if (diff < 0.10) { near = YES; break; }
                }
                if (!near) {
                    for (int s = 3; s > t; s--) { topScores[s] = topScores[s-1]; topAngles[s] = topAngles[s-1]; }
                    topScores[t] = sc; topAngles[t] = candAngles[c];
                }
                break;
            }
        }
    }

    // === ЭТАП 2: Точная доводка вокруг топ-4 углов (шаг 0.7° и 2 уровня силы) ===
    const double refinePowers[2] = { 1.0, 0.76 };
    for (int t = 0; t < 4; t++) {
        if (topScores[t] <= -1e8) continue;
        for (int step = -5; step <= 5; step++) {
            if (nowMs() - tStart > 450.0) break;
            double ang = topAngles[t] + (double)step * (0.7 * M_PI / 180.0);
            for (int pi = 0; pi < 2; pi++) {
                if (step == 0 && pi == 0) continue;
                int k = 0, d = 0, h = 0;
                double sc = evaluateShotNative(&ctx, ang, refinePowers[pi], &k, &d, &h, NULL, NULL);
                simCount++;
                if (sc > bestScore) {
                    bestScore = sc; bestAngle = ang; bestPower = refinePowers[pi];
                    bestKills = k; bestDmg = d; bestHits = h;
                }
            }
        }
    }

    // === ЭТАП 3: Сверхточная микро-доводка ±0.6° с шагом 0.2° ===
    double centerA = bestAngle;
    for (int step = -3; step <= 3; step++) {
        if (step == 0 || nowMs() - tStart > 520.0) continue;
        double ang = centerA + (double)step * (0.2 * M_PI / 180.0);
        int k = 0, d = 0, h = 0;
        double sc = evaluateShotNative(&ctx, ang, bestPower, &k, &d, &h, NULL, NULL);
        simCount++;
        if (sc > bestScore) {
            bestScore = sc; bestAngle = ang;
            bestKills = k; bestDmg = d; bestHits = h;
        }
    }

    // Финальный прогон лучшего хода для записи точной траектории
    evaluateShotNative(&ctx, bestAngle, bestPower, &bestKills, &bestDmg, &bestHits, res.path, &res.pathLen);
    callM(ctx.clonedScene, "Destroy", 0, NULL, NULL);

    res.ok = YES;
    res.bestAngle = bestAngle;
    res.bestPower = bestPower;
    res.bestScore = bestScore;
    res.kills = bestKills;
    res.totalDmg = bestDmg;
    res.enemyHits = bestHits;
    res.simCount = simCount;
    res.ownerIdx = ownerIdx;
    res.activeIdx = ctx.activeIdx;
    res.unitCount = ctx.unitCount;
    memcpy(res.units, ctx.units, sizeof(res.units));

    double elapsed = nowMs() - tStart;
    snprintf(res.status, sizeof(res.status), "%s | Уб:%d Ур:%d | %dсл %.0fмс",
             ctx.units[ctx.activeIdx].key, bestKills, bestDmg, simCount, elapsed);
    return res;
}

// ================= ЭМУЛЯЦИЯ КАСАНИЙ И ИНТЕРФЕЙС =================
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
        float saved = [[NSUserDefaults standardUserDefaults] floatForKey:@"s4_god_force"];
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

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 230, 86, 216, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.78];
    self.statusLbl.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"GOD-AI (Native Physics)";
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

    // Таймер авто-боя (если включён)
    [NSTimer scheduledTimerWithTimeInterval:0.8 repeats:YES block:^(NSTimer *t) {
        [self autoPlayTick];
    }];
}

- (void)togglePanel { self.panel.hidden = !self.panel.hidden; }
- (void)clearLines { self.pathLayer.path = NULL; self.dotLayer.path = NULL; }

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
    [[NSUserDefaults standardUserDefaults] setFloat:(float)self.forceMult forKey:@"s4_god_force"];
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
    self.statusLbl.text = @"Считаю родную физику...";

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
    if (res.pathLen < 2) return;

    UIBezierPath *bp = [UIBezierPath bezierPath];
    UIBezierPath *dp = [UIBezierPath bezierPath];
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
    self.pathLayer.path = bp.CGPath;
    self.dotLayer.path = dp.CGPath;
}

- (void)performPreciseSwipe:(S4MoveResult)res proj:(S4Proj)proj {
    UIView *targetView = self.gameView ?: [self findUnityViewIn:self.gameWindow] ?: self.gameWindow.rootViewController.view;
    if (!targetView) { self.busy = NO; return; }

    // Вычисляем точный экранный вектор запуска через проекцию камеры
    S4Vec2Int p0 = res.units[res.activeIdx].pos;
    S4Vec2Int p1 = {
        p0.x + (int32_t)llround(cos(res.bestAngle) * 800.0),
        p0.y + (int32_t)llround(sin(res.bestAngle) * 800.0)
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
    CGPoint startPt = CGPointMake(b.size.width * 0.5, b.size.height * 0.50);
    // Натяжение рогатки: тянем строго в противоположную сторону
    CGFloat pull = (CGFloat)(128.0 * res.bestPower);
    CGPoint endPt = CGPointMake(startPt.x - (CGFloat)dx * pull, startPt.y - (CGFloat)dy * pull);

    S4FakeTouch *t = [S4FakeTouch new];
    t.s4Win = self.gameWindow; t.s4View = targetView;
    t.s4Loc = startPt; t.s4Prev = startPt;
    t.s4Phase = UITouchPhaseBegan; t.s4Time = CACurrentMediaTime();

    NSSet *set = [NSSet setWithObject:t];
    S4FakeEvent *ev = [S4FakeEvent new];
    ev.s4Touches = set; ev.s4Time = t.s4Time;

    [targetView touchesBegan:set withEvent:ev];

    __block int step = 0;
    int total = 14;
    [NSTimer scheduledTimerWithTimeInterval:0.022 repeats:YES block:^(NSTimer *timer) {
        step++;
        CGFloat f = (CGFloat)step / (CGFloat)total;
        t.s4Prev = t.s4Loc;
        t.s4Loc = CGPointMake(startPt.x + (endPt.x - startPt.x) * f,
                              startPt.y + (endPt.y - startPt.y) * f);
        t.s4Time = CACurrentMediaTime();
        ev.s4Time = t.s4Time;
        if (step < total) {
            t.s4Phase = UITouchPhaseMoved;
            [targetView touchesMoved:set withEvent:ev];
        } else {
            t.s4Phase = UITouchPhaseEnded;
            [targetView touchesEnded:set withEvent:ev];
            [timer invalidate];
            self.busy = NO;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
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
