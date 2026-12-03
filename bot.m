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

// ================= IL2CPP API (100% CRASH-SAFE) =================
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
static int32_t callAttr(void *u, uint8_t t)    { int32_t t32 = t; void *a[1]={&t32}; BOOL ok=NO; void *r=callM(u,"GetAttributeValue",1,a,&ok); return (ok&&r)?*(int32_t*)gApi.unbox(r):0; }
static int32_t callDefAttr(void *u, uint8_t t) { int32_t t32 = t; void *a[1]={&t32}; BOOL ok=NO; void *r=callM(u,"GetDefaultAttributeValue",1,a,&ok); return (ok&&r)?*(int32_t*)gApi.unbox(r):0; }
static void *fPtr(void *o, const char *n) {
    if (!o || !gApi.cls_get_field || !gApi.field_get_value) return NULL;
    void *cls = gApi.obj_get_class(o);
    if (!cls) return NULL;
    void *f = gApi.cls_get_field(cls, n);
    void *v = NULL; if (f) gApi.field_get_value(o, f, &v);
    return v;
}
static void il2Str(void *so, char *buf, size_t mx) {
    buf[0] = 0; if (!so) return;
    int32_t l = *(int32_t *)((uint8_t *)so + 0x10);
    if (l <= 0) return;
    if ((size_t)l >= mx) l = (int32_t)(mx - 1);
    const uint16_t *ch = (const uint16_t *)((uint8_t *)so + 0x14);
    for (int32_t i = 0; i < l; i++) buf[i] = (ch[i] < 128) ? (char)ch[i] : '?';
    buf[l] = 0;
}
static BOOL keyHas(const char *k, const char *sub) { return (k && sub && strcasestr(k, sub) != NULL); }

// ================= МОДУЛЬНЫЕ НАСТРОЙКИ ГЕРОЕВ И ИИ (ВКЛ/ВЫКЛ В ИГРЕ) =================
#define NUM_CFG_TOGGLES 9

typedef struct {
    BOOL assassinCombo;    // 0: Ассасин — комбо 2.55x на чужом ходу + запуск врага в Ассасина
    BOOL shooterStacks;    // 1: Ракетчик / Сердцестрел — сплеш-стрельба + зарядка стаками
    BOOL goblinWall;       // 2: Гоблин / Дракончик — поиск 2- и 3-стенных рикошетов
    BOOL barbarianStack;   // 3: Варвар — разгон стаками + подкормка союзниками
    BOOL wraithCorridor;   // 4: Призрак — сквозной пролёт + двойные коридоры туда-обратно
    BOOL laserAim;         // 5: Страж / Лазер — рикошетный луч (до 4 стен) + короткий луч союзника
    BOOL variablePower;    // 6: Переменная сила (58% / 78% / 100%) для прижимов, ловушек и аур
    BOOL smartAbilities;   // 7: Способности: яды, проклятия, хил, бафы, ловушки карт
    BOOL antiReply;        // 8: Защита от ответки (Minimax 2-го хода)
} S4Config;

static S4Config gCfg = { YES, YES, YES, YES, YES, YES, YES, YES, YES };

static BOOL *cfgFieldPtr(S4Config *cfg, int idx) {
    switch (idx) {
        case 0: return &cfg->assassinCombo;
        case 1: return &cfg->shooterStacks;
        case 2: return &cfg->goblinWall;
        case 3: return &cfg->barbarianStack;
        case 4: return &cfg->wraithCorridor;
        case 5: return &cfg->laserAim;
        case 6: return &cfg->variablePower;
        case 7: return &cfg->smartAbilities;
        case 8: return &cfg->antiReply;
        default: return NULL;
    }
}

static const char *kCfgTitles[NUM_CFG_TOGGLES] = {
    "Ассасин: Комбо 2.5x",
    "Ракетчик / Сердцестрел",
    "Гоблин: 2-3 рикошета",
    "Варвар: Разгон + Серии",
    "Призрак: Туда-обратно",
    "Страж / Лазер: Рикошет",
    "Сила удара 58%-100%",
    "Способности / Ловушки",
    "Защита от ответки"
};

static const char *kCfgKeys[NUM_CFG_TOGGLES] = {
    "S4v14_assassinCombo", "S4v14_shooterStacks", "S4v14_goblinWall",
    "S4v14_barbarianStack", "S4v14_wraithCorridor", "S4v14_laserAim",
    "S4v14_variablePower", "S4v14_smartAbilities", "S4v14_antiReply"
};

// ================= ПОЛНАЯ БАЗА ВСЕХ 78+ ГЕРОЕВ, СПОСОБНОСТЕЙ И 15+ КАРТ =================
#define MAX_UNITS 28
#define MAX_TICKS 360
#define MAX_PATH_PTS 96
#define MAX_OPTIONS 4

enum {
    HF_BARBARIAN       = 1u << 0,
    HF_GOBLIN          = 1u << 1,
    HF_WALL_FIREBALL   = 1u << 2,
    HF_ASSASSIN        = 1u << 3,
    HF_TREANT          = 1u << 4,
    HF_GIANT_AOE       = 1u << 5,
    HF_GOLEM_BOULDER   = 1u << 6,
    HF_SPLASH_FLAT     = 1u << 7,
    HF_WIZARD_PCT      = 1u << 8,
    HF_ARCHER_ARROWS   = 1u << 9,
    HF_POISON_DOT      = 1u << 10,
    HF_ARSONIST        = 1u << 11,
    HF_DEF_DOWN        = 1u << 12,
    HF_STRIKER_STACK   = 1u << 13,
    HF_ATK_DOWN        = 1u << 14,
    HF_HEAL_ON_HIT     = 1u << 15,
    HF_HEAL_AURA_END   = 1u << 16,
    HF_ALLY_BUFF       = 1u << 17,
    HF_GENIE_PCT       = 1u << 18,
    HF_NAGA_ENCH       = 1u << 19,
    HF_FROSTFOX        = 1u << 20,
    HF_VAMPIRE         = 1u << 21,
    HF_YETI_RAMP       = 1u << 22,
    HF_FIRST_STRIKE    = 1u << 23,
    HF_MICE_MARKS      = 1u << 24,
    HF_THUNDER_CHAIN   = 1u << 25,
    HF_KNIGHT_SHIELD   = 1u << 26,
    HF_REVIVER         = 1u << 27,
    HF_DEATH_BOMB      = 1u << 28,
    HF_GO_THROUGH      = 1u << 29,
    HF_LASER_BEAM      = 1u << 30,
    HF_RANGED_EXPLOSIVE= 1u << 31
};

enum { SH_NEUTRAL = 0, SH_BUMPER = 1, SH_HAZARD = 2, SH_BUFF = 3 };

enum {
    MODE_BALL   = 0,
    MODE_GHOST  = 1,
    MODE_LASER  = 2,
    MODE_SHOOT  = 3
};

static uint32_t classifyHero(const char *k) {
    uint32_t f = 0; if (!k || !k[0]) return 0;
    if (keyHas(k, "barbarian")) f |= HF_BARBARIAN;
    if (keyHas(k, "goblin") && !keyHas(k, "firegoblin")) f |= HF_GOBLIN;
    if (keyHas(k, "dragonkid") || keyHas(k, "firegoblin") || keyHas(k, "echo")) f |= HF_WALL_FIREBALL;
    if (keyHas(k, "guardian") || keyHas(k, "sentinel") || keyHas(k, "laser")) f |= HF_LASER_BEAM;
    if (keyHas(k, "rocketeer") || keyHas(k, "otter") || keyHas(k, "heartseeker") || keyHas(k, "balista")) f |= HF_RANGED_EXPLOSIVE;
    if (keyHas(k, "assassin")) f |= HF_ASSASSIN;
    if (keyHas(k, "treant")) f |= HF_TREANT;
    if (keyHas(k, "giant") || keyHas(k, "klausy")) f |= HF_GIANT_AOE;
    if (keyHas(k, "golem")) f |= HF_GOLEM_BOULDER;
    if (keyHas(k, "wizard")) f |= HF_WIZARD_PCT;
    if (keyHas(k, "orc") || keyHas(k, "dragon") || keyHas(k, "bomber") ||
        keyHas(k, "catfolk") || keyHas(k, "farmer") || keyHas(k, "scarecrow") ||
        keyHas(k, "spike") || keyHas(k, "dude")) f |= HF_SPLASH_FLAT;
    if (keyHas(k, "archer") || keyHas(k, "huntress")) f |= HF_ARCHER_ARROWS;
    if (keyHas(k, "zombie") || keyHas(k, "witch") || keyHas(k, "bloodmonk") || keyHas(k, "slime")) f |= HF_POISON_DOT;
    if (keyHas(k, "arsonist") || keyHas(k, "blaze")) f |= HF_ARSONIST;
    if (keyHas(k, "sorceress") || keyHas(k, "anglerfish")) f |= HF_DEF_DOWN;
    if (keyHas(k, "stalker") || keyHas(k, "striker")) f |= HF_STRIKER_STACK;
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
    if (keyHas(k, "samurai") || keyHas(k, "jaguar") || keyHas(k, "dionel") || keyHas(k, "kage")) f |= HF_FIRST_STRIKE;
    if (keyHas(k, "micebandits") || keyHas(k, "unchainedmage")) f |= HF_MICE_MARKS;
    if (keyHas(k, "thunderoni")) f |= HF_THUNDER_CHAIN;
    if (keyHas(k, "knight") || keyHas(k, "protector")) f |= HF_KNIGHT_SHIELD;
    if (keyHas(k, "skeleton") || keyHas(k, "phoenix")) f |= HF_REVIVER;
    if (keyHas(k, "bomber") || keyHas(k, "dynamite") || keyHas(k, "bomb")) f |= HF_DEATH_BOMB;
    if (keyHas(k, "wraith") || keyHas(k, "ghost")) f |= HF_GO_THROUGH;
    return f;
}

static int classifyShared(const char *k, const char *arenaKey, BOOL isPassable, BOOL isSolid, int32_t cb) {
    if (k && k[0]) {
        if (keyHas(k, "mushroom") || keyHas(k, "bumper") || keyHas(k, "spring") || keyHas(k, "bounce") ||
            keyHas(k, "push") || keyHas(k, "pad") || keyHas(k, "pillar") || keyHas(k, "statue")) return SH_BUMPER;
        if (keyHas(k, "fire") || keyHas(k, "lava") || keyHas(k, "spike") || keyHas(k, "saw") || keyHas(k, "cannon") ||
            keyHas(k, "bomb") || keyHas(k, "poison") || keyHas(k, "acid") || keyHas(k, "vent") || keyHas(k, "trap") ||
            keyHas(k, "dragon") || keyHas(k, "forge") || keyHas(k, "pit") || keyHas(k, "mine") || keyHas(k, "beam") ||
            keyHas(k, "campfire") || keyHas(k, "steam") || keyHas(k, "spill") || keyHas(k, "puddle")) return SH_HAZARD;
        if (keyHas(k, "heal") || keyHas(k, "salve") || keyHas(k, "potion") || keyHas(k, "buff") || keyHas(k, "boost") || keyHas(k, "shrine")) return SH_BUFF;
    }
    if (arenaKey && arenaKey[0]) {
        if (keyHas(arenaKey, "spring") || keyHas(arenaKey, "bamboo")) {
            if (!isPassable || isSolid) return SH_BUMPER;
        }
        if (keyHas(arenaKey, "glade") && isPassable) return SH_BUFF;
        if ((keyHas(arenaKey, "orc") || keyHas(arenaKey, "lostcity") || keyHas(arenaKey, "foundry") ||
             keyHas(arenaKey, "lava") || keyHas(arenaKey, "fire") || keyHas(arenaKey, "spike") ||
             keyHas(arenaKey, "mountain") || keyHas(arenaKey, "temple")) && isPassable) return SH_HAZARD;
    }
    if (isSolid || (cb & 18)) return SH_NEUTRAL;
    if (isPassable) return SH_HAZARD;
    return SH_NEUTRAL;
}

typedef struct {
    int16_t unitIndex, playerIndex;
    int32_t actorID, cb, hp, maxHp, damage, baseDamage, defence, splashRadius, mass, radius;
    int sharedKind, projStacks;
    BOOL isHardBumper, isBerserker, isRobot, isGargoyle, isEgg, isKong, isMummy, isMultiRamp, isOtter, isRocketeer;
    char key[40], enchantKey[40];
    uint32_t flags;
    S4Vec2Int pos;
    BOOL alive, playable, isShared, isEnemy, isAlly, hasEnchant, hasPoison, hasDefDown, isNextEnemy, isSecondEnemy;
    void *rawUnit;
} S4Unit;

typedef struct {
    double angle;
    double power; // 0.58 .. 1.00
    double netScore;
    int kills, totalDmg, enemyHits, allyComboHits, healAmt, oppReplyDmg;
    BOOL killedMask[MAX_UNITS], hitMask[MAX_UNITS], allyComboMask[MAX_UNITS];
    int pathLen; S4Vec2Int path[MAX_PATH_PTS];
    int allyPathCount, allyPathLens[4]; S4Vec2Int allyPaths[4][48];
    int enemyPathCount, enemyPathLens[4]; S4Vec2Int enemyPaths[4][48];
    char btnText[92];
    char statusText[184];
} S4MoveOption;

typedef struct {
    BOOL ok;
    char errStatus[128];
    int16_t turnID;
    int16_t ownerIdx;
    int16_t activeUnitIndex;
    int activeIdx;
    int unitCount;
    int simCount;
    int activeMode;
    double elapsedMs;
    S4Unit units[MAX_UNITS];
    int optionCount;
    S4MoveOption options[MAX_OPTIONS];
} S4MovePlan;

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

// ================= ЯДРО СИМУЛЯЦИИ v14 (MODULAR HEROES + VARIABLE POWER + CORRIDORS + MULTI-WALL) =================
typedef struct {
    S4Config cfg;
    void *engine, *world, *origScene, *simBaseScene, *reusableClone, *activeRawUnit;
    int32_t reusableCloneID;
    BOOL canReuseClone, fastListVerified, useFastList;
    BOOL tfScalesLinearly, tfChecked;
    int activeIdx, activeActorID, unitCount, totalAliveEnemies, totalAliveAllies;
    int activeMode;
    int32_t projRadiusOverride, aimSplashArea;
    int32_t ignoreActors[MAX_UNITS];
    int ignoreActorCount;
    S4Unit units[MAX_UNITS];
    double arenaHalfW, arenaHalfH;
    char arenaKey[48];
    void *m_transformForce, *m_worldSceneAdd, *m_worldSceneRemove, *m_worldRunSim;
    void *m_sceneClone, *m_sceneUpdateClone, *m_sceneDestroy, *m_sceneGetActor, *m_sceneRemoveActor, *m_sceneClearEvents, *m_ballGetPos;
    void *shotData, *shotDir, *shotSpin;
    int32_t *posX, *posY;
} S4Ctx;

static inline int findUnitAid(const S4Ctx *c, int32_t aid) {
    for (int i = 0; i < c->unitCount; i++) if (c->units[i].actorID == aid) return i;
    return -1;
}

static inline BOOL isActorIgnoredByAim(const S4Ctx *c, int32_t aid) {
    for (int i = 0; i < c->ignoreActorCount; i++) if (c->ignoreActors[i] == aid) return YES;
    return NO;
}

// Безопасное чтение накопленных зарядов/стаков для Ракетчика/Сердцестрела из атрибутов юнита
static int readProjectileStacks(void *u, int32_t curDmg, int32_t baseDmg, BOOL isOtter, BOOL isRocketeer) {
    if (!u || (!isOtter && !isRocketeer)) return 1;
    // Проверяем типовые числовые слоты атрибутов счётчиков снарядов (9..15), оставаясь 100% защищёнными
    for (uint8_t attr = 9; attr <= 14; attr++) {
        int32_t v = callAttr(u, attr);
        if (v >= 2 && v <= 8) return (int)v;
    }
    // Резерв: если у Ракетчика/Сердцестрела урон уже умножен стаками относительно базы
    if (baseDmg > 10 && curDmg > baseDmg * 3 / 2) {
        int est = (int)llround((double)curDmg / (double)baseDmg);
        if (est >= 2 && est <= 6) return est;
    }
    return 1;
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

static inline double sweptClosest(double ax0, double ay0, double ax1, double ay1,
                                  double bx0, double by0, double bx1, double by1, double *outS) {
    double px = ax0 - bx0, py = ay0 - by0, vx = (ax1 - ax0) - (bx1 - bx0), vy = (ay1 - ay0) - (by1 - by0);
    double vv = vx * vx + vy * vy, s = 0.0;
    if (vv > 1e-6) { s = -(px * vx + py * vy) / vv; if (s < 0.0) s = 0.0; else if (s > 1.0) s = 1.0; }
    if (outS) *outS = s;
    double dx = px + s * vx, dy = py + s * vy;
    return dx * dx + dy * dy;
}

static inline BOOL rayHitsCircle(double ox, double oy, double dx, double dy, double cx, double cy, double r, double maxD) {
    double fx = cx - ox, fy = cy - oy, pr = fx * dx + fy * dy;
    if (pr < 0.0 || pr > maxD) return NO;
    return (fx * fx + fy * fy) - pr * pr <= r * r;
}

static inline BOOL segHitsCircle(double x0, double y0, double x1, double y1, double cx, double cy, double r) {
    double vx = x1 - x0, vy = y1 - y0, vv = vx * vx + vy * vy;
    double s = 0.0;
    if (vv > 1e-6) { s = ((cx - x0) * vx + (cy - y0) * vy) / vv; if (s < 0.0) s = 0.0; else if (s > 1.0) s = 1.0; }
    double dx = (x0 + s * vx) - cx, dy = (y0 + s * vy) - cy;
    return dx * dx + dy * dy <= r * r;
}

static double rayArenaAndObstacles(const S4Ctx *c, double ox, double oy, double dx, double dy,
                                   double projR, double *outNx, double *outNy, int *outObsIdx) {
    double bestT = 1e18, bNx = 0.0, bNy = 0.0;
    int bObs = -1;
    const double chamfer = 480.0;
    double effW = c->arenaHalfW - projR;
    double effH = c->arenaHalfH - projR;
    double effD = (c->arenaHalfW + c->arenaHalfH - chamfer) - projR * 1.41421356;
    const double invS2 = 0.70710678118;

    const double pAx[8] = { 1, -1, 0,  0,  invS2,  invS2, -invS2, -invS2 };
    const double pAy[8] = { 0,  0, 1, -1,  invS2, -invS2,  invS2, -invS2 };
    const double pLim[8]= { effW, effW, effH, effH, effD*invS2, effD*invS2, effD*invS2, effD*invS2 };

    for (int p = 0; p < 8; p++) {
        double denom = pAx[p] * dx + pAy[p] * dy;
        if (denom > 1e-6) {
            double t = (pLim[p] - (pAx[p] * ox + pAy[p] * oy)) / denom;
            if (t > 1.0 && t < bestT) {
                bestT = t; bNx = -pAx[p]; bNy = -pAy[p]; bObs = -1;
            }
        }
    }

    for (int i = 0; i < c->unitCount; i++) {
        if (!c->units[i].isShared) continue;
        if (!c->units[i].isHardBumper && (c->units[i].cb & 18) == 0) continue;
        if (c->ignoreActorCount > 0 && isActorIgnoredByAim(c, c->units[i].actorID)) continue;
        double cx = (double)c->units[i].pos.x, cy = (double)c->units[i].pos.y;
        double rr = (double)c->units[i].radius + projR;
        double fx = ox - cx, fy = oy - cy;
        double b = fx * dx + fy * dy;
        double cc = fx * fx + fy * fy - rr * rr;
        double disc = b * b - cc;
        if (disc >= 0.0) {
            double t = -b - sqrt(disc);
            if (t > 1.0 && t < bestT) {
                double hx = ox + t * dx, hy = oy + t * dy;
                double nx = hx - cx, ny = hy - cy, nl = hypot(nx, ny);
                if (nl > 1e-3) { bestT = t; bNx = nx / nl; bNy = ny / nl; bObs = i; }
            }
        }
    }
    if (outNx) *outNx = bNx;
    if (outNy) *outNy = bNy;
    if (outObsIdx) *outObsIdx = bObs;
    return bestT;
}

static void hardenVerifiedBumpers(const S4Ctx *c, void *scn) {
    if (!scn || !c->m_sceneGetActor) return;
    for (int i = 0; i < c->unitCount; i++) {
        if (c->units[i].isShared && c->units[i].isHardBumper && c->units[i].actorID >= 0 && (c->units[i].cb & 18) == 0) {
            int32_t aid = c->units[i].actorID; void *a[1] = { &aid }; BOOL ok = NO;
            void *act = callCached(c->m_sceneGetActor, scn, a, &ok);
            if (ok && act) *(int32_t *)((uint8_t *)act + 0x24) = 17;
        }
    }
}

static void removeOtherHeroesFromScene(const S4Ctx *c, void *scn, int keepHeroIdx) {
    if (!scn || !c->m_sceneRemoveActor) return;
    for (int i = 0; i < c->unitCount; i++) {
        if (i == keepHeroIdx || c->units[i].isShared || c->units[i].actorID < 0) continue;
        int32_t aid = c->units[i].actorID; void *a[1] = { &aid };
        callCached(c->m_sceneRemoveActor, scn, a, NULL);
    }
}

static int runPhysExtract(S4Ctx *c, int32_t sceneID, int shooterIdx, double angle, double power,
                          const S4Vec2Int *startPosArr, S4Vec2Int *outTf, BOOL *outMoved) {
    if (power < 0.45) power = 0.45; else if (power > 1.0) power = 1.0;
    double rawMag = 10000.0 * power;
    S4Vec2Int rawF = { (int32_t)llround(cos(angle) * rawMag), (int32_t)llround(sin(angle) * rawMag) };
    S4Vec2Int tf = rawF;

    if (c->m_transformForce && c->units[shooterIdx].rawUnit) {
        if (!c->tfChecked && power < 0.99) {
            c->tfChecked = YES;
            S4Vec2Int fullF = { (int32_t)llround(cos(angle) * 10000.0), (int32_t)llround(sin(angle) * 10000.0) };
            S4Vec2Int halfF = { (int32_t)llround(cos(angle) * 5800.0),  (int32_t)llround(sin(angle) * 5800.0) };
            void *a1[2] = { &fullF, c->units[shooterIdx].rawUnit };
            void *a2[2] = { &halfF, c->units[shooterIdx].rawUnit };
            BOOL ok1 = NO, ok2 = NO;
            void *r1 = callCached(c->m_transformForce, c->engine, a1, &ok1);
            void *r2 = callCached(c->m_transformForce, c->engine, a2, &ok2);
            if (ok1 && ok2 && r1 && r2) {
                S4Vec2Int t1 = *(S4Vec2Int *)gApi.unbox(r1);
                S4Vec2Int t2 = *(S4Vec2Int *)gApi.unbox(r2);
                double l1 = hypot((double)t1.x, (double)t1.y), l2 = hypot((double)t2.x, (double)t2.y);
                c->tfScalesLinearly = (l1 > 10.0 && l2 < l1 * 0.82);
            }
        }
        if (power >= 0.99 || c->tfScalesLinearly) {
            void *a[2] = { &rawF, c->units[shooterIdx].rawUnit }; BOOL ok = NO;
            void *r = callCached(c->m_transformForce, c->engine, a, &ok);
            if (ok && r) tf = *(S4Vec2Int *)gApi.unbox(r);
        } else {
            S4Vec2Int fullF = { (int32_t)llround(cos(angle) * 10000.0), (int32_t)llround(sin(angle) * 10000.0) };
            void *a[2] = { &fullF, c->units[shooterIdx].rawUnit }; BOOL ok = NO;
            void *r = callCached(c->m_transformForce, c->engine, a, &ok);
            if (ok && r) {
                S4Vec2Int tFull = *(S4Vec2Int *)gApi.unbox(r);
                tf.x = (int32_t)llround((double)tFull.x * power);
                tf.y = (int32_t)llround((double)tFull.y * power);
            }
        }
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

    double avgDt = 1.0;
    int32_t minRawT = 0;
    if (totN >= 4 && fcs[0] >= 4) {
        int32_t kZero = 0, kLast = (fcs[0] < totN ? fcs[0] : totN) - 1;
        void *aZ[1] = { &kZero }, *aL[1] = { &kLast };
        void *e0 = rawEl ? rawEl[0] : (mIt ? callCached(mIt, simObj, aZ, NULL) : NULL);
        void *eL = rawEl ? rawEl[kLast] : (mIt ? callCached(mIt, simObj, aL, NULL) : NULL);
        if (e0 && eL) {
            int32_t t0 = *(int32_t *)((uint8_t *)e0 + 0x10);
            int32_t tL = *(int32_t *)((uint8_t *)eL + 0x10);
            minRawT = t0;
            double d = (double)(tL - t0) / (double)kLast;
            if (d >= 8.0 && d <= 50.0) avgDt = d;
        }
    }

    int32_t off = 0;
    for (int a = 0; a < nA; a++) {
        int32_t fc = fcs[a]; if (fc <= 0) continue;
        if (off + fc > totN) fc = totN - off;
        if (fc <= 0) break;
        int u = findUnitAid(c, aids[a]);
        if (u >= 0 && u < c->unitCount) {
            outMoved[u] = YES;
            int32_t *px = c->posX + u * MAX_TICKS, *py = c->posY + u * MAX_TICKS;
            int32_t prevT = -1;
            for (int32_t j = 0; j < fc; j++) {
                int32_t idx = off + j; void *aI[1] = { &idx };
                void *it = rawEl ? rawEl[idx] : (mIt ? callCached(mIt, simObj, aI, NULL) : NULL);
                if (!it) continue;
                void *tr = *(void **)((uint8_t *)it + 0x18); if (!tr) continue;
                void *vp = *(void **)((uint8_t *)tr + 0x10); if (!vp) continue;
                int32_t rawT = *(int32_t *)((uint8_t *)it + 0x10);
                int32_t t = (avgDt > 1.5) ? (int32_t)llround((double)(rawT - minRawT) / avgDt) : (rawT - minRawT);
                if (j > 0 && t <= prevT) t = prevT + 1;
                if (t < 0) t = 0;
                if (t >= MAX_TICKS) break;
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

static inline int detectCollisionHits(const S4Ctx *c, int i, int j, int t, int maxTick,
                                      int shooterIdx, S4Vec2Int tf, BOOL wasInContact, int dtSinceLast) {
    const int32_t *pxi = c->posX + i * MAX_TICKS, *pyi = c->posY + i * MAX_TICKS;
    const int32_t *pxj = c->posX + j * MAX_TICKS, *pyj = c->posY + j * MAX_TICKS;
    double ax0 = pxi[t-1], ay0 = pyi[t-1], ax1 = pxi[t], ay1 = pyi[t];
    double bx0 = pxj[t-1], by0 = pyj[t-1], bx1 = pxj[t], by1 = pyj[t];
    const S4Unit *A = &c->units[i], *B = &c->units[j];
    double sumR = (double)(A->radius + B->radius);

    double vax_in = (t >= 2) ? (double)(pxi[t-1] - pxi[t-2]) : ((i == shooterIdx) ? (double)tf.x / 60.0 : 0.0);
    double vay_in = (t >= 2) ? (double)(pyi[t-1] - pyi[t-2]) : ((i == shooterIdx) ? (double)tf.y / 60.0 : 0.0);
    double vbx_in = (t >= 2) ? (double)(pxj[t-1] - pxj[t-2]) : ((j == shooterIdx) ? (double)tf.x / 60.0 : 0.0);
    double vby_in = (t >= 2) ? (double)(pyj[t-1] - pyj[t-2]) : ((j == shooterIdx) ? (double)tf.y / 60.0 : 0.0);
    double vax_out = (t < maxTick) ? (double)(pxi[t+1] - pxi[t]) : (ax1 - ax0);
    double vay_out = (t < maxTick) ? (double)(pyi[t+1] - pyi[t]) : (ay1 - ay0);
    double vbx_out = (t < maxTick) ? (double)(pxj[t+1] - pxj[t]) : (bx1 - bx0);
    double vby_out = (t < maxTick) ? (double)(pyj[t+1] - pyj[t]) : (by1 - by0);

    BOOL ghostActive = (shooterIdx == c->activeIdx) ? (c->activeMode == MODE_GHOST) : ((c->units[shooterIdx].flags & HF_GO_THROUGH) != 0);
    BOOL ghostHeroPass = ghostActive && ((i == shooterIdx && !B->isShared) || (j == shooterIdx && !A->isShared));
    BOOL passThrough = ghostHeroPass ||
                       (A->isShared && A->sharedKind != SH_BUMPER && (A->cb & 18) == 0) ||
                       (B->isShared && B->sharedKind != SH_BUMPER && (B->cb & 18) == 0);
    if (passThrough) {
        if (wasInContact || dtSinceLast < 3) return 0;
        if (hypot(ax1 - ax0, ay1 - ay0) + hypot(bx1 - bx0, by1 - by0) < 3.0) return 0;
        return (sweptClosest(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1, NULL) <= (sumR + 3.0) * (sumR + 3.0)) ? 1 : 0;
    }

    if (dtSinceLast < 2) return 0;

    double s1 = 0.0, s2 = 0.0;
    double d1 = sweptClosest(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1, &s1);
    double d2 = sweptClosest(ax0, ay0, ax0 + vax_in, ay0 + vay_in, bx0, by0, bx0 + vbx_in, by0 + vby_in, &s2);
    double dMinSq, nx, ny;
    if (d1 <= d2) {
        dMinSq = d1;
        nx = (bx0 + s1 * (bx1 - bx0)) - (ax0 + s1 * (ax1 - ax0));
        ny = (by0 + s1 * (by1 - by0)) - (ay0 + s1 * (ay1 - ay0));
    } else {
        dMinSq = d2;
        nx = (bx0 + s2 * vbx_in) - (ax0 + s2 * vax_in);
        ny = (by0 + s2 * vby_in) - (ay0 + s2 * vay_in);
    }
    if (dMinSq > (sumR + 16.0) * (sumR + 16.0)) return 0;

    if (A->isShared || B->isShared) {
        double dv = A->isShared ? hypot(vbx_out - vbx_in, vby_out - vby_in) : hypot(vax_out - vax_in, vay_out - vay_in);
        return (dv >= 5.0) ? 1 : 0;
    }

    double nl = hypot(nx, ny); if (nl < 1e-3) return 0;
    nx /= nl; ny /= nl;

    double vrel_in  = (vax_in - vbx_in) * nx + (vay_in - vby_in) * ny;
    double vrel_out = (vax_out - vbx_out) * nx + (vay_out - vby_out) * ny;
    double dv_rel   = vrel_in - vrel_out;
    double dva_n    = (vax_out - vax_in) * nx + (vay_out - vay_in) * ny;
    double dvb_n    = (vbx_out - vbx_in) * nx + (vby_out - vby_in) * ny;

    double minDv  = (dtSinceLast == 2) ? 10.0 : 3.2;
    double minVin = (dtSinceLast == 2) ? 4.0  : 0.4;

    BOOL hitBounce = (dv_rel >= minDv) && (vrel_in > minVin) && (dva_n <= 1.2) && (dvb_n >= -1.2) && (dva_n <= -0.1 || dvb_n >= 0.1);
    BOOL cradleB   = (dtSinceLast >= 3) && (hypot(vbx_in, vby_in) < 2.0) && (dvb_n >= 5.5) && (hypot(ax1 - ax0, ay1 - ay0) >= 0.8 || hypot(vax_in, vay_in) >= 2.0);
    BOOL cradleA   = (dtSinceLast >= 3) && (hypot(vax_in, vay_in) < 2.0) && (dva_n <= -5.5) && (hypot(bx1 - bx0, by1 - by0) >= 0.8 || hypot(vbx_in, vby_in) >= 2.0);

    BOOL bNearW = (fabs(bx1) > c->arenaHalfW - B->radius - 85.0) || (fabs(by1) > c->arenaHalfH - B->radius - 85.0) ||
                  (fabs(bx1) + fabs(by1) > c->arenaHalfW + c->arenaHalfH - B->radius - 650.0);
    BOOL aNearW = (fabs(ax1) > c->arenaHalfW - A->radius - 85.0) || (fabs(ay1) > c->arenaHalfH - A->radius - 85.0) ||
                  (fabs(ax1) + fabs(ay1) > c->arenaHalfW + c->arenaHalfH - A->radius - 650.0);
    BOOL wallPinB = bNearW && (vrel_in >= 12.0) && (dva_n <= -18.0) && ((vax_out * nx + vay_out * ny) < -5.0);
    BOOL wallPinA = aNearW && (vrel_in >= 12.0) && (dvb_n >= 18.0)  && ((vbx_out * nx + vby_out * ny) > 5.0);

    if (hitBounce || cradleB || cradleA || wallPinB || wallPinA) {
        if ((wallPinB && dvb_n <= 0.5 && vrel_in >= 20.0 && dva_n <= -30.0) ||
            (wallPinA && dva_n >= -0.5 && vrel_in >= 20.0 && dvb_n >= 30.0)) {
            return 2;
        }
        return 1;
    }
    return 0;
}

typedef struct {
    double score, netScore, oppPenalty;
    int kills, totalDmg, enemyHits, allyComboHits, healAmt, oppReplyDmg;
    BOOL killedMask[MAX_UNITS], hitMask[MAX_UNITS], allyComboMask[MAX_UNITS];
    double postHp[MAX_UNITS];
    S4Vec2Int endPos[MAX_UNITS];
} S4Eval;

static void finalizeDamageScore(const S4Ctx *c, S4Eval *eo, const double *simHp, const int *hitsTaken,
                                double utilDmgEq, double majorSupport, double totalHeal) {
    const S4Unit *actU = &c->units[c->activeIdx];
    int kills = 0, totalDmg = 0, totalHits = 0;
    double score = utilDmgEq * 2.20;

    for (int i = 0; i < c->unitCount; i++) {
        eo->postHp[i] = simHp[i];
        if (!c->units[i].isEnemy || !c->units[i].alive) continue;
        double rem = simHp[i] > 0.0 ? simHp[i] : 0.0;
        double dealt = (double)c->units[i].hp - rem;
        if (dealt > 0.0) {
            totalDmg += (int)llround(dealt); totalHits += hitsTaken[i];
            double threat = 1.0 + (double)c->units[i].damage / 48.0 + (c->units[i].isNextEnemy ? 0.30 : 0.0);
            score += dealt * 4.00 * threat;
            if (hitsTaken[i] >= 2) score += (double)(hitsTaken[i] - 1) * (double)actU->damage * 0.48;

            if (simHp[i] <= 0.0) {
                kills++; eo->killedMask[i] = YES;
                double kV = (310.0 + (double)c->units[i].damage * 3.8) * (c->units[i].isNextEnemy ? 1.70 : 1.0);
                if (c->cfg.smartAbilities) {
                    if (c->units[i].flags & HF_REVIVER) kV *= 0.80;
                    if (c->units[i].isEgg) kV *= 1.50;
                }
                score += kV - fmin((-simHp[i]) * 0.14, 35.0);
                if (c->cfg.smartAbilities && (c->units[i].flags & HF_DEATH_BOMB)) {
                    for (int a = 0; a < c->unitCount; a++) {
                        if (c->units[a].isAlly && c->units[a].alive &&
                            hypot(eo->endPos[a].x - eo->endPos[i].x, eo->endPos[a].y - eo->endPos[i].y) < 820.0) score -= 95.0;
                    }
                }
            } else if (c->cfg.smartAbilities) {
                if (c->units[i].isBerserker && c->units[i].hp >= c->units[i].maxHp * 0.5 &&
                    simHp[i] < (double)c->units[i].maxHp * 0.5) {
                    score -= (double)c->units[i].damage * (c->units[i].isNextEnemy ? 1.35 : 0.55);
                }
                if (c->units[i].isRobot && hitsTaken[i] >= 2) {
                    score -= (double)c->units[i].damage * 0.28 * (double)(hitsTaken[i] - 1);
                }
            }
        }
    }

    if (kills >= c->totalAliveEnemies && c->totalAliveEnemies > 0) score += 1000000.0;
    else if (kills >= 2) score += (double)(kills * kills) * 240.0;

    if (totalDmg <= 0 && majorSupport < (double)actU->damage * 1.25) {
        score -= 100000.0;
    }

    eo->score = score; eo->netScore = score;
    eo->kills = kills; eo->totalDmg = totalDmg; eo->enemyHits = totalHits;
    eo->healAmt = (int)llround(totalHeal);
}

static double evalOpponentReply(S4Ctx *c, void *postShotScene, const S4Eval *myEo, int *outOppDmg, int *simCounter) {
    if (outOppDmg) *outOppDmg = 0;
    if (!c->cfg.antiReply || myEo->kills >= c->totalAliveEnemies) return 0.0;

    int oppIdx = -1;
    for (int i = 0; i < c->unitCount; i++) if (c->units[i].isNextEnemy && c->units[i].alive && myEo->postHp[i] > 0.0) { oppIdx = i; break; }
    if (oppIdx < 0) for (int i = 0; i < c->unitCount; i++) if (c->units[i].isSecondEnemy && c->units[i].alive && myEo->postHp[i] > 0.0) { oppIdx = i; break; }
    if (oppIdx < 0) {
        int bD = -1;
        for (int i = 0; i < c->unitCount; i++) if (c->units[i].isEnemy && c->units[i].alive && myEo->postHp[i] > 0.0 && c->units[i].damage > bD) { bD = c->units[i].damage; oppIdx = i; }
    }
    if (oppIdx < 0 || c->units[oppIdx].actorID < 0) return 0.0;

    if (c->m_sceneRemoveActor) {
        for (int i = 0; i < c->unitCount; i++) {
            if (myEo->killedMask[i] && c->units[i].actorID >= 0) {
                int32_t aid = c->units[i].actorID; void *a[1] = { &aid };
                callCached(c->m_sceneRemoveActor, postShotScene, a, NULL);
            }
        }
    }

    BOOL oppIsGhost = (c->units[oppIdx].flags & HF_GO_THROUGH) != 0;
    if (oppIsGhost) removeOtherHeroesFromScene(c, postShotScene, oppIdx);

    BOOL ok = NO;
    void *rClone = callCached(c->m_sceneClone, postShotScene, NULL, &ok);
    if (!ok || !rClone) return 0.0;
    if (!*(void **)((uint8_t *)rClone + 0x70)) *(void **)((uint8_t *)rClone + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
    void *aAdd[1] = { rClone }; void *rID = callCached(c->m_worldSceneAdd, c->world, aAdd, &ok);
    if (!ok || !rID) { if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, rClone, NULL, NULL); return 0.0; }
    int32_t rCID = *(int32_t *)gApi.unbox(rID);

    double oppAngs[20]; int nAng = 0;
    S4Vec2Int oP = myEo->endPos[oppIdx];
    for (int a = 0; a < c->unitCount && nAng < 16; a++) {
        if (!c->units[a].isAlly || !c->units[a].alive || myEo->postHp[a] <= 0.0) continue;
        double ang = atan2((double)(myEo->endPos[a].y - oP.y), (double)(myEo->endPos[a].x - oP.x));
        oppAngs[nAng++] = ang;
        oppAngs[nAng++] = ang + 0.070;
        oppAngs[nAng++] = ang - 0.070;
    }
    for (int e = 0; e < c->unitCount && nAng < 20; e++) {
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
        int maxT = runPhysExtract(c, rCID, oppIdx, oppAngs[k], 1.0, myEo->endPos, &tf, moved);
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
                    const S4Unit *A = &c->units[i], *B = &c->units[j];
                    if (!((A->isEnemy && B->isAlly) || (B->isEnemy && A->isAlly))) continue;
                    double ed = hypot((double)(c->posX[i*MAX_TICKS+t] - c->posX[j*MAX_TICKS+t]),
                                      (double)(c->posY[i*MAX_TICKS+t] - c->posY[j*MAX_TICKS+t]));
                    if (inC[i][j] && ed > (double)(A->radius + B->radius) + 16.0) inC[i][j] = NO;
                    int nHit = detectCollisionHits(c, i, j, t, maxT, oppIdx, tf, inC[i][j], t - lastHit[i][j]);
                    if (nHit <= 0) continue;
                    inC[i][j] = YES; lastHit[i][j] = t;
                    int eI = A->isEnemy ? i : j, aI = A->isEnemy ? j : i;
                    if (allyHp[aI] <= 0.0) continue;
                    double d = (double)c->units[eI].damage * (double)nHit;
                    if (eI != oppIdx && (c->units[eI].flags & HF_ASSASSIN)) d *= 2.4;
                    if (c->units[eI].isBerserker && myEo->postHp[eI] < (double)c->units[eI].maxHp * 0.5 && c->units[eI].hp >= c->units[eI].maxHp * 0.5) d *= 1.85;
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
                danger += lost * 0.40;
                if (allyHp[a] <= 0.0) danger += 95.0 + (double)c->units[a].damage * 0.90;
            }
        }
        if (danger > worstDanger) { worstDanger = danger; worstDmg = rDmg; }
    }

    void *rem[1] = { &rCID }; callCached(c->m_worldSceneRemove, c->world, rem, NULL);
    if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, rClone, NULL, NULL);
    if (outOppDmg) *outOppDmg = worstDmg;
    return worstDanger;
}

// === СИМУЛЯТОР 1: СТАЦИОНАРНЫЙ ПРОБИВАЮЩИЙ РИКОШЕТНЫЙ ЛАЗЕР (СТРАЖ / ЧАСОВОЙ) ===
static S4Eval evaluateLaserMove(S4Ctx *c, double angle, BOOL withReply, S4MoveOption *optOut, int *simCounter) {
    S4Eval eo = {0}; eo.score = -1e9; eo.netScore = -1e9;
    const S4Unit *actU = &c->units[c->activeIdx];
    double simHp[MAX_UNITS]; int hitsTaken[MAX_UNITS] = {0};
    for (int i = 0; i < c->unitCount; i++) {
        simHp[i] = (double)c->units[i].hp;
        eo.endPos[i] = c->units[i].pos;
    }

    double beamR = (c->projRadiusOverride > 10 && c->projRadiusOverride < 150) ? (double)c->projRadiusOverride : 40.0;
    double ox = (double)actU->pos.x, oy = (double)actU->pos.y;
    double dx = cos(angle), dy = sin(angle);
    double remDist = 7800.0;
    S4Vec2Int pts[10]; int nPts = 0;
    pts[nPts++] = actU->pos;

    for (int b = 0; b < 4 && remDist > 20.0; b++) {
        double nx = 0.0, ny = 0.0; int obs = -1;
        double tHit = rayArenaAndObstacles(c, ox, oy, dx, dy, beamR, &nx, &ny, &obs);
        double step = fmin(tHit, remDist);
        double x1 = ox + step * dx, y1 = oy + step * dy;
        if (nPts < 10) pts[nPts++] = (S4Vec2Int){ (int32_t)llround(x1), (int32_t)llround(y1) };

        for (int e = 0; e < c->unitCount; e++) {
            if (!c->units[e].isEnemy || !c->units[e].alive || simHp[e] <= 0.0) continue;
            if (segHitsCircle(ox, oy, x1, y1, (double)c->units[e].pos.x, (double)c->units[e].pos.y, (double)c->units[e].radius + beamR + 10.0)) {
                double dmg = (double)actU->damage;
                if (c->units[e].hasDefDown) dmg *= 1.40;
                if (c->units[e].defence > 0) dmg -= fmin((double)c->units[e].defence, dmg * 0.60);
                if ((c->units[e].flags & HF_KNIGHT_SHIELD) && hitsTaken[e] == 0) dmg *= 0.50;
                if (c->units[e].isGargoyle) dmg *= 0.60;
                if (dmg < 1.0) dmg = 1.0;
                simHp[e] -= dmg;
                hitsTaken[e]++;
                eo.hitMask[e] = YES;
            }
        }
        remDist -= step;
        if (remDist <= 10.0 || tHit > step + 1.0) break;
        double dot = dx * nx + dy * ny;
        dx -= 2.0 * dot * nx; dy -= 2.0 * dot * ny;
        double dl = hypot(dx, dy); if (dl < 1e-6) break;
        dx /= dl; dy /= dl;
        ox = x1 + nx * 2.0; oy = y1 + ny * 2.0;
    }
    if (simCounter) (*simCounter)++;

    finalizeDamageScore(c, &eo, simHp, hitsTaken, 0.0, 0.0, 0.0);

    if (optOut) {
        optOut->pathLen = nPts;
        for (int i = 0; i < nPts; i++) optOut->path[i] = pts[i];
        optOut->allyPathCount = 0; optOut->enemyPathCount = 0;
    }

    if (withReply && c->cfg.antiReply && eo.kills < c->totalAliveEnemies && eo.score > 0.0) {
        BOOL okC = NO;
        void *cl = callCached(c->m_sceneClone, c->origScene, NULL, &okC);
        if (okC && cl) {
            if (!*(void **)((uint8_t *)cl + 0x70)) *(void **)((uint8_t *)cl + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
            eo.oppPenalty = evalOpponentReply(c, cl, &eo, &eo.oppReplyDmg, simCounter);
            eo.netScore = eo.score - eo.oppPenalty;
            if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cl, NULL, NULL);
        }
    }
    return eo;
}

// === СИМУЛЯТОР 2: СТАЦИОНАРНЫЙ СТРЕЛОК (СЕРДЦЕСТРЕЛ / РАКЕТЧИК) С УЧЁТОМ РЕАЛЬНЫХ СТАКОВ ===
static S4Eval evaluateExplosiveShootMove(S4Ctx *c, double angle, BOOL withReply, S4MoveOption *optOut, int *simCounter) {
    S4Eval eo = {0}; eo.score = -1e9; eo.netScore = -1e9;
    const S4Unit *actU = &c->units[c->activeIdx];
    double simHp[MAX_UNITS]; int hitsTaken[MAX_UNITS] = {0};
    for (int i = 0; i < c->unitCount; i++) {
        simHp[i] = (double)c->units[i].hp;
        eo.endPos[i] = c->units[i].pos;
    }

    double ox = (double)actU->pos.x, oy = (double)actU->pos.y;
    double dx = cos(angle), dy = sin(angle);
    double projR = (c->projRadiusOverride > 15 && c->projRadiusOverride < 180) ? (double)c->projRadiusOverride : 72.0;

    double bestT = rayArenaAndObstacles(c, ox, oy, dx, dy, projR, NULL, NULL, NULL);

    for (int u = 0; u < c->unitCount; u++) {
        if (u == c->activeIdx || c->units[u].isShared || !c->units[u].alive) continue;
        if (c->units[u].isAlly) {
            if (c->ignoreActorCount == 0 || isActorIgnoredByAim(c, c->units[u].actorID)) continue;
        } else if (c->ignoreActorCount > 0 && isActorIgnoredByAim(c, c->units[u].actorID)) {
            continue;
        }
        double cx = (double)c->units[u].pos.x, cy = (double)c->units[u].pos.y;
        double rr = (double)c->units[u].radius + projR;
        double fx = ox - cx, fy = oy - cy;
        double b = fx * dx + fy * dy;
        double cc = fx * fx + fy * fy - rr * rr;
        double disc = b * b - cc;
        if (disc >= 0.0) {
            double t = -b - sqrt(disc);
            if (t > 1.0 && t < bestT) bestT = t;
        }
    }
    if (bestT > 10000.0) bestT = 4000.0;

    double ix = ox + bestT * dx, iy = oy + bestT * dy;
    double blastR = (c->aimSplashArea > 200) ? (double)c->aimSplashArea
                    : ((actU->splashRadius > 200) ? (double)actU->splashRadius : 880.0);

    int stacks = (c->cfg.shooterStacks && actU->projStacks > 1) ? actU->projStacks : 1;
    double shotBaseDmg = (double)actU->damage * (actU->isOtter ? 1.51 : 1.0);
    int splashedCount = 0;

    for (int s = 0; s < stacks; s++) {
        for (int e = 0; e < c->unitCount; e++) {
            if (!c->units[e].isEnemy || !c->units[e].alive || simHp[e] <= 0.0) continue;
            double dist = hypot((double)c->units[e].pos.x - ix, (double)c->units[e].pos.y - iy);
            if (dist <= blastR + (double)c->units[e].radius) {
                double dmg = shotBaseDmg;
                if (c->units[e].hasDefDown) dmg *= 1.40;
                if (c->units[e].defence > 0) dmg -= fmin((double)c->units[e].defence, dmg * 0.60);
                if ((c->units[e].flags & HF_KNIGHT_SHIELD) && hitsTaken[e] == 0) dmg *= 0.50;
                if (c->units[e].isGargoyle) dmg *= 0.60;
                if (dmg < 1.0) dmg = 1.0;
                simHp[e] -= dmg;
                hitsTaken[e]++;
                eo.hitMask[e] = YES;
                if (s == 0) splashedCount++;
            }
        }
    }
    if (simCounter) (*simCounter)++;

    // Сердцестрел получает +1 взрывную стрелу за каждого задетого врага!
    double utilBonus = (c->cfg.shooterStacks && actU->isOtter && splashedCount >= 2)
                       ? ((double)splashedCount * shotBaseDmg * 0.35) : 0.0;
    finalizeDamageScore(c, &eo, simHp, hitsTaken, utilBonus, 0.0, 0.0);

    if (optOut) {
        optOut->pathLen = 2;
        optOut->path[0] = actU->pos;
        optOut->path[1] = (S4Vec2Int){ (int32_t)llround(ix), (int32_t)llround(iy) };
        optOut->allyPathCount = 0; optOut->enemyPathCount = 0;
    }

    if (withReply && c->cfg.antiReply && eo.kills < c->totalAliveEnemies && eo.score > 0.0) {
        BOOL okC = NO;
        void *cl = callCached(c->m_sceneClone, c->origScene, NULL, &okC);
        if (okC && cl) {
            if (!*(void **)((uint8_t *)cl + 0x70)) *(void **)((uint8_t *)cl + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
            eo.oppPenalty = evalOpponentReply(c, cl, &eo, &eo.oppReplyDmg, simCounter);
            eo.netScore = eo.score - eo.oppPenalty;
            if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cl, NULL, NULL);
        }
    }
    return eo;
}

static S4Eval evaluateMove(S4Ctx *c, double angle, double power, BOOL withReply, S4MoveOption *optOut, int *simCounter) {
    if (c->activeMode == MODE_LASER) return evaluateLaserMove(c, angle, withReply, optOut, simCounter);
    if (c->activeMode == MODE_SHOOT) return evaluateExplosiveShootMove(c, angle, withReply, optOut, simCounter);

    const S4Unit *actU = &c->units[c->activeIdx];
    BOOL isGhost = (c->activeMode == MODE_GHOST);
    S4Eval eo = {0}; eo.score = -1e9; eo.netScore = -1e9;
    BOOL ok = NO; void *cloned = NULL; int32_t cid = -1; BOOL owns = NO;
    void *baseSrc = c->simBaseScene ? c->simBaseScene : c->origScene;

    if (c->canReuseClone && c->reusableClone && c->reusableCloneID >= 0 && !withReply) {
        void *ua[1] = { baseSrc }; callCached(c->m_sceneUpdateClone, c->reusableClone, ua, &ok);
        if (c->m_sceneClearEvents) callCached(c->m_sceneClearEvents, c->reusableClone, NULL, NULL);
        cloned = c->reusableClone; cid = c->reusableCloneID;
    } else {
        cloned = callCached(c->m_sceneClone, baseSrc, NULL, &ok);
        if (!ok || !cloned) return eo;
        if (!*(void **)((uint8_t *)cloned + 0x70)) *(void **)((uint8_t *)cloned + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
        void *aa[1] = { cloned }; void *rID = callCached(c->m_worldSceneAdd, c->world, aa, &ok);
        if (!ok || !rID) { if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cloned, NULL, NULL); return eo; }
        cid = *(int32_t *)gApi.unbox(rID); owns = YES;
    }

    hardenVerifiedBumpers(c, cloned);

    S4Vec2Int startP[MAX_UNITS];
    for (int i = 0; i < c->unitCount; i++) startP[i] = c->units[i].pos;
    BOOL moved[MAX_UNITS] = {0}; S4Vec2Int tf = {0, 0};
    int maxTick = runPhysExtract(c, cid, c->activeIdx, angle, power, startP, &tf, moved);

    if (simCounter) (*simCounter)++;
    if (maxTick < 2) {
        if (owns) { void *rem[1] = { &cid }; callCached(c->m_worldSceneRemove, c->world, rem, NULL); if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, cloned, NULL, NULL); }
        return eo;
    }

    double simHp[MAX_UNITS]; int hitsTaken[MAX_UNITS]={0}, hitsDealt[MAX_UNITS]={0}, strikerSt[MAX_UNITS]={0}, miceM[MAX_UNITS]={0};
    int rocketTouchCnt[MAX_UNITS]={0};
    double miceDmg[MAX_UNITS]={0};
    BOOL simPois[MAX_UNITS]={0}, simDefD[MAX_UNITS]={0}, simAtkD[MAX_UNITS]={0}, simIgn[MAX_UNITS]={0}, simMummy[MAX_UNITS]={0};
    BOOL simBuf[MAX_UNITS]={0}, simHeal[MAX_UNITS]={0};
    BOOL inC[MAX_UNITS][MAX_UNITS], actHitT[MAX_TICKS]={0}; int lastH[MAX_UNITS][MAX_UNITS];
    for (int i = 0; i < c->unitCount; i++) {
        simHp[i] = (double)c->units[i].hp; simPois[i] = c->units[i].hasPoison; simDefD[i] = c->units[i].hasDefDown;
        eo.endPos[i].x = c->posX[i * MAX_TICKS + maxTick]; eo.endPos[i].y = c->posY[i * MAX_TICKS + maxTick];
        for (int j = 0; j < c->unitCount; j++) { inC[i][j] = NO; lastH[i][j] = -100; }
    }

    int wallB = 0; BOOL treantB = NO, activeHitBumper = NO, anyEnemyHitYet = NO;
    double utilDmgEq = 0.0, majorSupport = 0.0, totalHeal = 0.0;

    for (int t = 1; t <= maxTick; t++) {
        for (int i = 0; i < c->unitCount; i++) {
            if (!c->units[i].alive && !c->units[i].isShared) continue;
            for (int j = i + 1; j < c->unitCount; j++) {
                if (!moved[i] && !moved[j]) continue;
                if (!c->units[j].alive && !c->units[j].isShared) continue;
                const S4Unit *A = &c->units[i], *B = &c->units[j];
                double ed = hypot((double)(c->posX[i*MAX_TICKS+t] - c->posX[j*MAX_TICKS+t]),
                                  (double)(c->posY[i*MAX_TICKS+t] - c->posY[j*MAX_TICKS+t]));
                if (inC[i][j] && ed > (double)(A->radius + B->radius) + 16.0) inC[i][j] = NO;

                int nHit = detectCollisionHits(c, i, j, t, maxTick, c->activeIdx, tf, inC[i][j], t - lastH[i][j]);
                if (nHit <= 0) continue;

                inC[i][j] = YES; lastH[i][j] = t;
                if (i == c->activeIdx || j == c->activeIdx) { actHitT[t] = YES; if (t > 0) actHitT[t-1] = YES; }

                // A. Объекты карт (гриб/бампер, ловушки, баф-зоны)
                if (A->isShared || B->isShared) {
                    int sI = A->isShared ? i : j, oI = A->isShared ? j : i;
                    if (c->units[oI].isShared) continue;
                    if (c->units[sI].sharedKind == SH_HAZARD) {
                        if (c->cfg.smartAbilities) {
                            if (c->units[oI].isEnemy && simHp[oI] > 0.0) {
                                simHp[oI] -= fmax((double)c->units[oI].maxHp * 0.24, (double)actU->damage * 0.98);
                                hitsTaken[oI]++; eo.hitMask[oI] = YES; anyEnemyHitYet = YES;
                            } else if (c->units[oI].isAlly) {
                                utilDmgEq -= (double)c->units[oI].maxHp * 0.30;
                            }
                        }
                    } else if (c->units[sI].sharedKind == SH_BUFF) {
                        if (c->cfg.smartAbilities) {
                            if (c->units[oI].isAlly) { utilDmgEq += (double)actU->damage * 0.85; majorSupport += (double)actU->damage * 0.4; }
                            else if (c->units[oI].isEnemy) utilDmgEq -= (double)actU->damage * 0.70;
                        }
                    } else if (c->units[sI].sharedKind == SH_BUMPER) {
                        if (oI == c->activeIdx) { wallB++; if (!anyEnemyHitYet) activeHitBumper = YES; }
                    }
                    continue;
                }

                // Враг <-> Враг (поджог Блейза + проклятие Мумии)
                if (A->isEnemy && B->isEnemy) {
                    if (c->cfg.smartAbilities) {
                        if (simIgn[i] || simIgn[j]) {
                            double fd = (double)actU->damage * 0.80;
                            if (simHp[i] > 0.0) { simHp[i] -= fd; hitsTaken[i]++; eo.hitMask[i] = YES; }
                            if (simHp[j] > 0.0) { simHp[j] -= fd; hitsTaken[j]++; eo.hitMask[j] = YES; }
                        }
                        if (simMummy[i] && simHp[i] > 0.0) { simHp[i] -= (double)actU->damage * 0.75; hitsTaken[i]++; eo.hitMask[i] = YES; }
                        if (simMummy[j] && simHp[j] > 0.0) { simHp[j] -= (double)actU->damage * 0.75; hitsTaken[j]++; eo.hitMask[j] = YES; }
                    }
                    continue;
                }

                // B. НАШ ГЕРОЙ (АКТИВНЫЙ ИЛИ СОЮЗНИК) <-> ВРАГ
                if ((A->isAlly && B->isEnemy) || (B->isAlly && A->isEnemy)) {
                    int attI = A->isAlly ? i : j, defI = A->isAlly ? j : i;
                    const S4Unit *att = &c->units[attI], *def = &c->units[defI];
                    BOOL isAct = (attI == c->activeIdx);
                    anyEnemyHitYet = YES;
                    double relFactor = (isAct && activeHitBumper && !isGhost) ? 0.28 : 1.0;

                    for (int rep = 0; rep < nHit; rep++) {
                        if (simHp[defI] <= 0.0) break;
                        double dmg = (double)att->damage;
                        hitsDealt[attI]++; int hN = hitsDealt[attI];

                        // 1) Варвар (управляемый переключателем barbarianStack)
                        if (c->cfg.barbarianStack && (att->flags & HF_BARBARIAN)) {
                            dmg *= (1.0 + 0.45 * (double)(hN - 1));
                            if (!isAct) utilDmgEq += (double)att->baseDamage * 0.55; // Подкормка стаков Варвара союзником!
                        }
                        // 2) Гоблин / Дракончик от стен (управляемый переключателем goblinWall)
                        if (c->cfg.goblinWall && isAct && (att->flags & HF_GOBLIN) && wallB > 0) {
                            dmg *= (1.0 + 0.68 * (double)wallB);
                        }
                        if (c->cfg.goblinWall && isAct && (att->flags & HF_WALL_FIREBALL) && wallB > 0) {
                            dmg *= (1.0 + 0.40 * (double)wallB);
                        }
                        // 3) Ассасин на ЧУЖОМ ходу (управляемый переключателем assassinCombo)
                        if (c->cfg.assassinCombo && !isAct && (att->flags & HF_ASSASSIN)) {
                            dmg *= 2.55;
                        }
                        // 4) Остальные боевые способности (управляемые smartAbilities)
                        if (c->cfg.smartAbilities) {
                            if (att->flags & HF_GENIE_PCT) dmg = (double)def->maxHp * 0.20 + dmg * 0.05;
                            if ((att->flags & HF_NAGA_ENCH) && (def->hasEnchant || simPois[defI] || simDefD[defI] || simAtkD[defI])) dmg *= 1.75;
                            if (isAct && (att->flags & HF_YETI_RAMP) && hN >= 2) {
                                dmg *= 1.65;
                                if (hN == 2) utilDmgEq += (double)att->damage * 0.65;
                            }
                            if (isAct && (att->flags & HF_FIRST_STRIKE)) {
                                if (keyHas(att->key, "jaguar") && def->isNextEnemy) dmg *= 1.65;
                                else if (hN == 1) dmg *= 1.65;
                            }
                            if (isAct && att->isMultiRamp && hN >= 2) dmg *= 1.28;
                            if (isAct && treantB) dmg *= 1.65;
                            if (simDefD[defI]) dmg *= 1.40;
                            if (strikerSt[defI] > 0) dmg += (double)actU->damage * 0.45 * (double)strikerSt[defI];
                            if (simMummy[defI]) dmg += (double)actU->damage * 0.70;
                        }

                        if (def->defence > 0) dmg -= fmin((double)def->defence, dmg * 0.60);
                        if ((def->flags & HF_KNIGHT_SHIELD) && hitsTaken[defI] == 0) dmg *= 0.50;
                        if (def->isGargoyle) dmg *= 0.60;
                        if (dmg < 1.0) dmg = 1.0;

                        simHp[defI] -= dmg * relFactor;
                        hitsTaken[defI]++; eo.hitMask[defI] = YES;
                        if (!isAct) {
                            eo.allyComboHits++; eo.allyComboMask[attI] = YES;
                            // Зарядка Сердцестрела (+1 взрывная стрела за попадание по врагу!)
                            if (c->cfg.shooterStacks && att->isOtter) {
                                utilDmgEq += (double)att->damage * 1.15;
                                majorSupport += (double)att->damage * 0.65;
                            }
                        }

                        if (c->cfg.smartAbilities) {
                            if ((att->flags & HF_POISON_DOT) && !simPois[defI] && simHp[defI] > 0.0) {
                                simPois[defI] = YES;
                                utilDmgEq += fmin(simHp[defI], (double)att->damage * 1.25) * relFactor;
                            }
                            if (att->isMummy && !simMummy[defI] && simHp[defI] > 0.0) {
                                simMummy[defI] = YES;
                                utilDmgEq += fmin(simHp[defI] * 0.30, (double)att->damage * 0.90) * relFactor;
                            }
                            if (att->flags & HF_ARSONIST) simIgn[defI] = YES;
                            if ((att->flags & HF_DEF_DOWN) && !simDefD[defI] && simHp[defI] > 0.0) {
                                simDefD[defI] = YES;
                                utilDmgEq += fmin(simHp[defI] * 0.28, (double)att->damage * 1.15) * relFactor;
                            }
                            if (att->flags & HF_STRIKER_STACK) strikerSt[defI]++;
                            if ((att->flags & HF_ATK_DOWN) && !simAtkD[defI] && simHp[defI] > 0.0) {
                                simAtkD[defI] = YES;
                                utilDmgEq += (double)def->damage * (def->isNextEnemy ? 1.05 : 0.55) * relFactor;
                            }
                            if ((att->flags & HF_FROSTFOX) && def->hasEnchant) {
                                double heal = fmin((double)(att->maxHp - att->hp), (double)att->damage * 1.0);
                                simHp[attI] = fmin((double)att->maxHp, simHp[attI] + heal);
                                totalHeal += heal;
                                utilDmgEq += (heal * 0.80 + 14.0) * relFactor;
                            }
                            if ((att->flags & HF_VAMPIRE) && att->hp < att->maxHp) {
                                double heal = fmin((double)(att->maxHp - att->hp), (double)att->damage * 0.70);
                                simHp[attI] = fmin((double)att->maxHp, simHp[attI] + heal);
                                totalHeal += heal;
                                utilDmgEq += heal * 0.65 * relFactor;
                            }
                            if (att->flags & HF_MICE_MARKS) {
                                if (miceM[defI] < 3) { miceM[defI]++; miceDmg[defI] = (double)att->damage * 0.75 * relFactor; }
                            }

                            double ex = c->posX[defI*MAX_TICKS+t], ey = c->posY[defI*MAX_TICKS+t];
                            if (isAct && (att->flags & HF_WIZARD_PCT)) {
                                double sr = (att->splashRadius > 200) ? (double)att->splashRadius : 850.0;
                                for (int k = 0; k < c->unitCount; k++) {
                                    if (!c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                                    if (k == defI || hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey) <= sr) {
                                        simHp[k] -= simHp[k] * 0.20 * relFactor;
                                        if (k != defI) { hitsTaken[k]++; eo.hitMask[k] = YES; }
                                    }
                                }
                            } else if (isAct && (att->flags & HF_SPLASH_FLAT)) {
                                double sr = (att->splashRadius > 200) ? (double)att->splashRadius : 800.0;
                                for (int k = 0; k < c->unitCount; k++) {
                                    if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                                    if (hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey) <= sr) {
                                        simHp[k] -= dmg * 0.65 * relFactor; hitsTaken[k]++; eo.hitMask[k] = YES;
                                    }
                                }
                            } else if (isAct && (att->flags & HF_ARCHER_ARROWS) && hN == 1) {
                                double aD = (double)att->damage * 0.65 * relFactor;
                                BOOL pinnedW = (fabs(ex) > c->arenaHalfW - def->radius - 260.0) ||
                                               (fabs(ey) > c->arenaHalfH - def->radius - 260.0) ||
                                               (fabs(ex) + fabs(ey) > c->arenaHalfW + c->arenaHalfH - def->radius - 750.0);
                                if (pinnedW) {
                                    simHp[defI] -= aD * 2.65;
                                } else {
                                    double iAng = atan2(ey - (double)c->posY[attI*MAX_TICKS+t-1], ex - (double)c->posX[attI*MAX_TICKS+t-1]);
                                    double offA[3] = { -0.52, 0.0, 0.52 };
                                    for (int fi = 0; fi < 3; fi++) {
                                        double rx = cos(iAng + M_PI + offA[fi]), ry = sin(iAng + M_PI + offA[fi]);
                                        for (int k = 0; k < c->unitCount; k++) {
                                            if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                                            if (rayHitsCircle(ex, ey, rx, ry, c->posX[k*MAX_TICKS+t], c->posY[k*MAX_TICKS+t], c->units[k].radius + 35.0, 1700.0)) {
                                                simHp[k] -= aD; hitsTaken[k]++; eo.hitMask[k] = YES; break;
                                            }
                                        }
                                    }
                                }
                            } else if (isAct && (att->flags & HF_THUNDER_CHAIN)) {
                                int bN = -1; double bD = 1200.0;
                                for (int k = 0; k < c->unitCount; k++) {
                                    if (k == defI || !c->units[k].isEnemy || !c->units[k].alive || simHp[k] <= 0.0) continue;
                                    double d = hypot(c->posX[k*MAX_TICKS+t] - ex, c->posY[k*MAX_TICKS+t] - ey);
                                    if (d < bD) { bD = d; bN = k; }
                                }
                                if (bN >= 0) { simHp[bN] -= (double)att->damage * 0.75 * relFactor; hitsTaken[bN]++; eo.hitMask[bN] = YES; }
                            }
                        }
                    }
                    continue;
                }

                // C. СОЮЗНИК <-> СОЮЗНИК (ЗАРЯДКА РАКЕТЧИКА, КОРОТКИЙ ЛАЗЕР СТРАЖА, ТРЕНТ, ХИЛ, БАФЫ)
                if (A->isAlly && B->isAlly) {
                    int oA = (i == c->activeIdx) ? j : ((j == c->activeIdx) ? i : -1);
                    if (oA >= 0) {
                        const S4Unit *al = &c->units[oA];
                        if (c->cfg.smartAbilities && (al->flags & HF_TREANT)) treantB = YES;
                        // Зарядка Ракетчика касаниями (до 2 стаков за ход, управляемая shooterStacks!)
                        if (c->cfg.shooterStacks && al->isRocketeer && rocketTouchCnt[oA] < 2) {
                            rocketTouchCnt[oA]++;
                            double rv = (double)al->damage * 1.15;
                            utilDmgEq += rv; majorSupport += rv * 0.75;
                            eo.allyComboMask[oA] = YES;
                        }
                        // Короткий лазер союзного Стража при толчке (управляемый laserAim!)
                        if (c->cfg.laserAim && (al->flags & HF_LASER_BEAM) && !simBuf[oA] && t < maxTick) {
                            simBuf[oA] = YES;
                            double lx = (double)(c->posX[oA*MAX_TICKS+t+1] - c->posX[oA*MAX_TICKS+t]);
                            double ly = (double)(c->posY[oA*MAX_TICKS+t+1] - c->posY[oA*MAX_TICKS+t]);
                            double ll = hypot(lx, ly);
                            if (ll > 2.0) {
                                lx /= ll; ly /= ll;
                                double sx = c->posX[oA*MAX_TICKS+t], sy = c->posY[oA*MAX_TICKS+t];
                                for (int e = 0; e < c->unitCount; e++) {
                                    if (!c->units[e].isEnemy || !c->units[e].alive || simHp[e] <= 0.0) continue;
                                    if (rayHitsCircle(sx, sy, lx, ly, c->posX[e*MAX_TICKS+t], c->posY[e*MAX_TICKS+t], c->units[e].radius + 40.0, 1550.0)) {
                                        simHp[e] -= (double)al->damage * 0.85; hitsTaken[e]++; eo.hitMask[e] = YES; eo.allyComboMask[oA] = YES;
                                    }
                                }
                            }
                        }
                        if (c->cfg.smartAbilities) {
                            if ((actU->flags & HF_HEAL_ON_HIT) && !simHeal[oA]) {
                                simHeal[oA] = YES;
                                double miss = (double)al->maxHp - simHp[oA];
                                if (miss > (double)al->maxHp * 0.18 || al->isKong) {
                                    double hAmt = fmin(miss, (double)actU->damage * 1.35);
                                    simHp[oA] += hAmt; totalHeal += hAmt;
                                    double hpFrac = (double)al->hp / (double)(al->maxHp > 0 ? al->maxHp : 1);
                                    double hv = hAmt * ((hpFrac < 0.30) ? 1.25 : 0.75);
                                    utilDmgEq += hv; majorSupport += hv;
                                    eo.allyComboMask[oA] = YES;
                                    if (al->isKong) {
                                        double cx = c->posX[oA*MAX_TICKS+t], cy = c->posY[oA*MAX_TICKS+t];
                                        for (int e = 0; e < c->unitCount; e++) {
                                            if (c->units[e].isEnemy && c->units[e].alive && simHp[e] > 0.0 &&
                                                hypot(c->posX[e*MAX_TICKS+t] - cx, c->posY[e*MAX_TICKS+t] - cy) < 1050.0) {
                                                simHp[e] -= (double)al->damage * 1.20; hitsTaken[e]++; eo.hitMask[e] = YES; anyEnemyHitYet = YES;
                                            }
                                        }
                                    }
                                }
                            }
                            if ((actU->flags & HF_ALLY_BUFF) && !simBuf[oA] && !al->hasEnchant) {
                                simBuf[oA] = YES;
                                double mult = keyHas(al->key, "satyr") ? 1.95 : (keyHas(actU->key, "enchantress") ? 1.45 : 1.05);
                                double bv = (double)al->damage * mult;
                                utilDmgEq += bv; majorSupport += bv;
                                eo.allyComboMask[oA] = YES;
                            }
                        }
                    }
                }
            }
        }
        if (t < maxTick && !actHitT[t] && !actHitT[t-1]) {
            const int32_t *pxa = c->posX + c->activeIdx * MAX_TICKS, *pya = c->posY + c->activeIdx * MAX_TICKS;
            double vx0 = pxa[t]-pxa[t-1], vy0 = pya[t]-pya[t-1], vx1 = pxa[t+1]-pxa[t], vy1 = pya[t+1]-pya[t];
            double l0 = hypot(vx0, vy0), l1 = hypot(vx1, vy1);
            if (l0 > 12.0 && l1 > 12.0 && (vx0*vx1 + vy0*vy1)/(l0*l1) < 0.88) {
                wallB++;
                if (c->cfg.goblinWall && (actU->flags & HF_WALL_FIREBALL) && wallB <= 2) {
                    double rdx = vx1 / l1, rdy = vy1 / l1;
                    for (int e = 0; e < c->unitCount; e++) {
                        if (!c->units[e].isEnemy || !c->units[e].alive || simHp[e] <= 0.0) continue;
                        if (rayHitsCircle(pxa[t], pya[t], rdx, rdy, c->posX[e*MAX_TICKS+t], c->posY[e*MAX_TICKS+t], c->units[e].radius + 45.0, 2600.0)) {
                            simHp[e] -= (double)actU->damage * 0.85; hitsTaken[e]++; eo.hitMask[e] = YES; break;
                        }
                    }
                }
            }
        }
    }

    // === ЭФФЕКТЫ КОНЦА ХОДА ===
    if (c->cfg.smartAbilities) {
        for (int i = 0; i < c->unitCount; i++) {
            if (miceM[i] > 0 && c->units[i].isEnemy && c->units[i].alive && simHp[i] > 0.0) {
                simHp[i] -= miceDmg[i] * (double)miceM[i]; eo.hitMask[i] = YES;
            }
        }
        if (actU->flags & HF_HEAL_AURA_END) {
            double mx = eo.endPos[c->activeIdx].x, my = eo.endPos[c->activeIdx].y;
            double hRad = (actU->splashRadius > 200) ? (double)actU->splashRadius : 920.0;
            for (int a = 0; a < c->unitCount; a++) {
                if (!c->units[a].isAlly || !c->units[a].alive || a == c->activeIdx) continue;
                if (hypot((double)eo.endPos[a].x - mx, (double)eo.endPos[a].y - my) <= hRad) {
                    double miss = (double)c->units[a].maxHp - simHp[a];
                    if (miss > (double)c->units[a].maxHp * 0.18 || c->units[a].isKong) {
                        double hAmt = fmin(miss, (double)actU->damage * 1.25);
                        simHp[a] += hAmt; totalHeal += hAmt;
                        double hpFrac = (double)c->units[a].hp / (double)(c->units[a].maxHp > 0 ? c->units[a].maxHp : 1);
                        double hv = hAmt * ((hpFrac < 0.35) ? 1.25 : 0.75);
                        utilDmgEq += hv; majorSupport += hv;
                        eo.allyComboMask[a] = YES;
                        if (c->units[a].isKong) {
                            for (int e = 0; e < c->unitCount; e++) {
                                if (c->units[e].isEnemy && c->units[e].alive && simHp[e] > 0.0 &&
                                    hypot(eo.endPos[e].x - eo.endPos[a].x, eo.endPos[e].y - eo.endPos[a].y) < 1050.0) {
                                    simHp[e] -= (double)c->units[a].damage * 1.20; hitsTaken[e]++; eo.hitMask[e] = YES;
                                }
                            }
                        }
                    }
                }
            }
        }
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
        if (actU->flags & HF_GOLEM_BOULDER) {
            int clE = -1; double bD = 1e9;
            for (int i = 0; i < c->unitCount; i++) {
                if (c->units[i].isEnemy && c->units[i].alive && simHp[i] > 0.0) {
                    double d = hypot(eo.endPos[i].x - eo.endPos[c->activeIdx].x, eo.endPos[i].y - eo.endPos[c->activeIdx].y);
                    if (d < bD) { bD = d; clE = i; }
                }
            }
            if (clE >= 0) { simHp[clE] -= (double)actU->damage * 0.85; hitsTaken[clE]++; eo.hitMask[clE] = YES; }
        }
    }

    finalizeDamageScore(c, &eo, simHp, hitsTaken, utilDmgEq, majorSupport, totalHeal);

    if (optOut) {
        int st = (maxTick > MAX_PATH_PTS - 2) ? (maxTick / (MAX_PATH_PTS - 2)) : 1; if (st < 1) st = 1;
        int pL = 0;
        for (int t = 0; t <= maxTick && pL < MAX_PATH_PTS; t++) if ((t % st == 0) || t == maxTick) {
            optOut->path[pL] = (S4Vec2Int){c->posX[c->activeIdx*MAX_TICKS+t], c->posY[c->activeIdx*MAX_TICKS+t]}; pL++;
        }
        optOut->pathLen = pL; optOut->allyPathCount = 0; optOut->enemyPathCount = 0;
        int ss = (maxTick > 44) ? (maxTick / 44) : 1; if (ss < 1) ss = 1;
        for (int u = 0; u < c->unitCount; u++) {
            if (u == c->activeIdx || !moved[u]) continue;
            if (c->units[u].isAlly && optOut->allyPathCount < 4) {
                int sl = optOut->allyPathCount++, n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) if ((t % ss == 0) || t == maxTick) { optOut->allyPaths[sl][n] = (S4Vec2Int){c->posX[u*MAX_TICKS+t], c->posY[u*MAX_TICKS+t]}; n++; }
                optOut->allyPathLens[sl] = n;
            } else if (c->units[u].isEnemy && optOut->enemyPathCount < 4) {
                int sl = optOut->enemyPathCount++, n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) if ((t % ss == 0) || t == maxTick) { optOut->enemyPaths[sl][n] = (S4Vec2Int){c->posX[u*MAX_TICKS+t], c->posY[u*MAX_TICKS+t]}; n++; }
                optOut->enemyPathLens[sl] = n;
            }
        }
    }

    if (withReply && c->cfg.antiReply && eo.kills < c->totalAliveEnemies && eo.score > 0.0) {
        if (isGhost) {
            BOOL okR = NO;
            void *fullCl = callCached(c->m_sceneClone, c->origScene, NULL, &okR);
            if (okR && fullCl) {
                if (!*(void **)((uint8_t *)fullCl + 0x70)) *(void **)((uint8_t *)fullCl + 0x70) = *(void **)((uint8_t *)c->origScene + 0x70);
                eo.oppPenalty = evalOpponentReply(c, fullCl, &eo, &eo.oppReplyDmg, simCounter);
                eo.netScore = eo.score - eo.oppPenalty;
                if (c->m_sceneDestroy) callCached(c->m_sceneDestroy, fullCl, NULL, NULL);
            }
        } else {
            eo.oppPenalty = evalOpponentReply(c, cloned, &eo, &eo.oppReplyDmg, simCounter);
            eo.netScore = eo.score - eo.oppPenalty;
        }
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

static void insertTopPeak(double *scores, double *angles, int maxN, double sc, double ang, double minSep) {
    for (int i = 0; i < maxN; i++) {
        if (scores[i] <= -1e8) continue;
        if (fabs(atan2(sin(ang - angles[i]), cos(ang - angles[i]))) < minSep) {
            if (sc > scores[i]) {
                scores[i] = sc; angles[i] = ang;
                while (i > 0 && scores[i] > scores[i - 1]) {
                    double ts = scores[i]; scores[i] = scores[i - 1]; scores[i - 1] = ts;
                    double ta = angles[i]; angles[i] = angles[i - 1]; angles[i - 1] = ta;
                    i--;
                }
            }
            return;
        }
    }
    if (sc <= scores[maxN - 1]) return;
    int pos = maxN - 1;
    while (pos > 0 && sc > scores[pos - 1]) {
        scores[pos] = scores[pos - 1]; angles[pos] = angles[pos - 1];
        pos--;
    }
    scores[pos] = sc; angles[pos] = ang;
}

static inline double clampPos(double x) { return (x > 0.0) ? x : 0.0; }

typedef struct {
    double angle;
    double power;
    double finalMetric;
    int totalDmg, kills, enemyHits, allyComboHits, healAmt, oppReplyDmg;
} S4FinCand;

static const char *modeBadge(int m) {
    if (m == MODE_GHOST) return "[П]";
    if (m == MODE_LASER) return "[Л]";
    if (m == MODE_SHOOT) return "[С]";
    return "";
}

static void formatOptionTexts(S4MoveOption *opt, int idx1, const char *heroKey, int mode, int simCnt, double elapsedMs) {
    char powTag[12] = "";
    if (opt->power < 0.94) snprintf(powTag, sizeof(powTag), " %d%%", (int)llround(opt->power * 100.0));

    if (opt->healAmt >= 20) {
        if (opt->kills > 0)
            snprintf(opt->btnText, sizeof(opt->btnText), "%d) Ур:%d Уб:%d +%d%s", idx1, opt->totalDmg, opt->kills, opt->healAmt, powTag);
        else
            snprintf(opt->btnText, sizeof(opt->btnText), "%d) Ур:%d Хил:+%d Х:%d%s", idx1, opt->totalDmg, opt->healAmt, opt->enemyHits, powTag);
    } else if (opt->kills > 0) {
        snprintf(opt->btnText, sizeof(opt->btnText), "%d) Ур:%d Уб:%d Х:%d%s (-%d)", idx1, opt->totalDmg, opt->kills, opt->enemyHits, powTag, opt->oppReplyDmg);
    } else if (opt->allyComboHits > 0) {
        snprintf(opt->btnText, sizeof(opt->btnText), "%d) Ур:%d Х:%d С:%d%s (-%d)", idx1, opt->totalDmg, opt->enemyHits, opt->allyComboHits, powTag, opt->oppReplyDmg);
    } else {
        snprintf(opt->btnText, sizeof(opt->btnText), "%d) Ур:%d Х:%d%s Отв:-%d", idx1, opt->totalDmg, opt->enemyHits, powTag, opt->oppReplyDmg);
    }
    snprintf(opt->statusText, sizeof(opt->statusText), "#%d %s%s%s | Уб:%d Ур:%d Х:%d Отв:-%d | %.1fс",
             idx1, heroKey, modeBadge(mode), powTag, opt->kills, opt->totalDmg, opt->enemyHits, opt->oppReplyDmg, elapsedMs / 1000.0);
    (void)simCnt;
}

static void computeSmartPlan(S4MovePlan *plan) {
    memset(plan, 0, sizeof(*plan));
    if (!initIL2API()) { snprintf(plan->errStatus, sizeof(plan->errStatus), "Нет IL2CPP API"); return; }
    double t0 = nowMs();
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng) { snprintf(plan->errStatus, sizeof(plan->errStatus), "Зайди в матч"); return; }

    int16_t ownerIdx = callI16(eng, "get_OwnerIndex");
    int16_t turnID   = callI16(eng, "get_TurnID");
    void *uOn = callM(eng, "get_UnitOnTurn", 0, NULL, NULL);
    void *mm = fPtr(eng, "matchModel"), *ts = fPtr(eng, "turnState"), *phx = fPtr(eng, "physics");
    void *wld = phx ? fPtr(phx, "world") : NULL, *scn = phx ? fPtr(phx, "scene") : NULL;
    if (!uOn || !ts || !wld || !scn) { snprintf(plan->errStatus, sizeof(plan->errStatus), "Жду арену..."); return; }

    S4Ctx c = {0};
    c.cfg = gCfg;
    c.engine = eng; c.world = wld; c.origScene = scn; c.simBaseScene = scn; c.reusableCloneID = -1;
    c.activeRawUnit = uOn; c.activeIdx = -1; c.activeActorID = -1;
    c.arenaHalfW = 1900.0; c.arenaHalfH = 2600.0;
    c.posX = calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    c.posY = calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    if (!c.posX || !c.posY) { free(c.posX); free(c.posY); snprintf(plan->errStatus, sizeof(plan->errStatus), "Нет памяти"); return; }

    if (mm) {
        void *tSetup = fPtr(mm, "tableSetup");
        if (tSetup) {
            int32_t tw = callInt(tSetup, "get_Width"), th = callInt(tSetup, "get_Height");
            if (tw > 1000 && tw < 20000) c.arenaHalfW = tw * 0.5;
            if (th > 1000 && th < 20000) c.arenaHalfH = th * 0.5;
            il2Str(callM(tSetup, "get_Key", 0, NULL, NULL), c.arenaKey, sizeof(c.arenaKey));
        }
    }
    int16_t nextOpp0 = -1, nextOpp1 = -1;
    if (mm) {
        int32_t oppP = (ownerIdx == 0) ? 1 : 0, z0 = 0, z1 = 1;
        void *a0[2] = { &oppP, &z0 }, *a1[2] = { &oppP, &z1 };
        void *n0 = callM(mm, "GetNextUnitInInitiative", 2, a0, NULL);
        void *n1 = callM(mm, "GetNextUnitInInitiative", 2, a1, NULL);
        if (n0) nextOpp0 = callI16(n0, "get_UnitIndex");
        if (n1) nextOpp1 = callI16(n1, "get_UnitIndex");
    }

    int16_t actUid = callI16(uOn, "get_UnitIndex");
    int32_t uCnt = callInt(ts, "get_MatchUnitCount");
    for (int32_t i = 0; i <= uCnt + 3 && c.unitCount < MAX_UNITS; i++) {
        void *ai[1] = { &i };
        void *u = callM(ts, "GetUnitAt", 1, ai, NULL); if (!u) continue;
        int16_t uid = callI16(u, "get_UnitIndex");
        BOOL dup = NO; for (int k = 0; k < c.unitCount; k++) if (c.units[k].unitIndex == uid) { dup = YES; break; }
        if (dup) continue;

        S4Unit inf = {0};
        inf.unitIndex = uid; inf.playerIndex = callI16(u, "get_PlayerIndex");
        inf.hp = callInt(u, "get_Health"); inf.maxHp = callInt(u, "get_TotalHealth");
        inf.damage = callInt(u, "get_Damage");
        inf.baseDamage = callDefAttr(u, 1); if (inf.baseDamage <= 0) inf.baseDamage = inf.damage;
        inf.defence = callAttr(u, 6); inf.splashRadius = callAttr(u, 8);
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
        inf.isBerserker = keyHas(inf.key, "berserker");
        inf.isRobot     = keyHas(inf.key, "robot");
        inf.isGargoyle  = keyHas(inf.key, "gargoyle");
        inf.isEgg       = keyHas(inf.key, "egg");
        inf.isKong      = keyHas(inf.key, "kong");
        inf.isMummy     = keyHas(inf.key, "mummy");
        inf.isOtter     = keyHas(inf.key, "otter") || keyHas(inf.key, "heartseeker");
        inf.isRocketeer = keyHas(inf.key, "rocketeer");
        inf.isMultiRamp = keyHas(inf.key, "monkeyking") || keyHas(inf.key, "werewolf") || keyHas(inf.key, "owl") ||
                          keyHas(inf.key, "griffin") || keyHas(inf.key, "bamboosoldier") || keyHas(inf.key, "viking");
        inf.projStacks  = readProjectileStacks(u, inf.damage, inf.baseDamage, inf.isOtter, inf.isRocketeer);

        void *ench = callM(u, "get_Enchant", 0, NULL, NULL);
        if (ench) {
            inf.hasEnchant = YES;
            void *ek = callM(ench, "get_EnchantDescriptionKey", 0, NULL, NULL);
            if (!ek) ek = callM(ench, "get_EnchantShorthandKey", 0, NULL, NULL);
            il2Str(ek, inf.enchantKey, sizeof(inf.enchantKey));
            if (keyHas(inf.enchantKey, "poison") || keyHas(inf.enchantKey, "burn") || keyHas(inf.enchantKey, "curse")) inf.hasPoison = YES;
            if (keyHas(inf.enchantKey, "def") || keyHas(inf.enchantKey, "vuln") || keyHas(inf.enchantKey, "sorc")) inf.hasDefDown = YES;
        }
        int32_t uid32 = uid; void *au[1] = { &uid32 };
        void *act = callM(ts, "GetUnitActor", 1, au, NULL);
        inf.actorID = act ? callInt(act, "get_ID") : -1;
        inf.cb = act ? callInt(act, "get_CollisionBehaviour") : 0;
        if (inf.isShared) {
            BOOL isPass = callBool(u, "get_IsPassable");
            BOOL isSol  = act ? (callBool(act, "get_IsSolid") || callBool(act, "get_IsSuperSolid")) : NO;
            inf.sharedKind = classifyShared(inf.key, c.arenaKey, isPass, isSol, inf.cb);
            inf.isHardBumper = (inf.sharedKind == SH_BUMPER);
            if (inf.radius <= 0) inf.radius = 220;
        }
        int sl = c.unitCount++; c.units[sl] = inf;
        if (uid == actUid) { c.activeIdx = sl; c.activeActorID = inf.actorID; }
        if (inf.isEnemy && inf.alive) c.totalAliveEnemies++;
        if (inf.isAlly  && inf.alive) c.totalAliveAllies++;
    }
    if (c.activeIdx < 0 || c.activeActorID < 0 || c.totalAliveEnemies == 0) {
        free(c.posX); free(c.posY); snprintf(plan->errStatus, sizeof(plan->errStatus), "Нет цели"); return;
    }

    // === АВТО-ОПРЕДЕЛЕНИЕ РЕЖИМА С УЧЁТОМ ПЕРЕКЛЮЧАТЕЛЕЙ ПОЛЬЗОВАТЕЛЯ ===
    S4Unit *au = &c.units[c.activeIdx];
    BOOL splashPrev = NO;
    int32_t radOv = 0, cbOv = 0, fricOv = -1;
    void *aimCfg = callM(eng, "get_CurrentTurnAimSettings", 0, NULL, NULL);
    if (aimCfg) {
        splashPrev           = callBool(aimCfg, "get_SplashDamagePreviewEnabled");
        c.aimSplashArea      = callInt(aimCfg,  "get_SplashDamageArea");
        radOv                = callInt(aimCfg,  "get_UnitRadiusOverride");
        fricOv               = callInt(aimCfg,  "get_UnitSlidingFrictionOverride");
        cbOv                 = callInt(aimCfg,  "get_UnitCollisionBehaviourOverride");
        c.projRadiusOverride = radOv;
        if (c.aimSplashArea > 200 && c.aimSplashArea < 2500 && au->splashRadius <= 0) au->splashRadius = c.aimSplashArea;
        void *ignList = callM(aimCfg, "get_IgnoreObjectsCollision", 0, NULL, NULL);
        if (ignList) c.ignoreActorCount = readIntList(&c, ignList, c.ignoreActors, MAX_UNITS);
    }

    if (c.cfg.shooterStacks && ((au->flags & HF_RANGED_EXPLOSIVE) || splashPrev ||
        (radOv > 0 && radOv < au->radius - 30 && c.aimSplashArea > 200))) {
        c.activeMode = MODE_SHOOT;
        au->flags |= HF_RANGED_EXPLOSIVE;
    } else if (c.cfg.laserAim && ((au->flags & HF_LASER_BEAM) ||
               (radOv > 0 && radOv < au->radius - 30 && ((cbOv & 64) != 0 || fricOv == 0)))) {
        c.activeMode = MODE_LASER;
        au->flags |= HF_LASER_BEAM;
    } else if (c.cfg.wraithCorridor && ((au->flags & HF_GO_THROUGH) || (cbOv & 64) || callBool(uOn, "get_IsPassable"))) {
        c.activeMode = MODE_GHOST;
        au->flags |= HF_GO_THROUGH;
    } else {
        c.activeMode = MODE_BALL;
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
    c.m_sceneRemoveActor = gApi.cls_get_method(sC, "RemoveActor", 1);
    c.m_sceneClearEvents = gApi.cls_get_method(sC, "ClearLastEvents", 0);

    int32_t aid0 = c.activeActorID; void *aa0[1] = { &aid0 };
    void *origB = callCached(c.m_sceneGetActor, scn, aa0, NULL);
    if (origB) c.m_ballGetPos = gApi.cls_get_method(gApi.obj_get_class(origB), "get_Position", 0);
    if (!initShotObj(&c) || !c.m_worldRunSim) { free(c.posX); free(c.posY); snprintf(plan->errStatus, sizeof(plan->errStatus), "Нет RunSim"); return; }

    BOOL isRayHero = (c.activeMode == MODE_LASER || c.activeMode == MODE_SHOOT);
    BOOL isGhost   = (c.activeMode == MODE_GHOST);
    void *ghostTemplateScene = NULL;

    if (isGhost && c.m_sceneClone && c.m_sceneRemoveActor) {
        BOOL okG = NO;
        void *gs = callCached(c.m_sceneClone, scn, NULL, &okG);
        if (okG && gs) {
            if (!*(void **)((uint8_t *)gs + 0x70)) *(void **)((uint8_t *)gs + 0x70) = *(void **)((uint8_t *)scn + 0x70);
            removeOtherHeroesFromScene(&c, gs, c.activeIdx);
            ghostTemplateScene = gs;
            c.simBaseScene = gs;
        }
    }

    if (!isRayHero && c.m_sceneClone && c.m_sceneUpdateClone && c.m_worldSceneAdd) {
        BOOL okC = NO; void *rc = callCached(c.m_sceneClone, c.simBaseScene, NULL, &okC);
        if (okC && rc) {
            if (!*(void **)((uint8_t *)rc + 0x70)) *(void **)((uint8_t *)rc + 0x70) = *(void **)((uint8_t *)scn + 0x70);
            void *aRc[1] = { rc }; void *rID = callCached(c.m_worldSceneAdd, wld, aRc, &okC);
            if (okC && rID) { c.reusableClone = rc; c.reusableCloneID = *(int32_t *)gApi.unbox(rID); c.canReuseClone = YES; }
        }
    }

    S4Vec2Int actP = c.units[c.activeIdx].pos;
    int simCnt = 0;
    if (!isRayHero && c.canReuseClone && c.m_ballGetPos) {
        double testA = atan2(-actP.y, -actP.x);
        for (int e = 0; e < c.unitCount; e++) {
            if (c.units[e].isEnemy && c.units[e].alive) { testA = atan2(c.units[e].pos.y - actP.y, c.units[e].pos.x - actP.x); break; }
        }
        evaluateMove(&c, testA, 1.0, NO, NULL, &simCnt);
        void *uS[1] = { c.simBaseScene }; callCached(c.m_sceneUpdateClone, c.reusableClone, uS, NULL);
        for (int u = 0; u < c.unitCount; u++) {
            if (isGhost && u != c.activeIdx) continue;
            if (c.units[u].isShared || !c.units[u].alive || c.units[u].actorID < 0) continue;
            int32_t uAid = c.units[u].actorID; void *auA[1] = { &uAid };
            void *bA = callCached(c.m_sceneGetActor, c.reusableClone, auA, NULL);
            BOOL okP = NO; void *rp = bA ? callCached(c.m_ballGetPos, bA, NULL, &okP) : NULL;
            if (!okP || !rp) { c.canReuseClone = NO; break; }
            S4Vec2Int pr = *(S4Vec2Int *)gApi.unbox(rp);
            if (abs(pr.x - c.units[u].pos.x) > 4 || abs(pr.y - c.units[u].pos.y) > 4) { c.canReuseClone = NO; break; }
        }
    }

    // === ЭТАП 1: ГЕНЕРАЦИЯ УГЛОВ ПОД КОНКРЕТНЫХ ГЕРОЕВ И ИХ ВКЛЮЧЁННЫЕ ФУНКЦИИ ===
    double cands[960]; int nC = 0;
    double eW = c.arenaHalfW - c.units[c.activeIdx].radius, eH = c.arenaHalfH - c.units[c.activeIdx].radius;
    BOOL isGoblinAct = c.cfg.goblinWall && ((au->flags & (HF_GOBLIN | HF_WALL_FIREBALL)) != 0);

    if (isRayHero) {
        for (int e = 0; e < c.unitCount; e++) {
            if (!c.units[e].isEnemy || !c.units[e].alive) continue;
            double ex = c.units[e].pos.x, ey = c.units[e].pos.y;
            addAng(cands, &nC, 960, atan2(ey - actP.y, ex - actP.x), 0.004);
            // Для Лазера добавляем точные 1-стенные отражения к каждому врагу!
            if (c.activeMode == MODE_LASER) {
                double mx[4] = { -2*c.arenaHalfW-ex, 2*c.arenaHalfW-ex, ex, ex };
                double my[4] = { ey, ey, -2*c.arenaHalfH-ey, 2*c.arenaHalfH-ey };
                for (int w = 0; w < 4; w++) addAng(cands, &nC, 960, atan2(my[w] - actP.y, mx[w] - actP.x), 0.004);
            }
            for (int e2 = e + 1; e2 < c.unitCount; e2++) {
                if (!c.units[e2].isEnemy || !c.units[e2].alive) continue;
                double mx = 0.5 * (ex + c.units[e2].pos.x), my = 0.5 * (ey + c.units[e2].pos.y);
                addAng(cands, &nC, 960, atan2(my - actP.y, mx - actP.x), 0.004);
            }
        }
        for (int k = 0; k < 720; k++) addAng(cands, &nC, 960, ((double)k * 0.5) * M_PI / 180.0, 0.004);
    } else {
        const double cutFanDeg[13] = { 0.0, 1.8, -1.8, 4.0, -4.0, 7.0, -7.0, 11.0, -11.0, 16.0, -16.0, 23.0, -23.0 };
        for (int e = 0; e < c.unitCount; e++) {
            if (!c.units[e].isEnemy || !c.units[e].alive) continue;
            double ex = c.units[e].pos.x, ey = c.units[e].pos.y, aE = atan2(ey - actP.y, ex - actP.x);
            double hDE = c.units[c.activeIdx].radius + c.units[e].radius;

            for (int f = 0; f < 13; f++) addAng(cands, &nC, 960, aE + cutFanDeg[f] * M_PI / 180.0, 0.0085);

            // 1) Прижимы к стенам (для обычных героев)
            if (!isGhost) {
                double wDirX[4] = { -1.0, 1.0, 0.0, 0.0 }, wDirY[4] = { 0.0, 0.0, -1.0, 1.0 };
                for (int w = 0; w < 4; w++) {
                    double ga = atan2((ey - wDirY[w] * hDE) - actP.y, (ex - wDirX[w] * hDE) - actP.x);
                    addAng(cands, &nC, 960, ga, 0.0085);
                    addAng(cands, &nC, 960, ga + 0.028, 0.0085);
                    addAng(cands, &nC, 960, ga - 0.028, 0.0085);
                }
            }

            // 2) 1-стенные и угловые 2-стенные рикошеты
            double mx[4] = { -2*eW-ex, 2*eW-ex, ex, ex }, my[4] = { ey, ey, -2*eH-ey, 2*eH-ey };
            for (int w = 0; w < 4; w++) addAng(cands, &nC, 960, atan2(my[w] - actP.y, mx[w] - actP.x), 0.0085);
            double cx[4] = { -2*eW-ex, 2*eW-ex, -2*eW-ex, 2*eW-ex };
            double cy[4] = { -2*eH-ey, -2*eH-ey, 2*eH-ey, 2*eH-ey };
            for (int k = 0; k < 4; k++) addAng(cands, &nC, 960, atan2(cy[k] - actP.y, cx[k] - actP.x), 0.0085);

            // 3) СПЕЦ-ГЕНЕРАТОР ДЛЯ ГОБЛИНА / ДРАКОНЧИКА (2- и 3-стенные серии рикошетов!)
            if (isGoblinAct) {
                // Двойные противоположные рикошеты (лево->право, верх->низ) + тройные угловые!
                double g2x[6] = { -4*eW+ex, 4*eW+ex, ex, ex, -4*eW+ex, 4*eW+ex };
                double g2y[6] = { ey, ey, -4*eH+ey, 4*eH+ey, -2*eH-ey, 2*eH-ey };
                for (int g = 0; g < 6; g++) {
                    double ga = atan2(g2y[g] - actP.y, g2x[g] - actP.x);
                    addAng(cands, &nC, 960, ga, 0.008);
                    addAng(cands, &nC, 960, ga + 0.020, 0.008);
                    addAng(cands, &nC, 960, ga - 0.020, 0.008);
                }
            }

            // 4) СПЕЦ-ГЕНЕРАТОР ДЛЯ ПРИЗРАКА («коридоры туда-обратно» через врага в стену за его спиной!)
            if (isGhost) {
                // Прошить врага и вернуться прямо в него после отражения от ближайших стен/углов!
                double gx[4] = { -2*eW-ex, 2*eW-ex, ex, ex }, gy[4] = { ey, ey, -2*eH-ey, 2*eH-ey };
                for (int w = 0; w < 4; w++) {
                    double ga = atan2(gy[w] - actP.y, gx[w] - actP.x);
                    addAng(cands, &nC, 960, ga + 0.018, 0.008);
                    addAng(cands, &nC, 960, ga - 0.018, 0.008);
                }
                // Линии через пары врагов (прошить обоих сразу!)
                for (int e2 = e + 1; e2 < c.unitCount; e2++) {
                    if (!c.units[e2].isEnemy || !c.units[e2].alive) continue;
                    double mx2 = 0.5 * (ex + c.units[e2].pos.x), my2 = 0.5 * (ey + c.units[e2].pos.y);
                    double pa = atan2(my2 - actP.y, mx2 - actP.x);
                    addAng(cands, &nC, 960, pa, 0.008);
                    addAng(cands, &nC, 960, pa + 0.026, 0.008);
                    addAng(cands, &nC, 960, pa - 0.026, 0.008);
                }
            } else {
                // 5) Толкнуть врага в союзника (ОСОБЕННО В АССАСИНА И ВАРВАРА!), в другого врага или в ловушку
                for (int j = 0; j < c.unitCount; j++) {
                    if (j == e || j == c.activeIdx) continue;
                    BOOL isKeyAlly = c.units[j].isAlly && c.units[j].alive &&
                                     ((c.cfg.assassinCombo && (c.units[j].flags & HF_ASSASSIN)) ||
                                      (c.cfg.barbarianStack && (c.units[j].flags & HF_BARBARIAN)));
                    BOOL want = (c.units[j].isAlly && c.units[j].alive) ||
                                (c.units[j].isEnemy && c.units[j].alive) ||
                                (c.cfg.smartAbilities && c.units[j].isShared && c.units[j].sharedKind == SH_HAZARD);
                    if (!want) continue;
                    double dx = c.units[j].pos.x - ex, dy = c.units[j].pos.y - ey, d = hypot(dx, dy);
                    if (d > 10.0) {
                        double ga = atan2((ey - dy/d*hDE) - actP.y, (ex - dx/d*hDE) - actP.x);
                        addAng(cands, &nC, 960, ga, 0.0085);
                        addAng(cands, &nC, 960, ga + 0.022, 0.0085);
                        addAng(cands, &nC, 960, ga - 0.022, 0.0085);
                        if (isKeyAlly) {
                            addAng(cands, &nC, 960, ga + 0.052, 0.0085);
                            addAng(cands, &nC, 960, ga - 0.052, 0.0085);
                        }
                    }
                }
            }
        }
        // 6) ЗАПУСК СОЮЗНИКОВ ВО ВРАГОВ (расширенный веер для Ассасина, Варвара, Сердцестрела и Ракетчика!)
        if (!isGhost) {
            for (int a = 0; a < c.unitCount; a++) {
                if (!c.units[a].isAlly || !c.units[a].alive || a == c.activeIdx) continue;
                double ax = c.units[a].pos.x, ay = c.units[a].pos.y;
                double aToAlly = atan2(ay - actP.y, ax - actP.x);
                addAng(cands, &nC, 960, aToAlly, 0.0085);

                BOOL prioLaunch = (c.cfg.assassinCombo && (c.units[a].flags & HF_ASSASSIN)) ||
                                  (c.cfg.barbarianStack && (c.units[a].flags & HF_BARBARIAN)) ||
                                  (c.cfg.shooterStacks && (c.units[a].isOtter || c.units[a].isRocketeer)) ||
                                  (c.cfg.assassinCombo && (au->flags & HF_ASSASSIN));

                if (c.cfg.shooterStacks && c.units[a].isRocketeer) {
                    // Доп. резки по Ракетчику, чтобы зарядить его и отскочить во врага!
                    addAng(cands, &nC, 960, aToAlly + 0.06, 0.0085);
                    addAng(cands, &nC, 960, aToAlly - 0.06, 0.0085);
                    addAng(cands, &nC, 960, aToAlly + 0.12, 0.0085);
                    addAng(cands, &nC, 960, aToAlly - 0.12, 0.0085);
                }

                double hDA = c.units[c.activeIdx].radius + c.units[a].radius;
                for (int e = 0; e < c.unitCount; e++) {
                    if (!c.units[e].isEnemy || !c.units[e].alive) continue;
                    double dx = c.units[e].pos.x - ax, dy = c.units[e].pos.y - ay, d = hypot(dx, dy);
                    if (d > 10.0) {
                        double ga = atan2((ay - dy/d*hDA) - actP.y, (ax - dx/d*hDA) - actP.x);
                        addAng(cands, &nC, 960, ga, 0.0085);
                        addAng(cands, &nC, 960, ga + 0.022, 0.0085);
                        addAng(cands, &nC, 960, ga - 0.022, 0.0085);
                        if (prioLaunch) {
                            addAng(cands, &nC, 960, ga + 0.055, 0.0085);
                            addAng(cands, &nC, 960, ga - 0.055, 0.0085);
                            addAng(cands, &nC, 960, ga + 0.105, 0.0085);
                            addAng(cands, &nC, 960, ga - 0.105, 0.0085);
                        }
                    }
                }
            }
        }
        for (int k = 0; k < 120; k++) addAng(cands, &nC, 960, ((double)k * 3.0) * M_PI / 180.0, 0.0085);
        for (int k = 0; k < 120; k++) addAng(cands, &nC, 960, ((double)k * 3.0 + 1.5) * M_PI / 180.0, 0.0085);
        for (int k = 0; k < 120; k++) addAng(cands, &nC, 960, ((double)k * 3.0 + 0.75) * M_PI / 180.0, 0.0085);
        for (int k = 0; k < 120; k++) addAng(cands, &nC, 960, ((double)k * 3.0 + 2.25) * M_PI / 180.0, 0.0085);
    }

    double topS[16], topA[16];
    for (int t = 0; t < 16; t++) { topS[t] = -1e9; topA[t] = cands[0]; }
    int rawMaxDmg = -1; double rawMaxDmgAng = cands[0];

    for (int i = 0; i < nC; i++) {
        if (!isRayHero && i >= 540 && nowMs() - t0 > 1550.0) break;
        S4Eval eo = evaluateMove(&c, cands[i], 1.0, NO, NULL, &simCnt);
        insertTopPeak(topS, topA, 16, eo.score, cands[i], 0.060);
        if (eo.totalDmg > rawMaxDmg) { rawMaxDmg = eo.totalDmg; rawMaxDmgAng = cands[i]; }
    }
    if (rawMaxDmg > 0) insertTopPeak(topS, topA, 16, 1.0, rawMaxDmgAng, 0.060);

    // === ЭТАП 2: ЗУМ ПО ТОП-16 УНИКАЛЬНЫМ ПИКАМ ===
    double finA[8], finS[8];
    for (int k = 0; k < 8; k++) { finA[k] = topA[0]; finS[k] = -1e9; }
    double zStep = isRayHero ? 0.08 : 0.14;

    for (int t = 0; t < 16; t++) {
        if (topS[t] <= -1e8) continue;
        double pkA = topA[t], pkS = topS[t];
        for (int st = -7; st <= 7; st++) {
            if (st == 0 || (!isRayHero && nowMs() - t0 > 2250.0)) continue;
            double ang = topA[t] + (double)st * (zStep * M_PI / 180.0);
            S4Eval eo = evaluateMove(&c, ang, 1.0, NO, NULL, &simCnt);
            if (eo.score > pkS) { pkS = eo.score; pkA = ang; }
        }
        insertTopPeak(finS, finA, 8, pkS, pkA, 0.095);
    }

    // === ЭТАП 3: МИКРО-СТАБИЛИЗАЦИЯ + ПЕРЕМЕННАЯ СИЛА (58%/78%/100%) + MINIMAX ===
    S4FinCand pool[8]; int nPool = 0;
    const double powLevels[3] = { 1.00, 0.78, 0.58 };
    int nPow = (c.cfg.variablePower && !isRayHero) ? 3 : 1;

    for (int k = 0; k < 8; k++) {
        if (finS[k] <= -1e8) continue;
        if (k >= MAX_OPTIONS && nowMs() - t0 > 3200.0) break;

        double pAng[9], pSc[9];
        for (int m = 0; m < 9; m++) {
            double offD = (double)(m - 4) * 0.045;
            pAng[m] = finA[k] + offD * M_PI / 180.0;
            S4Eval e = evaluateMove(&c, pAng[m], 1.0, NO, NULL, &simCnt);
            pSc[m] = e.score;
        }
        double locA = finA[k], locRobust = -1e9;
        for (int ci = 1; ci <= 7; ci++) {
            if (pSc[ci] <= 0.0) continue;
            double sL2 = clampPos((ci >= 2) ? pSc[ci - 2] : pSc[0]);
            double sL1 = clampPos(pSc[ci - 1]);
            double s0  = clampPos(pSc[ci]);
            double sR1 = clampPos(pSc[ci + 1]);
            double sR2 = clampPos((ci <= 6) ? pSc[ci + 2] : pSc[8]);
            double rob = s0 * 0.50 + (sL1 + sR1) * 0.17 + (sL2 + sR2) * 0.08;
            if (rob > locRobust) { locRobust = rob; locA = pAng[ci]; }
        }
        if (locRobust <= -1e8) { locRobust = finS[k]; locA = finA[k]; }

        // Проверяем 100%, 78% и 58% силы (если включена переменная сила!)
        double bestP = 1.0;
        S4Eval bestE2 = evaluateMove(&c, locA, 1.0, c.cfg.antiReply, NULL, &simCnt);
        double bestMet = locRobust - bestE2.oppPenalty;

        for (int pi = 1; pi < nPow; pi++) {
            if (nowMs() - t0 > 3350.0) break;
            double pw = powLevels[pi];
            S4Eval ep = evaluateMove(&c, locA, pw, c.cfg.antiReply, NULL, &simCnt);
            // Мягкий удар выбираем только если он РЕАЛЬНО сильнее 100%-го (запас +35 очков против шума!)
            if (ep.netScore > bestMet + 35.0) {
                bestMet = ep.netScore;
                bestE2 = ep;
                bestP = pw;
            }
        }

        S4FinCand fc = {0};
        fc.angle         = locA;
        fc.power         = bestP;
        fc.finalMetric   = bestMet;
        fc.totalDmg      = bestE2.totalDmg;
        fc.kills         = bestE2.kills;
        fc.enemyHits     = bestE2.enemyHits;
        fc.allyComboHits = bestE2.allyComboHits;
        fc.healAmt       = bestE2.healAmt;
        fc.oppReplyDmg   = bestE2.oppReplyDmg;
        pool[nPool++] = fc;
    }

    for (int i = 0; i < nPool; i++) {
        for (int j = i + 1; j < nPool; j++) {
            if (pool[j].finalMetric > pool[i].finalMetric) {
                S4FinCand tmp = pool[i]; pool[i] = pool[j]; pool[j] = tmp;
            }
        }
    }

    int chosenIdx[MAX_OPTIONS]; int nChosen = 0;
    if (nPool > 0) chosenIdx[nChosen++] = 0;

    int bestDmgIdx = -1, bestDmgVal = (nPool > 0) ? pool[0].totalDmg : -1;
    for (int i = 1; i < nPool; i++) {
        if (pool[i].totalDmg > bestDmgVal) { bestDmgVal = pool[i].totalDmg; bestDmgIdx = i; }
    }
    if (bestDmgIdx >= 0 && nChosen < MAX_OPTIONS) chosenIdx[nChosen++] = bestDmgIdx;

    for (int i = 1; i < nPool && nChosen < MAX_OPTIONS; i++) {
        BOOL dup = NO;
        for (int j = 0; j < nChosen; j++) if (chosenIdx[j] == i) { dup = YES; break; }
        if (!dup) chosenIdx[nChosen++] = i;
    }

    double elapsed = nowMs() - t0;
    for (int k = 0; k < nChosen; k++) {
        S4FinCand *fc = &pool[chosenIdx[k]];
        S4MoveOption *opt = &plan->options[plan->optionCount];
        S4Eval recEo = evaluateMove(&c, fc->angle, fc->power, NO, opt, &simCnt);
        opt->angle         = fc->angle;
        opt->power         = fc->power;
        opt->netScore      = fc->finalMetric;
        opt->kills         = recEo.kills;
        opt->totalDmg      = recEo.totalDmg;
        opt->enemyHits     = recEo.enemyHits;
        opt->allyComboHits = recEo.allyComboHits;
        opt->healAmt       = recEo.healAmt;
        opt->oppReplyDmg   = fc->oppReplyDmg;
        memcpy(opt->killedMask, recEo.killedMask, sizeof(opt->killedMask));
        memcpy(opt->hitMask, recEo.hitMask, sizeof(opt->hitMask));
        memcpy(opt->allyComboMask, recEo.allyComboMask, sizeof(opt->allyComboMask));
        formatOptionTexts(opt, plan->optionCount + 1, c.units[c.activeIdx].key, c.activeMode, simCnt, elapsed);
        plan->optionCount++;
    }

    if (plan->optionCount == 0) {
        double bestAng = 0.0, bestM = -1e9;
        for (int e = 0; e < c.unitCount; e++) {
            if (!c.units[e].isEnemy || !c.units[e].alive) continue;
            double d = hypot(c.units[e].pos.x - actP.x, c.units[e].pos.y - actP.y);
            double m = 10000.0 / (double)(c.units[e].hp + 10) - d * 0.02;
            if (m > bestM) { bestM = m; bestAng = atan2(c.units[e].pos.y - actP.y, c.units[e].pos.x - actP.x); }
        }
        S4MoveOption *opt = &plan->options[0];
        S4Eval recEo = evaluateMove(&c, bestAng, 1.0, NO, opt, &simCnt);
        opt->angle = bestAng; opt->power = 1.0; opt->netScore = recEo.score;
        opt->kills = recEo.kills; opt->totalDmg = recEo.totalDmg; opt->enemyHits = recEo.enemyHits;
        opt->allyComboHits = recEo.allyComboHits; opt->healAmt = recEo.healAmt; opt->oppReplyDmg = 0;
        memcpy(opt->killedMask, recEo.killedMask, sizeof(opt->killedMask));
        memcpy(opt->hitMask, recEo.hitMask, sizeof(opt->hitMask));
        memcpy(opt->allyComboMask, recEo.allyComboMask, sizeof(opt->allyComboMask));
        formatOptionTexts(opt, 1, c.units[c.activeIdx].key, c.activeMode, simCnt, nowMs() - t0);
        plan->optionCount = 1;
    }

    if (c.reusableCloneID >= 0 && c.m_worldSceneRemove) {
        void *rem[1] = { &c.reusableCloneID };
        callCached(c.m_worldSceneRemove, wld, rem, NULL);
    }
    if (c.reusableClone && c.m_sceneDestroy) callCached(c.m_sceneDestroy, c.reusableClone, NULL, NULL);
    if (ghostTemplateScene && c.m_sceneDestroy) callCached(c.m_sceneDestroy, ghostTemplateScene, NULL, NULL);
    free(c.posX); free(c.posY);

    plan->ok              = YES;
    plan->turnID          = turnID;
    plan->ownerIdx        = ownerIdx;
    plan->activeUnitIndex = actUid;
    plan->activeIdx       = c.activeIdx;
    plan->unitCount       = c.unitCount;
    plan->simCount        = simCnt;
    plan->activeMode      = c.activeMode;
    plan->elapsedMs       = nowMs() - t0;
    memcpy(plan->units, c.units, sizeof(plan->units));
}

// ================= ЭМУЛЯЦИЯ СВАЙПА (С ПЕРЕМЕННОЙ СИЛОЙ), МЕНЮ НАСТРОЕК И ВЫБОР 1..4 =================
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
@property (nonatomic, strong) UIButton *goBtn, *lineBtn, *autoBtn, *cfgBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, strong) UIView *optPanel, *cfgPanel;
@property (nonatomic, strong) NSMutableArray<UIButton *> *optBtns, *cfgBtns;
@property (nonatomic, weak) UIWindow *gameWindow; @property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL busy, autoPlay;
@property (nonatomic, assign) int16_t curAutoTurnID;
@property (nonatomic, assign) int turnAttempts, selectedOpt;
@property (nonatomic, assign) NSTimeInterval turnSeenTime, lastAttemptTime;
@property (nonatomic, assign) S4MovePlan *cachedPlan;
@end

static IMP gOrigSendEvent = NULL;
@implementation S4GodBot
+ (instancetype)shared { static S4GodBot *s = nil; static dispatch_once_t o; dispatch_once(&o, ^{ s = [S4GodBot new]; }); return s; }
- (instancetype)init {
    if (self = [super init]) {
        _autoPlay = NO; _curAutoTurnID = -999; _turnAttempts = 0; _selectedOpt = 0;
        _cachedPlan = calloc(1, sizeof(S4MovePlan));
        _optBtns = [NSMutableArray array];
        _cfgBtns = [NSMutableArray array];
        [self loadConfig];
    }
    return self;
}

- (void)loadConfig {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    for (int i = 0; i < NUM_CFG_TOGGLES; i++) {
        NSString *k = [NSString stringWithUTF8String:kCfgKeys[i]];
        BOOL *fp = cfgFieldPtr(&gCfg, i);
        if (fp) *fp = ([ud objectForKey:k] != nil) ? [ud boolForKey:k] : YES;
    }
}

- (void)saveConfig {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    for (int i = 0; i < NUM_CFG_TOGGLES; i++) {
        NSString *k = [NSString stringWithUTF8String:kCfgKeys[i]];
        BOOL *fp = cfgFieldPtr(&gCfg, i);
        if (fp) [ud setBool:*fp forKey:k];
    }
}

- (UIButton *)mkBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s bg:(UIColor *)c {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem]; b.frame = f;
    [b setTitle:t forState:UIControlStateNormal]; [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.0]; b.backgroundColor = c; b.layer.cornerRadius = 15;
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
    self.goBtn   = [self mkBtn:@"ХОД"  frame:CGRectMake(w-214, 52, 48, 30) sel:@selector(onTapGo)           bg:[UIColor colorWithRed:0.10 green:0.72 blue:0.28 alpha:0.95]];
    self.lineBtn = [self mkBtn:@"ЛИН"  frame:CGRectMake(w-162, 52, 44, 30) sel:@selector(onTapLine)         bg:[UIColor colorWithRed:0.15 green:0.48 blue:0.88 alpha:0.95]];
    self.autoBtn = [self mkBtn:@"АВТО" frame:CGRectMake(w-114, 52, 50, 30) sel:@selector(toggleAutoPlay)    bg:[UIColor colorWithWhite:0.18 alpha:0.92]];
    self.cfgBtn  = [self mkBtn:@"НАСТ" frame:CGRectMake(w-60,  52, 52, 30) sel:@selector(toggleSettings)    bg:[UIColor colorWithRed:0.32 green:0.26 blue:0.56 alpha:0.94]];
    [self.overlay addSubview:self.goBtn];
    [self.overlay addSubview:self.lineBtn];
    [self.overlay addSubview:self.autoBtn];
    [self.overlay addSubview:self.cfgBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w-314, 86, 306, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.0 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter; self.statusLbl.layer.cornerRadius = 6; self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"GOD-AI v14 (МЕНЮ ГЕРОЕВ + СИЛА)";
    [self.overlay addSubview:self.statusLbl];

    // Панель выбора из 4 ходов (после нажатия ЛИН)
    CGFloat pW = 226.0;
    self.optPanel = [[UIView alloc] initWithFrame:CGRectMake(w - pW - 10, 110, pW, 146)];
    self.optPanel.backgroundColor = [UIColor clearColor];
    self.optPanel.hidden = YES;
    [self.overlay addSubview:self.optPanel];

    for (int i = 0; i < MAX_OPTIONS; i++) {
        UIButton *ob = [UIButton buttonWithType:UIButtonTypeSystem];
        ob.frame = CGRectMake(0, i * 30, pW, 26);
        ob.tag = i;
        ob.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        ob.contentEdgeInsets = UIEdgeInsetsMake(0, 9, 0, 8);
        ob.titleLabel.font = [UIFont monospacedSystemFontOfSize:10.3 weight:UIFontWeightBold];
        ob.titleLabel.adjustsFontSizeToFitWidth = YES;
        ob.titleLabel.minimumScaleFactor = 0.78;
        [ob setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        ob.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.86];
        ob.layer.cornerRadius = 8;
        ob.layer.borderWidth = 1.2;
        ob.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:0.7].CGColor;
        [ob addTarget:self action:@selector(onTapOption:) forControlEvents:UIControlEventTouchUpInside];
        [self.optPanel addSubview:ob];
        [self.optBtns addObject:ob];
    }

    UIButton *hideBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    hideBtn.frame = CGRectMake(pW - 76, MAX_OPTIONS * 30, 76, 22);
    [hideBtn setTitle:@"Скрыть ✕" forState:UIControlStateNormal];
    [hideBtn setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
    hideBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
    hideBtn.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.82];
    hideBtn.layer.cornerRadius = 7;
    [hideBtn addTarget:self action:@selector(hideOptionsAndLines) forControlEvents:UIControlEventTouchUpInside];
    [self.optPanel addSubview:hideBtn];

    // Панель настроек героев и функций ИИ (открывается по кнопке НАСТ)
    CGFloat cW = 278.0;
    CGFloat cH = 34 + NUM_CFG_TOGGLES * 29 + 36;
    self.cfgPanel = [[UIView alloc] initWithFrame:CGRectMake(w - cW - 8, 110, cW, cH)];
    self.cfgPanel.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.11 alpha:0.95];
    self.cfgPanel.layer.cornerRadius = 12;
    self.cfgPanel.layer.borderWidth = 1.4;
    self.cfgPanel.layer.borderColor = [UIColor colorWithRed:0.42 green:0.36 blue:0.78 alpha:0.88].CGColor;
    self.cfgPanel.hidden = YES;
    [self.overlay addSubview:self.cfgPanel];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(10, 6, cW - 20, 22)];
    hdr.text = @"ФУНКЦИИ ГЕРОЕВ И ИИ (ВКЛ/ВЫКЛ)";
    hdr.textColor = [UIColor colorWithRed:0.75 green:0.82 blue:1.0 alpha:1.0];
    hdr.font = [UIFont boldSystemFontOfSize:10.5];
    hdr.textAlignment = NSTextAlignmentCenter;
    [self.cfgPanel addSubview:hdr];

    for (int i = 0; i < NUM_CFG_TOGGLES; i++) {
        UIButton *tb = [UIButton buttonWithType:UIButtonTypeSystem];
        tb.frame = CGRectMake(8, 32 + i * 29, cW - 16, 25);
        tb.tag = i;
        tb.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        tb.contentEdgeInsets = UIEdgeInsetsMake(0, 9, 0, 8);
        tb.titleLabel.font = [UIFont monospacedSystemFontOfSize:10.3 weight:UIFontWeightSemibold];
        tb.titleLabel.adjustsFontSizeToFitWidth = YES;
        tb.titleLabel.minimumScaleFactor = 0.80;
        tb.layer.cornerRadius = 7;
        tb.layer.borderWidth = 1.0;
        [tb addTarget:self action:@selector(onTapConfigToggle:) forControlEvents:UIControlEventTouchUpInside];
        [self.cfgPanel addSubview:tb];
        [self.cfgBtns addObject:tb];
    }

    CGFloat by = 32 + NUM_CFG_TOGGLES * 29 + 5;
    UIButton *allOn = [self mkBtn:@"Все ВКЛ"     frame:CGRectMake(8,   by, 80, 25) sel:@selector(onPresetAllOn)   bg:[UIColor colorWithRed:0.12 green:0.54 blue:0.26 alpha:0.95]];
    UIButton *dmgOn = [self mkBtn:@"Чист. Урон"  frame:CGRectMake(94,  by, 90, 25) sel:@selector(onPresetRawDmg)  bg:[UIColor colorWithRed:0.74 green:0.30 blue:0.12 alpha:0.95]];
    UIButton *doneB = [self mkBtn:@"Готово ✕"    frame:CGRectMake(190, by, 80, 25) sel:@selector(toggleSettings)  bg:[UIColor colorWithWhite:0.22 alpha:0.95]];
    allOn.layer.cornerRadius = 7; dmgOn.layer.cornerRadius = 7; doneB.layer.cornerRadius = 7;
    allOn.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
    dmgOn.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
    doneB.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
    [self.cfgPanel addSubview:allOn];
    [self.cfgPanel addSubview:dmgOn];
    [self.cfgPanel addSubview:doneB];
    [self refreshConfigUI];

    [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:YES block:^(NSTimer *t) { [self autoPlayTick]; }];
}

- (void)refreshConfigUI {
    for (int i = 0; i < NUM_CFG_TOGGLES; i++) {
        UIButton *b = self.cfgBtns[i];
        BOOL *fp = cfgFieldPtr(&gCfg, i);
        BOOL on = fp ? *fp : YES;
        NSString *ttl = [NSString stringWithFormat:@"%@  %s", on ? @"● ВКЛ |" : @"○ ВЫКЛ|", kCfgTitles[i]];
        [b setTitle:ttl forState:UIControlStateNormal];
        if (on) {
            [b setTitleColor:[UIColor colorWithRed:0.86 green:1.0 blue:0.88 alpha:1.0] forState:UIControlStateNormal];
            b.backgroundColor = [UIColor colorWithRed:0.08 green:0.32 blue:0.16 alpha:0.90];
            b.layer.borderColor = [UIColor colorWithRed:0.22 green:0.85 blue:0.38 alpha:0.75].CGColor;
        } else {
            [b setTitleColor:[UIColor colorWithWhite:0.72 alpha:1.0] forState:UIControlStateNormal];
            b.backgroundColor = [UIColor colorWithRed:0.22 green:0.10 blue:0.12 alpha:0.85];
            b.layer.borderColor = [UIColor colorWithRed:0.65 green:0.22 blue:0.25 alpha:0.60].CGColor;
        }
    }
}

- (void)toggleSettings {
    BOOL show = self.cfgPanel.hidden;
    self.cfgPanel.hidden = !show;
    if (show) {
        self.optPanel.hidden = YES;
        [self refreshConfigUI];
        self.cfgBtn.backgroundColor = [UIColor colorWithRed:0.52 green:0.34 blue:0.92 alpha:0.98];
    } else {
        self.cfgBtn.backgroundColor = [UIColor colorWithRed:0.32 green:0.26 blue:0.56 alpha:0.94];
    }
}

- (void)onTapConfigToggle:(UIButton *)sender {
    int idx = (int)sender.tag;
    BOOL *fp = cfgFieldPtr(&gCfg, idx);
    if (!fp) return;
    *fp = !(*fp);
    [self saveConfig];
    [self refreshConfigUI];
    self.statusLbl.text = [NSString stringWithFormat:@"%s: %@", kCfgTitles[idx], (*fp ? @"ВКЛ" : @"ВЫКЛ")];
}

- (void)onPresetAllOn {
    for (int i = 0; i < NUM_CFG_TOGGLES; i++) { BOOL *fp = cfgFieldPtr(&gCfg, i); if (fp) *fp = YES; }
    [self saveConfig]; [self refreshConfigUI];
    self.statusLbl.text = @"Пресет: ВСЕ ФУНКЦИИ ВКЛ";
}

- (void)onPresetRawDmg {
    for (int i = 0; i < NUM_CFG_TOGGLES; i++) { BOOL *fp = cfgFieldPtr(&gCfg, i); if (fp) *fp = YES; }
    gCfg.smartAbilities = NO;
    gCfg.antiReply      = NO;
    [self saveConfig]; [self refreshConfigUI];
    self.statusLbl.text = @"Пресет: МАКС ЧИСТЫЙ УРОН (без сейва)";
}

- (void)clearLines {
    self.pathLayer.path = NULL; self.allyPathLayer.path = NULL; self.enemyPathLayer.path = NULL;
    self.dotLayer.path = NULL; self.killLayer.path = NULL; self.allyLayer.path = NULL;
}

- (void)hideOptionsAndLines {
    self.optPanel.hidden = YES;
    [self clearLines];
}

- (void)refreshOptionButtons {
    S4MovePlan *p = self.cachedPlan;
    if (!p || !p->ok || p->optionCount <= 0) { self.optPanel.hidden = YES; return; }
    for (int i = 0; i < MAX_OPTIONS; i++) {
        UIButton *b = self.optBtns[i];
        if (i < p->optionCount) {
            b.hidden = NO;
            BOOL sel = (i == self.selectedOpt);
            NSString *txt = [NSString stringWithUTF8String:p->options[i].btnText];
            [b setTitle:(sel ? [txt stringByAppendingString:@" ▶"] : txt) forState:UIControlStateNormal];
            b.backgroundColor = sel
                ? [UIColor colorWithRed:0.08 green:0.46 blue:0.22 alpha:0.94]
                : [UIColor colorWithWhite:0.07 alpha:0.86];
            b.layer.borderWidth = sel ? 1.8 : 1.0;
            b.layer.borderColor = sel
                ? [UIColor colorWithRed:0.25 green:1.0 blue:0.45 alpha:0.98].CGColor
                : [UIColor colorWithWhite:0.35 alpha:0.65].CGColor;
        } else {
            b.hidden = YES;
        }
    }
    self.optPanel.hidden = NO;
}

- (void)showSelectedOption {
    S4MovePlan *p = self.cachedPlan;
    if (!p || !p->ok || self.selectedOpt < 0 || self.selectedOpt >= p->optionCount) return;
    S4MoveOption *opt = &p->options[self.selectedOpt];
    self.statusLbl.text = [NSString stringWithUTF8String:opt->statusText];
    S4Proj pr = buildProj(p->ownerIdx, self.overlay.bounds.size);
    [self drawPlan:p option:opt proj:pr];
    [self refreshOptionButtons];
}

- (void)onTapOption:(UIButton *)sender {
    if (self.busy) return;
    S4MovePlan *p = self.cachedPlan;
    if (!p || !p->ok) return;
    int idx = (int)sender.tag;
    if (idx < 0 || idx >= p->optionCount) return;

    if (idx == self.selectedOpt) {
        self.busy = YES;
        self.optPanel.hidden = YES;
        S4Proj pr = buildProj(p->ownerIdx, self.overlay.bounds.size);
        [self doSwipeAngle:p->options[idx].angle power:p->options[idx].power ownerIdx:p->ownerIdx proj:pr];
    } else {
        self.selectedOpt = idx;
        [self showSelectedOption];
    }
}

- (void)toggleAutoPlay {
    self.autoPlay = !self.autoPlay;
    self.curAutoTurnID = -999;
    self.turnAttempts = 0;
    self.autoBtn.backgroundColor = self.autoPlay
        ? [UIColor colorWithRed:0.90 green:0.28 blue:0.10 alpha:0.96]
        : [UIColor colorWithWhite:0.18 alpha:0.92];
    [self.autoBtn setTitle:(self.autoPlay ? @"АВТО●" : @"АВТО") forState:UIControlStateNormal];
    self.statusLbl.text = self.autoPlay ? @"АВТО-БОЙ ВКЛ: жду свой ход..." : @"АВТО-БОЙ ВЫКЛ";
}

- (void)recordTouch:(UIEvent *)ev window:(UIWindow *)win {
    if (!self.overlay) return;
    for (UITouch *t in [ev touchesForWindow:win]) {
        if (t.phase == UITouchPhaseBegan && t.view && ![t.view isDescendantOfView:self.overlay]) {
            self.gameWindow = win; self.gameView = t.view; break;
        }
    }
}

- (UIView *)findGameTargetView {
    if (self.gameView && self.gameView.window == self.gameWindow && ![self.gameView isDescendantOfView:self.overlay]) {
        return self.gameView;
    }
    UIView *bestNamed = nil, *bestLarge = nil;
    CGFloat bestArea = 0;
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    if (self.gameWindow) [stack addObject:self.gameWindow];
    while (stack.count > 0) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if (v == self.overlay || [v isDescendantOfView:self.overlay] || v.hidden || v.alpha < 0.01) continue;
        NSString *cn = NSStringFromClass([v class]);
        if ([cn containsString:@"Unity"] || [cn containsString:@"MTKView"] || [cn containsString:@"EAGL"]) {
            bestNamed = v; break;
        }
        if (v != self.gameWindow) {
            CGFloat area = v.bounds.size.width * v.bounds.size.height;
            if (area > bestArea && v.userInteractionEnabled) { bestArea = area; bestLarge = v; }
        }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
    return bestNamed ?: bestLarge ?: self.gameWindow.rootViewController.view;
}

- (BOOL)isCachedPlanStillCurrent {
    S4MovePlan *p = self.cachedPlan;
    if (!p || !p->ok || p->optionCount <= 0 || self.optPanel.hidden) return NO;
    if (!initIL2API()) return NO;
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng) return NO;
    int16_t tid = callI16(eng, "get_TurnID");
    void *uOn = callM(eng, "get_UnitOnTurn", 0, NULL, NULL);
    int16_t actUid = uOn ? callI16(uOn, "get_UnitIndex") : -1;
    return (tid == p->turnID && actUid == p->activeUnitIndex);
}

- (void)autoPlayTick {
    if (!self.autoPlay || self.busy || !initIL2API()) return;
    void *eng = callCached(gApi.m_getEngine, NULL, NULL, NULL);
    if (!eng || callBool(eng, "get_IsFinished")) {
        self.curAutoTurnID = -999; self.turnAttempts = 0; return;
    }
    if (!callBool(eng, "get_IsOwnerOnTurn")) {
        self.curAutoTurnID = -999; self.turnAttempts = 0; return;
    }
    int16_t tid = callI16(eng, "get_TurnID");
    NSTimeInterval now = CACurrentMediaTime();

    if (tid != self.curAutoTurnID) {
        self.curAutoTurnID = tid;
        self.turnSeenTime = now;
        self.lastAttemptTime = 0;
        self.turnAttempts = 0;
        self.statusLbl.text = @"АВТО: жду конец анимации...";
        return;
    }
    if (self.turnAttempts == 0) {
        if (now - self.turnSeenTime < 2.2) return;
    } else {
        if (self.turnAttempts >= 8 || (now - self.lastAttemptTime < 2.5)) return;
    }
    self.turnAttempts++;
    self.lastAttemptTime = now;
    [self runComputeAndSwipe:YES];
}

- (void)onTapGo {
    if (self.busy) return;
    self.cfgPanel.hidden = YES;
    self.cfgBtn.backgroundColor = [UIColor colorWithRed:0.32 green:0.26 blue:0.56 alpha:0.94];
    if ([self isCachedPlanStillCurrent] && self.selectedOpt >= 0 && self.selectedOpt < self.cachedPlan->optionCount) {
        self.busy = YES;
        self.optPanel.hidden = YES;
        S4MovePlan *p = self.cachedPlan;
        S4Proj pr = buildProj(p->ownerIdx, self.overlay.bounds.size);
        [self doSwipeAngle:p->options[self.selectedOpt].angle power:p->options[self.selectedOpt].power ownerIdx:p->ownerIdx proj:pr];
        return;
    }
    [self runComputeAndSwipe:YES];
}

- (void)onTapLine {
    if (self.busy) return;
    self.cfgPanel.hidden = YES;
    self.cfgBtn.backgroundColor = [UIColor colorWithRed:0.32 green:0.26 blue:0.56 alpha:0.94];
    [self runComputeAndSwipe:NO];
}

- (void)runComputeAndSwipe:(BOOL)doSwipe {
    if (self.busy || !self.gameWindow) return;
    self.busy = YES;
    self.optPanel.hidden = YES;
    self.cfgPanel.hidden = YES;
    self.statusLbl.text = doSwipe ? @"GOD-AI v14: ищу макс. урон..." : @"GOD-AI v14: ищу 4 варианта...";
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            computeSmartPlan(self.cachedPlan);
            S4MovePlan *p = self.cachedPlan;
            if (!p->ok || p->optionCount <= 0) {
                self.statusLbl.text = [NSString stringWithUTF8String:p->errStatus];
                self.busy = NO;
                return;
            }
            self.selectedOpt = 0;
            S4Proj pr = buildProj(p->ownerIdx, self.overlay.bounds.size);
            self.statusLbl.text = [NSString stringWithUTF8String:p->options[0].statusText];
            [self drawPlan:p option:&p->options[0] proj:pr];

            if (doSwipe) {
                [self doSwipeAngle:p->options[0].angle power:p->options[0].power ownerIdx:p->ownerIdx proj:pr];
            } else {
                [self refreshOptionButtons];
                self.busy = NO;
            }
        } @catch (NSException *ex) {
            self.statusLbl.text = @"Ошибка расчёта";
            self.busy = NO;
        }
    });
}

- (void)drawPlan:(const S4MovePlan *)p option:(const S4MoveOption *)opt proj:(S4Proj)pr {
    [self clearLines];
    UIBezierPath *bp=[UIBezierPath bezierPath], *abp=[UIBezierPath bezierPath], *ebp=[UIBezierPath bezierPath];
    UIBezierPath *dp=[UIBezierPath bezierPath], *kp=[UIBezierPath bezierPath], *ap=[UIBezierPath bezierPath];
    for (int i = 0; i < opt->pathLen; i++) {
        CGPoint pt = physToScreen(pr, opt->path[i]);
        if (i == 0) { [bp moveToPoint:pt]; [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x-5,pt.y-5,10,10)]]; }
        else [bp addLineToPoint:pt];
        if (i == opt->pathLen - 1) [dp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pt.x-6,pt.y-6,12,12)]];
    }
    for (int s = 0; s < opt->allyPathCount; s++) for (int i = 0; i < opt->allyPathLens[s]; i++) { CGPoint pt = physToScreen(pr, opt->allyPaths[s][i]); if (i==0) [abp moveToPoint:pt]; else [abp addLineToPoint:pt]; }
    for (int s = 0; s < opt->enemyPathCount; s++) for (int i = 0; i < opt->enemyPathLens[s]; i++) { CGPoint pt = physToScreen(pr, opt->enemyPaths[s][i]); if (i==0) [ebp moveToPoint:pt]; else [ebp addLineToPoint:pt]; }
    for (int i = 0; i < p->unitCount; i++) {
        if (!p->units[i].alive) continue;
        if (p->units[i].isEnemy && (opt->hitMask[i] || opt->killedMask[i])) {
            CGPoint ep = physToScreen(pr, p->units[i].pos); CGFloat rad = opt->killedMask[i] ? 22.0 : 16.0;
            [kp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(ep.x-rad, ep.y-rad, rad*2, rad*2)]];
            if (opt->killedMask[i]) { [kp moveToPoint:CGPointMake(ep.x-9,ep.y-9)]; [kp addLineToPoint:CGPointMake(ep.x+9,ep.y+9)]; [kp moveToPoint:CGPointMake(ep.x+9,ep.y-9)]; [kp addLineToPoint:CGPointMake(ep.x-9,ep.y+9)]; }
        } else if (p->units[i].isAlly && opt->allyComboMask[i]) {
            CGPoint pp = physToScreen(pr, p->units[i].pos);
            [ap appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(pp.x-19, pp.y-19, 38, 38)]];
        }
    }
    self.pathLayer.path = bp.CGPath; self.allyPathLayer.path = abp.CGPath; self.enemyPathLayer.path = ebp.CGPath;
    self.dotLayer.path = dp.CGPath; self.killLayer.path = kp.CGPath; self.allyLayer.path = ap.CGPath;
}

- (void)doSwipeAngle:(double)angle power:(double)power ownerIdx:(int16_t)ownerIdx proj:(S4Proj)pr {
    UIView *tv = [self findGameTargetView];
    if (!tv) { self.busy = NO; return; }
    if (power < 0.50) power = 0.50; else if (power > 1.0) power = 1.0;
    double pullPhys = (power >= 0.99) ? 950.0 : (880.0 * power);

    S4Vec2Int w0 = {0, 0}, w1 = { (int32_t)llround(-cos(angle)*pullPhys), (int32_t)llround(-sin(angle)*pullPhys) };
    CGPoint sp = physToScreen(pr, w0), ep = physToScreen(pr, w1);
    CGRect b = self.gameWindow.bounds;
    double vx = ep.x - sp.x, vy = ep.y - sp.y, vl = hypot(vx, vy);
    double minPx = (power >= 0.99) ? 55.0 : 44.0;
    if (vl < minPx) {
        double fl = (ownerIdx == 1) ? -1.0 : 1.0;
        double targetPx = 130.0 * power; if (targetPx < 48.0) targetPx = 48.0;
        vx = -cos(angle) * fl * targetPx;
        vy =  sin(angle) * fl * targetPx;
        sp = CGPointMake(b.size.width * 0.5, b.size.height * 0.5);
    }
    double sx = 1.0, sy = 1.0;
    if (sp.x + vx < 20.0 && vx < -1e-6) sx = (20.0 - sp.x) / vx;
    if (sp.x + vx > b.size.width - 20.0 && vx > 1e-6) sx = (b.size.width - 20.0 - sp.x) / vx;
    if (sp.y + vy < 120.0 && vy < -1e-6) sy = (120.0 - sp.y) / vy;
    if (sp.y + vy > b.size.height - 160.0 && vy > 1e-6) sy = (b.size.height - 160.0 - sp.y) / vy;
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
