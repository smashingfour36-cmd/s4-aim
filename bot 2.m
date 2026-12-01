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

// ================= ПОЛНАЯ БАЗА СПОСОБНОСТЕЙ ВСЕХ 75+ ГЕРОЕВ =================
#define MAX_UNITS 28
#define MAX_TICKS 260
#define MAX_PATH_PTS 96

enum {
    HF_BARBARIAN     = 1u << 0,   // Стак урона за каждый удар
    HF_GOBLIN        = 1u << 1,   // Стак урона за каждый отскок от стен
    HF_WALL_BONUS    = 1u << 2,   // Бонус/выстрел от стены (DragonKid, Guardian, Echo)
    HF_BERSERKER     = 1u << 3,   // Ярость при <50% ХП (уже в get_Damage)
    HF_ASSASSIN      = 1u << 4,   // ~2.4x урона на ЧУЖОМ ходу (когда его толкают или врага в него!)
    HF_TREANT        = 1u << 5,   // +65% урона активному союзнику при касании
    HF_GIANT_AOE     = 1u << 6,   // AoE в конце хода (Giant, Klausy)
    HF_GOLEM_BOULDER = 1u << 7,   // Golem: камень в ближайшего врага в конце хода
    HF_SPLASH_FLAT   = 1u << 8,   // Сплеш урона вокруг цели (Orc, Bomber, Rocketeer, FireGoblin, Catfolk, Otter, Farmer, Scarecrow, Spike, Dragon, Dude)
    HF_WIZARD_PCT    = 1u << 9,   // Wizard: 20% текущего ХП сплеш по области!
    HF_ARCHER_ARROWS = 1u << 10,  // Archer / Huntress: 3 стрелы веером за целью
    HF_POISON_DOT    = 1u << 11,  // Яд / поджог / проклятие (Zombie, Witch, BloodMonk, Slime, Mummy)
    HF_ARSONIST      = 1u << 12,  // Blaze/Arsonist: поджог + взрыв при столкновении врага с другими
    HF_DEF_DOWN      = 1u << 13,  // Sorceress / AnglerFish: уязвимость цели (+урон по ней от ВСЕХ последующих ударов)
    HF_STRIKER_STACK = 1u << 14,  // Stalker/Striker: стакающаяся уязвимость на этот ход
    HF_ATK_DOWN      = 1u << 15,  // Shaman / SnowQueen / Glacyo: срез урона / замедление врага
    HF_ALLY_HEAL     = 1u << 16,  // Paladin / Priest / FrogMystic: исцеление раненых союзников
    HF_ALLY_BUFF     = 1u << 17,  // Enchantress / Banshee / Warlord / Blacksmith / Archon / Avenger / Artisan
    HF_GENIE_PCT     = 1u << 18,  // Genie: 20% от макс ХП врага!
    HF_NAGA_ENCH     = 1u << 19,  // Naga: +70% урона по зачарованным врагам
    HF_FROSTFOX      = 1u << 20,  // FrostFox: снятие чар с врага + самоотхил
    HF_VAMPIRE       = 1u << 21,  // Vampire / Bloodbite: самоотхил при ударе
    HF_YETI_RAMP     = 1u << 22,  // Yeti: буст урона со 2-го удара
    HF_FIRST_STRIKE  = 1u << 23,  // Samurai (+65% на 1-м ударе), Jaguar (+60% по следующему врагу), Dionel
    HF_MICE_MARKS    = 1u << 24,  // MiceBandits (до 3 меток, взрыв в конце хода!), UnchainedMage (мины)
    HF_THUNDER_CHAIN = 1u << 25,  // ThunderOni: цепная молния в соседнего врага
    HF_KNIGHT_SHIELD = 1u << 26,  // Knight: 1-й удар по нему за ход режется на 50%
    HF_REVIVER       = 1u << 27,  // Skeleton / Phoenix (перерождение)
    HF_DEATH_BOMB    = 1u << 28,  // Bomber / Robot / Dynamite (взрыв после смерти)
    HF_GO_THROUGH    = 1u << 29,  // Wraith: пролёт насквозь
    HF_KONG_HEAL_AOE = 1u << 30,  // Kong: AoE взрыв при получении исцеления
    HF_MULTI_DMG     = 1u << 31   // MonkeyKing, Kage, Werewolf, Griffin, Owl, Viking, BambooSoldier, Cultist, Rocketeer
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
    if (keyHas(k, "giant") || keyHas(k, "klausy")) f |= HF_GIANT_AOE;
    if (keyHas(k, "golem"))     f |= HF_GOLEM_BOULDER;
    if (keyHas(k, "wizard"))    f |= HF_WIZARD_PCT;
    if (keyHas(k, "orc") || keyHas(k, "dragon") || keyHas(k, "rocketeer") ||
        keyHas(k, "bomber") || keyHas(k, "firegoblin") || keyHas(k, "catfolk") || keyHas(k, "otter") ||
        keyHas(k, "scarecrow") || keyHas(k, "farmer") || keyHas(k, "spike") || keyHas(k, "dude")) f |= HF_SPLASH_FLAT;
    if (keyHas(k, "archer") || keyHas(k, "huntress") || keyHas(k, "laser")) f |= HF_ARCHER_ARROWS;
    if (keyHas(k, "zombie") || keyHas(k, "witch") || keyHas(k, "bloodmonk") ||
        keyHas(k, "slime") || keyHas(k, "mummy")) f |= HF_POISON_DOT;
    if (keyHas(k, "arsonist")) f |= HF_ARSONIST;
    if (keyHas(k, "sorceress") || keyHas(k, "anglerfish")) f |= HF_DEF_DOWN;
    if (keyHas(k, "stalker")) f |= HF_STRIKER_STACK;
    if (keyHas(k, "shaman") || keyHas(k, "snowqueen") || keyHas(k, "glacyo")) f |= HF_ATK_DOWN;
    if (keyHas(k, "priest") || keyHas(k, "paladin") || keyHas(k, "frog")) f |= HF_ALLY_HEAL;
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
    if (keyHas(k, "monkeyking") || keyHas(k, "kage") || keyHas(k, "werewolf") ||
        keyHas(k, "owl") || keyHas(k, "griffin") || keyHas(k, "cultist") ||
        keyHas(k, "bamboosoldier") || keyHas(k, "viking") || keyHas(k, "rocketeer")) f |= HF_MULTI_DMG;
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
    char status[168];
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

// ================= НАТИВНЫЙ СИМУЛЯТОР v6 (NEWTON-3RD-LAW ZERO-PHANTOM) =================
typedef struct {
    void *engine;
    void *world;
    void *origScene;
    void *reusableClone;
    int32_t reusableCloneID;
    BOOL canReuseClone;
    BOOL fastListVerified;
    BOOL useFastList;

    void *activeRawUnit;
    int activeIdx;
    int activeActorID;
    int unitCount;
    int totalAliveEnemies;
    S4UnitInfo units[MAX_UNITS];

    double arenaHalfW;
    double arenaHalfH;

    void *m_transformForce;
    void *m_worldSceneAdd;
    void *m_worldSceneRemove;
    void *m_worldRunSim;
    void *m_sceneClone;
    void *m_sceneUpdateClone;
    void *m_sceneDestroy;
    void *m_sceneGetActor;
    void *m_sceneClearEvents;
    void *m_ballGetPos;

    void *shotData;
    void *shotDir;
    void *shotSpin;

    int32_t *posX;
    int32_t *posY;
} S4SimCtx;

static inline int findUnitByActorID(const S4SimCtx *ctx, int32_t aid) {
    for (int i = 0; i < ctx->unitCount; i++) {
        if (ctx->units[i].actorID == aid) return i;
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

static int readIntList(S4SimCtx *ctx, void *listObj, int32_t *dst, int maxN) {
    if (!listObj) return 0;
    if (ctx->fastListVerified && ctx->useFastList) {
        int32_t sz = *(int32_t *)((uint8_t *)listObj + 0x18);
        void *arr  = *(void **)((uint8_t *)listObj + 0x10);
        if (arr && sz > 0) {
            uint64_t cap = *(uint64_t *)((uint8_t *)arr + 0x18);
            if ((uint64_t)sz <= cap) {
                int n = (sz < maxN) ? sz : maxN;
                memcpy(dst, (uint8_t *)arr + 0x20, (size_t)n * sizeof(int32_t));
                return n;
            }
        }
        return 0;
    }
    void *cls = gApi.obj_get_class(listObj);
    void *mCnt = cls ? gApi.cls_get_method(cls, "get_Count", 0) : NULL;
    void *mItm = cls ? gApi.cls_get_method(cls, "get_Item", 1) : NULL;
    if (!mCnt || !mItm) return 0;
    BOOL ok = NO;
    void *rc = callCached(mCnt, listObj, NULL, &ok);
    int32_t sz = (ok && rc) ? *(int32_t *)gApi.unbox(rc) : 0;
    if (sz <= 0) return 0;
    int n = (sz < maxN) ? sz : maxN;
    for (int i = 0; i < n; i++) {
        int32_t idx = i; void *a[1] = { &idx };
        void *r = callCached(mItm, listObj, a, &ok);
        dst[i] = (ok && r) ? *(int32_t *)gApi.unbox(r) : 0;
    }
    if (!ctx->fastListVerified) {
        ctx->fastListVerified = YES;
        int32_t rawSz = *(int32_t *)((uint8_t *)listObj + 0x18);
        void *arr     = *(void **)((uint8_t *)listObj + 0x10);
        if (arr && rawSz == sz && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)sz) {
            int32_t *rawElems = (int32_t *)((uint8_t *)arr + 0x20);
            if (rawElems[0] == dst[0] && rawElems[n - 1] == dst[n - 1]) {
                ctx->useFastList = YES;
            }
        }
    }
    return n;
}

static inline double sweptMinDistSq(double ax0, double ay0, double ax1, double ay1,
                                    double bx0, double by0, double bx1, double by1) {
    double px = ax0 - bx0;
    double py = ay0 - by0;
    double vx = (ax1 - ax0) - (bx1 - bx0);
    double vy = (ay1 - ay0) - (by1 - by0);
    double vv = vx * vx + vy * vy;
    double s = 0.0;
    if (vv > 1e-6) {
        s = -(px * vx + py * vy) / vv;
        if (s < 0.0) s = 0.0;
        else if (s > 1.0) s = 1.0;
    }
    double dx = px + s * vx;
    double dy = py + s * vy;
    return dx * dx + dy * dy;
}

static inline BOOL rayHitsCircle(double ox, double oy, double dx, double dy,
                                 double cx, double cy, double r, double maxDist) {
    double fx = cx - ox, fy = cy - oy;
    double proj = fx * dx + fy * dy;
    if (proj < 0.0 || proj > maxDist) return NO;
    double perpSq = (fx * fx + fy * fy) - proj * proj;
    return perpSq <= r * r;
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

static void hardenBumpersInClone(const S4SimCtx *ctx, void *cloned) {
    if (!cloned || !ctx->m_sceneGetActor) return;
    for (int i = 0; i < ctx->unitCount; i++) {
        if (ctx->units[i].isShared && ctx->units[i].sharedKind == SHARED_BUMPER &&
            ctx->units[i].actorID >= 0 && (ctx->units[i].collisionBehaviour & 18) == 0) {
            int32_t aid = ctx->units[i].actorID;
            void *a[1] = { &aid };
            BOOL ok = NO;
            void *act = callCached(ctx->m_sceneGetActor, cloned, a, &ok);
            if (ok && act) {
                *(int32_t *)((uint8_t *)act + 0x24) = 17;
            }
        }
    }
}

static S4EvalOut evaluateAngle(S4SimCtx *ctx, double angle, S4MoveResult *recordOut) {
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
        void *addArg[1] = { cloned };
        void *rID = callCached(ctx->m_worldSceneAdd, ctx->world, addArg, &ok);
        if (!ok || !rID) {
            if (ctx->m_sceneDestroy) callCached(ctx->m_sceneDestroy, cloned, NULL, NULL);
            return eo;
        }
        cloneID = *(int32_t *)gApi.unbox(rID);
        ownsClone = YES;
    }

    hardenBumpersInClone(ctx, cloned);

    *(int32_t *)((uint8_t *)ctx->shotDir  + 0x10) = tf.x;
    *(int32_t *)((uint8_t *)ctx->shotDir  + 0x14) = tf.y;
    *(int32_t *)((uint8_t *)ctx->shotSpin + 0x10) = 0;
    *(int32_t *)((uint8_t *)ctx->shotSpin + 0x14) = 0;
    *(int32_t *)((uint8_t *)ctx->shotData + 0x20) = ctx->activeActorID;

    int32_t fps = 60;
    void *runArgs[6] = { &cloneID, &fps, ctx->shotData, NULL, NULL, NULL };
    void *sd = callCached(ctx->m_worldRunSim, ctx->world, runArgs, &ok);
    if (!ok || !sd) {
        if (ownsClone) {
            void *remArg[1] = { &cloneID };
            callCached(ctx->m_worldSceneRemove, ctx->world, remArg, NULL);
            if (ctx->m_sceneDestroy) callCached(ctx->m_sceneDestroy, cloned, NULL, NULL);
        }
        return eo;
    }

    // === ИЗВЛЕКАЕМ ТОЧНЫЕ КАДРЫ ВСЕХ ШАРОВ ===
    void *simDataObj = *(void **)((uint8_t *)sd + 0x10);
    void *fCntObj    = *(void **)((uint8_t *)sd + 0x20);
    void *sActObj    = *(void **)((uint8_t *)sd + 0x28);

    int32_t simActorIDs[MAX_UNITS];
    int32_t frameCounts[MAX_UNITS];
    int nSimActors = readIntList(ctx, sActObj, simActorIDs, MAX_UNITS);
    int nFrameCnts = readIntList(ctx, fCntObj, frameCounts, MAX_UNITS);
    if (nFrameCnts < nSimActors) nSimActors = nFrameCnts;

    BOOL moved[MAX_UNITS] = {0};
    int32_t firstRecTick[MAX_UNITS];
    int32_t lastRecTick[MAX_UNITS];
    int maxTick = 0;

    for (int u = 0; u < ctx->unitCount; u++) {
        firstRecTick[u] = MAX_TICKS;
        lastRecTick[u]  = -1;
        ctx->posX[u * MAX_TICKS] = ctx->units[u].pos.x;
        ctx->posY[u * MAX_TICKS] = ctx->units[u].pos.y;
    }

    if (simDataObj && nSimActors > 0) {
        void **rawSimElems = NULL;
        int32_t totalSimN = 0;
        void *mSimItem = NULL;

        if (ctx->useFastList) {
            totalSimN = *(int32_t *)((uint8_t *)simDataObj + 0x18);
            void *arr = *(void **)((uint8_t *)simDataObj + 0x10);
            if (arr && totalSimN > 0 && *(uint64_t *)((uint8_t *)arr + 0x18) >= (uint64_t)totalSimN) {
                rawSimElems = (void **)((uint8_t *)arr + 0x20);
            }
        }
        if (!rawSimElems) {
            void *sc = gApi.obj_get_class(simDataObj);
            void *mC = sc ? gApi.cls_get_method(sc, "get_Count", 0) : NULL;
            mSimItem = sc ? gApi.cls_get_method(sc, "get_Item", 1) : NULL;
            void *rc = mC ? callCached(mC, simDataObj, NULL, &ok) : NULL;
            totalSimN = (ok && rc) ? *(int32_t *)gApi.unbox(rc) : 0;
        }

        int32_t tickDiv = 1;
        if (totalSimN >= 3) {
            void *e0 = rawSimElems ? rawSimElems[0] : NULL;
            void *e1 = rawSimElems ? rawSimElems[1] : NULL;
            if (!rawSimElems && mSimItem) {
                int32_t i0 = 0, i1 = 1; void *a0[1] = { &i0 }; void *a1[1] = { &i1 };
                e0 = callCached(mSimItem, simDataObj, a0, NULL);
                e1 = callCached(mSimItem, simDataObj, a1, NULL);
            }
            if (e0 && e1) {
                int32_t dt = *(int32_t *)((uint8_t *)e1 + 0x10) - *(int32_t *)((uint8_t *)e0 + 0x10);
                if (dt >= 8 && dt <= 50) tickDiv = dt;
            }
        }

        int32_t offset = 0;
        for (int a = 0; a < nSimActors; a++) {
            int32_t fc = frameCounts[a];
            if (fc <= 0) continue;
            if (offset + fc > totalSimN) fc = totalSimN - offset;
            if (fc <= 0) break;

            int u = findUnitByActorID(ctx, simActorIDs[a]);
            if (u >= 0 && u < ctx->unitCount) {
                moved[u] = YES;
                int32_t *px = ctx->posX + u * MAX_TICKS;
                int32_t *py = ctx->posY + u * MAX_TICKS;

                int32_t prevT = -1;
                for (int32_t j = 0; j < fc; j++) {
                    int32_t idx = offset + j;
                    void *item = rawSimElems ? rawSimElems[idx] : NULL;
                    if (!rawSimElems && mSimItem) {
                        void *iArg[1] = { &idx };
                        item = callCached(mSimItem, simDataObj, iArg, NULL);
                    }
                    if (!item) continue;
                    void *tr = *(void **)((uint8_t *)item + 0x18);
                    if (!tr) continue;
                    void *vp = *(void **)((uint8_t *)tr + 0x10);
                    if (!vp) continue;

                    int32_t rawT = *(int32_t *)((uint8_t *)item + 0x10);
                    int32_t t = (tickDiv > 1) ? ((rawT + tickDiv / 2) / tickDiv) : rawT;
                    if (j > 0 && t <= prevT) t = prevT + 1;
                    if (t < 0) t = 0;
                    if (t >= MAX_TICKS) break;

                    int32_t vx = *(int32_t *)((uint8_t *)vp + 0x10);
                    int32_t vy = *(int32_t *)((uint8_t *)vp + 0x14);

                    if (prevT >= 0 && t > prevT + 1) {
                        int32_t x0 = px[prevT], y0 = py[prevT];
                        int32_t span = t - prevT;
                        for (int32_t k = 1; k < span; k++) {
                            px[prevT + k] = x0 + (vx - x0) * k / span;
                            py[prevT + k] = y0 + (vy - y0) * k / span;
                        }
                    } else if (prevT < 0 && t > 0) {
                        int32_t sx = ctx->units[u].pos.x, sy = ctx->units[u].pos.y;
                        for (int32_t k = 0; k < t; k++) { px[k] = sx; py[k] = sy; }
                    }

                    px[t] = vx;
                    py[t] = vy;
                    if (t < firstRecTick[u]) firstRecTick[u] = t;
                    if (t > lastRecTick[u])  lastRecTick[u]  = t;
                    if (t > maxTick) maxTick = t;
                    prevT = t;
                }
            }
            offset += frameCounts[a];
        }
    }

    if (maxTick >= MAX_TICKS) maxTick = MAX_TICKS - 1;
    for (int u = 0; u < ctx->unitCount; u++) {
        int32_t *px = ctx->posX + u * MAX_TICKS;
        int32_t *py = ctx->posY + u * MAX_TICKS;
        if (!moved[u] || lastRecTick[u] < 0) {
            int32_t sx = ctx->units[u].pos.x, sy = ctx->units[u].pos.y;
            for (int t = 0; t <= maxTick; t++) { px[t] = sx; py[t] = sy; }
        } else {
            int32_t ex = px[lastRecTick[u]], ey = py[lastRecTick[u]];
            for (int t = lastRecTick[u] + 1; t <= maxTick; t++) { px[t] = ex; py[t] = ey; }
        }
    }

    if (ownsClone) {
        void *remArg[1] = { &cloneID };
        callCached(ctx->m_worldSceneRemove, ctx->world, remArg, NULL);
        if (ctx->m_sceneDestroy) callCached(ctx->m_sceneDestroy, cloned, NULL, NULL);
    }

    if (maxTick < 2) return eo;

    // === ДЕТЕКТОР СТОЛКНОВЕНИЙ ПО 3-МУ ЗАКОНУ НЬЮТОНА (0 ФАНТОМНЫХ УДАРОВ!) ===
    double simHp[MAX_UNITS];
    int hitsTaken[MAX_UNITS] = {0};
    int hitsDealt[MAX_UNITS] = {0};
    BOOL simPoisoned[MAX_UNITS] = {0};
    BOOL simDefDown[MAX_UNITS] = {0};
    int strikerStacks[MAX_UNITS] = {0};
    BOOL simAtkDown[MAX_UNITS] = {0};
    BOOL simIgnited[MAX_UNITS] = {0};
    BOOL simAllyBuffed[MAX_UNITS] = {0};
    BOOL simAllyHealed[MAX_UNITS] = {0};
    int miceMarks[MAX_UNITS] = {0};
    double miceMarkDmg[MAX_UNITS] = {0};
    BOOL inContact[MAX_UNITS][MAX_UNITS];
    int lastPairHit[MAX_UNITS][MAX_UNITS];
    BOOL activeBallHitThisTick[MAX_TICKS] = {0};

    for (int i = 0; i < ctx->unitCount; i++) {
        simHp[i] = (double)ctx->units[i].hp;
        simPoisoned[i] = ctx->units[i].hasPoison;
        simDefDown[i]  = ctx->units[i].hasDefDown;
        for (int j = 0; j < ctx->unitCount; j++) {
            inContact[i][j] = NO;
            lastPairHit[i][j] = -100;
        }
    }

    const S4UnitInfo *actU = &ctx->units[ctx->activeIdx];
    int wallBounces = 0;
    BOOL treantBuffed = NO;
    double abilityValueScore = 0.0;

    // 1. Хронологический проход по всем тикам 1..maxTick
    for (int t = 1; t <= maxTick; t++) {
        for (int i = 0; i < ctx->unitCount; i++) {
            if (!ctx->units[i].alive && !ctx->units[i].isShared) continue;
            const int32_t *pxi = ctx->posX + i * MAX_TICKS;
            const int32_t *pyi = ctx->posY + i * MAX_TICKS;
            double ax0 = (double)pxi[t - 1], ay0 = (double)pyi[t - 1];
            double ax1 = (double)pxi[t],     ay1 = (double)pyi[t];
            double vax_in  = (t >= 2) ? (double)(pxi[t - 1] - pxi[t - 2]) : (ax1 - ax0);
            double vay_in  = (t >= 2) ? (double)(pyi[t - 1] - pyi[t - 2]) : (ay1 - ay0);
            double vax_out = (t < maxTick) ? (double)(pxi[t + 1] - pxi[t]) : (ax1 - ax0);
            double vay_out = (t < maxTick) ? (double)(pyi[t + 1] - pyi[t]) : (ay1 - ay0);

            for (int j = i + 1; j < ctx->unitCount; j++) {
                if (!moved[i] && !moved[j]) continue;
                if (!ctx->units[j].alive && !ctx->units[j].isShared) continue;

                const int32_t *pxj = ctx->posX + j * MAX_TICKS;
                const int32_t *pyj = ctx->posY + j * MAX_TICKS;
                double bx0 = (double)pxj[t - 1], by0 = (double)pyj[t - 1];
                double bx1 = (double)pxj[t],     by1 = (double)pyj[t];

                const S4UnitInfo *A = &ctx->units[i];
                const S4UnitInfo *B = &ctx->units[j];
                double sumR = (double)(A->radius + B->radius);

                // Сброс флага контакта, когда шары реально разошлись
                double endDist = hypot(ax1 - bx1, ay1 - by1);
                if (inContact[i][j] && endDist > sumR + 14.0) {
                    inContact[i][j] = NO;
                }

                double vbx_in  = (t >= 2) ? (double)(pxj[t - 1] - pxj[t - 2]) : (bx1 - bx0);
                double vby_in  = (t >= 2) ? (double)(pyj[t - 1] - pyj[t - 2]) : (by1 - by0);
                double vbx_out = (t < maxTick) ? (double)(pxj[t + 1] - pxj[t]) : (bx1 - bx0);
                double vby_out = (t < maxTick) ? (double)(pyj[t + 1] - pyj[t]) : (by1 - by0);

                BOOL isPassThrough = (A->flags & HF_GO_THROUGH) || (B->flags & HF_GO_THROUGH) ||
                                     (A->isShared && A->sharedKind != SHARED_BUMPER) ||
                                     (B->isShared && B->sharedKind != SHARED_BUMPER);

                if (isPassThrough) {
                    double spd = hypot(ax1 - ax0, ay1 - ay0) + hypot(bx1 - bx0, by1 - by0);
                    if (spd < 3.0) continue;
                    double dSq = sweptMinDistSq(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1);
                    if (dSq > (sumR + 3.0) * (sumR + 3.0)) continue;
                    if (inContact[i][j] || (t - lastPairHit[i][j] < 4)) continue;
                } else if (A->isShared || B->isShared) {
                    // Твёрдый бампер / гриб (статичный объект)
                    int dyn = A->isShared ? j : i;
                    double dSq1 = sweptMinDistSq(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1);
                    double dSq2 = sweptMinDistSq(ax0, ay0, ax0 + vax_in, ay0 + vay_in,
                                                 bx0, by0, bx0 + vbx_in, by0 + vby_in);
                    if (fmin(dSq1, dSq2) > (sumR + 14.0) * (sumR + 14.0)) continue;
                    double dv = (dyn == i) ? hypot(vax_out - vax_in, vay_out - vay_in)
                                           : hypot(vbx_out - vbx_in, vby_out - vby_in);
                    if (dv < 6.0 || (t - lastPairHit[i][j] < 3)) continue;
                } else {
                    // Два динамических героя: проверяем расстояние (включая мид-тик!) + 3-й закон Ньютона!
                    double dSq1 = sweptMinDistSq(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1);
                    double dSq2 = sweptMinDistSq(ax0, ay0, ax0 + vax_in, ay0 + vay_in,
                                                 bx0, by0, bx0 + vbx_in, by0 + vby_in);
                    if (fmin(dSq1, dSq2) > (sumR + 14.0) * (sumR + 14.0)) continue;

                    // Единичная нормаль от A к B
                    double nx = 0.5 * ((bx0 - ax0) + (bx1 - ax1));
                    double ny = 0.5 * ((by0 - ay0) + (by1 - ay1));
                    double nl = hypot(nx, ny);
                    if (nl < 1e-3) continue;
                    nx /= nl; ny /= nl;

                    // Нормальные импульсы скорости на шарах A и B за тик t
                    double dva_n = (vax_out - vax_in) * nx + (vay_out - vay_in) * ny; // < 0 при ударе
                    double dvb_n = (vbx_out - vbx_in) * nx + (vby_out - vby_in) * ny; // > 0 при ударе

                    // A) Классический удар (оба шара получили противоположные импульсы вдоль нормали)
                    BOOL newtonOk = (dva_n <= -1.2) && (dvb_n >= 1.2) && ((dvb_n - dva_n) >= 6.0);

                    // B) Колыбель Ньютона (промежуточный стоящий шар передал удар в тот же тик!)
                    double dispA = hypot(ax1 - ax0, ay1 - ay0);
                    double dispB = hypot(bx1 - bx0, by1 - by0);
                    BOOL cradleB = (hypot(vbx_in, vby_in) < 2.0) && (dvb_n >= 7.0) &&
                                   (dispA >= 1.0 || hypot(vax_in, vay_in) >= 2.0);
                    BOOL cradleA = (hypot(vax_in, vay_in) < 2.0) && (dva_n <= -7.0) &&
                                   (dispB >= 1.0 || hypot(vbx_in, vby_in) >= 2.0);

                    if (!newtonOk && !cradleB && !cradleA) continue;
                    if (t - lastPairHit[i][j] < 3) continue;
                }

                // === ПОДТВЕРЖДЁННОЕ РЕАЛЬНОЕ СТОЛКНОВЕНИЕ! ===
                inContact[i][j] = YES;
                lastPairHit[i][j] = t;
                if (i == ctx->activeIdx || j == ctx->activeIdx) {
                    activeBallHitThisTick[t] = YES;
                    if (t > 0) activeBallHitThisTick[t - 1] = YES;
                }

                // A. Объект арены (гриб / шипы / огонь / лава / пушка / баф)
                if (A->isShared || B->isShared) {
                    int sIdx = A->isShared ? i : j;
                    int oIdx = A->isShared ? j : i;
                    const S4UnitInfo *S = &ctx->units[sIdx];
                    const S4UnitInfo *O = &ctx->units[oIdx];
                    if (O->isShared) continue;

                    if (S->sharedKind == SHARED_HAZARD) {
                        if (O->isEnemy && simHp[oIdx] > 0.0) {
                            double hDmg = fmax((double)O->maxHp * 0.22, (double)actU->damage * 0.90);
                            simHp[oIdx] -= hDmg;
                            hitsTaken[oIdx]++;
                            eo.hitMask[oIdx] = YES;
                        } else if (O->isAlly) {
                            abilityValueScore -= (double)O->maxHp * 0.30;
                        }
                    } else if (S->sharedKind == SHARED_BUFF) {
                        if (O->isAlly) abilityValueScore += (double)actU->damage * 0.9;
                        else if (O->isEnemy) abilityValueScore -= (double)actU->damage * 0.7;
                    } else if (S->sharedKind == SHARED_BUMPER) {
                        if (oIdx == ctx->activeIdx) wallBounces++;
                    }
                    continue;
                }

                // Поджог Blaze/Arsonist: когда подожжённый враг врезается в другого врага — взрыв!
                if (A->isEnemy && B->isEnemy) {
                    if (simIgnited[i] || simIgnited[j]) {
                        double fireDmg = (double)actU->damage * 0.65;
                        if (simHp[i] > 0.0) { simHp[i] -= fireDmg; eo.hitMask[i] = YES; }
                        if (simHp[j] > 0.0) { simHp[j] -= fireDmg; eo.hitMask[j] = YES; }
                    }
                    continue;
                }

                // B. НАШ ГЕРОЙ (АКТИВНЫЙ ИЛИ СОЮЗНИК!) СТОЛКНУЛСЯ С ВРАГОМ
                if ((A->isAlly && B->isEnemy) || (B->isAlly && A->isEnemy)) {
                    int attIdx = A->isAlly ? i : j;
                    int defIdx = A->isAlly ? j : i;
                    if (simHp[defIdx] <= 0.0) continue;

                    const S4UnitInfo *att = &ctx->units[attIdx];
                    const S4UnitInfo *def = &ctx->units[defIdx];
                    BOOL isActiveAtt = (attIdx == ctx->activeIdx);

                    double dmg = (double)att->damage;
                    hitsDealt[attIdx]++;
                    int hNum = hitsDealt[attIdx];

                    // --- ТОЧНЫЕ МЕХАНИКИ АТАКУЮЩЕГО ---
                    if (att->flags & HF_BARBARIAN) dmg *= (1.0 + 0.42 * (double)(hNum - 1));
                    if (isActiveAtt && (att->flags & HF_GOBLIN) && wallBounces > 0) dmg *= (1.0 + 0.62 * (double)wallBounces);
                    if (isActiveAtt && (att->flags & HF_WALL_BONUS) && wallBounces > 0) dmg *= (1.0 + 0.40 * (double)wallBounces);
                    if (!isActiveAtt && (att->flags & HF_ASSASSIN)) dmg *= 2.40; // Союзный Ассасин — смертельный крит!
                    if (att->flags & HF_GENIE_PCT) dmg = (double)def->maxHp * 0.20 + dmg * 0.10;
                    if ((att->flags & HF_NAGA_ENCH) && (def->hasEnchant || simPoisoned[defIdx] || simDefDown[defIdx] || simAtkDown[defIdx])) {
                        dmg *= 1.70;
                    }
                    if (isActiveAtt && (att->flags & HF_YETI_RAMP) && hNum >= 2) dmg *= 1.55;
                    if (isActiveAtt && (att->flags & HF_FIRST_STRIKE)) {
                        if (keyHas(att->key, "jaguar") && def->isNextEnemy) dmg *= 1.60;
                        else if (hNum == 1) dmg *= 1.60;
                    }
                    if (isActiveAtt && (att->flags & HF_MULTI_DMG) && hNum >= 2) dmg *= 1.25;
                    if (isActiveAtt && treantBuffed) dmg *= 1.65;

                    // --- ЗАЩИТА И ДЕБАФЫ НА ЦЕЛИ ---
                    if (simDefDown[defIdx]) dmg *= 1.38;
                    if (strikerStacks[defIdx] > 0) dmg += (double)actU->damage * 0.45 * (double)strikerStacks[defIdx];
                    if (def->defence > 0) {
                        double red = (double)def->defence;
                        if (red > dmg * 0.6) red = dmg * 0.6;
                        dmg -= red;
                    }
                    if ((def->flags & HF_KNIGHT_SHIELD) && hitsTaken[defIdx] == 0) dmg *= 0.50;
                    if (dmg < 1.0) dmg = 1.0;

                    simHp[defIdx] -= dmg;
                    hitsTaken[defIdx]++;
                    eo.hitMask[defIdx] = YES;

                    if (!isActiveAtt) {
                        eo.allyComboHits++;
                        eo.allyComboMask[attIdx] = YES;
                    }

                    // --- СПОСОБНОСТИ ПРИ УДАРЕ ---
                    if ((att->flags & HF_POISON_DOT) && !simPoisoned[defIdx] && simHp[defIdx] > 0.0) {
                        simPoisoned[defIdx] = YES;
                        abilityValueScore += fmin(simHp[defIdx], (double)att->damage * 1.35);
                    }
                    if (att->flags & HF_ARSONIST) {
                        simIgnited[defIdx] = YES;
                    }
                    if ((att->flags & HF_DEF_DOWN) && !simDefDown[defIdx] && simHp[defIdx] > 0.0) {
                        simDefDown[defIdx] = YES;
                        abilityValueScore += fmin(simHp[defIdx] * 0.35, (double)att->damage * 1.25);
                    }
                    if (att->flags & HF_STRIKER_STACK) {
                        strikerStacks[defIdx]++;
                    }
                    if ((att->flags & HF_ATK_DOWN) && !simAtkDown[defIdx] && simHp[defIdx] > 0.0) {
                        simAtkDown[defIdx] = YES;
                        abilityValueScore += (double)def->damage * (def->isNextEnemy ? 1.30 : 0.75);
                    }
                    if ((att->flags & HF_FROSTFOX) && def->hasEnchant) {
                        double miss = (double)(att->maxHp - att->hp);
                        abilityValueScore += fmin(miss, (double)att->damage * 0.90) * 0.75 + 15.0;
                    }
                    if ((att->flags & HF_VAMPIRE) && att->hp < att->maxHp) {
                        double miss = (double)(att->maxHp - att->hp);
                        abilityValueScore += fmin(miss, (double)att->damage * 0.65) * 0.65;
                    }
                    // Мыши-Бандиты (стак до 3 меток — работает и на своём ходу, и когда их толкнули!)
                    if (att->flags & HF_MICE_MARKS) {
                        if (miceMarks[defIdx] < 3) {
                            miceMarks[defIdx]++;
                            miceMarkDmg[defIdx] = (double)att->damage * 0.75;
                        }
                    }

                    // Сплеш / Маг / Стрелы / Цепная молния
                    double ex = (double)ctx->posX[defIdx * MAX_TICKS + t];
                    double ey = (double)ctx->posY[defIdx * MAX_TICKS + t];

                    if (isActiveAtt && (att->flags & HF_WIZARD_PCT)) {
                        double sRad = (att->splashRadius > 200) ? (double)att->splashRadius : 850.0;
                        for (int k = 0; k < ctx->unitCount; k++) {
                            if (!ctx->units[k].isEnemy || !ctx->units[k].alive || simHp[k] <= 0.0) continue;
                            double kx = (double)ctx->posX[k * MAX_TICKS + t];
                            double ky = (double)ctx->posY[k * MAX_TICKS + t];
                            if (k == defIdx || hypot(kx - ex, ky - ey) <= sRad) {
                                simHp[k] -= simHp[k] * 0.20;
                                if (k != defIdx) { hitsTaken[k]++; eo.hitMask[k] = YES; }
                            }
                        }
                    } else if (isActiveAtt && (att->flags & HF_SPLASH_FLAT)) {
                        double sRad = (att->splashRadius > 200) ? (double)att->splashRadius : 800.0;
                        for (int k = 0; k < ctx->unitCount; k++) {
                            if (k == defIdx || !ctx->units[k].isEnemy || !ctx->units[k].alive || simHp[k] <= 0.0) continue;
                            double kx = (double)ctx->posX[k * MAX_TICKS + t];
                            double ky = (double)ctx->posY[k * MAX_TICKS + t];
                            if (hypot(kx - ex, ky - ey) <= sRad) {
                                simHp[k] -= dmg * 0.65;
                                hitsTaken[k]++;
                                eo.hitMask[k] = YES;
                            }
                        }
                    } else if (isActiveAtt && (att->flags & HF_ARCHER_ARROWS) && hNum == 1) {
                        double impactAng = atan2(ey - ay0, ex - ax0);
                        double arrowDmg = (double)att->damage * 0.65;
                        double fanOffsets[3] = { -0.50, 0.0, 0.50 };
                        for (int fi = 0; fi < 3; fi++) {
                            double rx = cos(impactAng + fanOffsets[fi]);
                            double ry = sin(impactAng + fanOffsets[fi]);
                            for (int k = 0; k < ctx->unitCount; k++) {
                                if (k == defIdx || !ctx->units[k].isEnemy || !ctx->units[k].alive || simHp[k] <= 0.0) continue;
                                double kx = (double)ctx->posX[k * MAX_TICKS + t];
                                double ky = (double)ctx->posY[k * MAX_TICKS + t];
                                if (rayHitsCircle(ex, ey, rx, ry, kx, ky, (double)ctx->units[k].radius + 35.0, 1700.0)) {
                                    simHp[k] -= arrowDmg;
                                    hitsTaken[k]++;
                                    eo.hitMask[k] = YES;
                                    break;
                                }
                            }
                        }
                        if (fabs(ex) > ctx->arenaHalfW - (double)def->radius - 230.0 ||
                            fabs(ey) > ctx->arenaHalfH - (double)def->radius - 230.0) {
                            simHp[defIdx] -= arrowDmg * 1.35;
                        }
                    } else if (isActiveAtt && (att->flags & HF_THUNDER_CHAIN)) {
                        int bestN = -1; double bestD = 1200.0;
                        for (int k = 0; k < ctx->unitCount; k++) {
                            if (k == defIdx || !ctx->units[k].isEnemy || !ctx->units[k].alive || simHp[k] <= 0.0) continue;
                            double d = hypot((double)ctx->posX[k * MAX_TICKS + t] - ex,
                                             (double)ctx->posY[k * MAX_TICKS + t] - ey);
                            if (d < bestD) { bestD = d; bestN = k; }
                        }
                        if (bestN >= 0) {
                            simHp[bestN] -= (double)att->damage * 0.75;
                            hitsTaken[bestN]++;
                            eo.hitMask[bestN] = YES;
                        }
                    }
                    continue;
                }

                // C. КАСАНИЕ МЕЖДУ НАШИМИ (ТРЕНТ / ИСЦЕЛЕНИЕ / БАФЫ / КОНГ / РАКЕТЧИК)
                if (A->isAlly && B->isAlly) {
                    int otherAlly = (i == ctx->activeIdx) ? j : ((j == ctx->activeIdx) ? i : -1);
                    if (otherAlly >= 0) {
                        const S4UnitInfo *ally = &ctx->units[otherAlly];
                        if (ally->flags & HF_TREANT) treantBuffed = YES;
                        if (keyHas(ally->key, "rocketeer") && !simAllyBuffed[otherAlly]) {
                            simAllyBuffed[otherAlly] = YES;
                            abilityValueScore += (double)ally->damage * 0.85;
                        }
                        if ((actU->flags & HF_ALLY_HEAL) && !simAllyHealed[otherAlly]) {
                            simAllyHealed[otherAlly] = YES;
                            if (ally->hp < ally->maxHp) {
                                double miss = (double)(ally->maxHp - ally->hp);
                                double healVal = fmin(miss, (double)actU->damage * 1.15);
                                double urgency = (ally->hp * 3 < ally->maxHp) ? 1.25 : 0.75;
                                abilityValueScore += healVal * urgency;
                                if (ally->flags & HF_KONG_HEAL_AOE) {
                                    double cx = (double)ctx->posX[otherAlly * MAX_TICKS + t];
                                    double cy = (double)ctx->posY[otherAlly * MAX_TICKS + t];
                                    for (int e = 0; e < ctx->unitCount; e++) {
                                        if (ctx->units[e].isEnemy && ctx->units[e].alive && simHp[e] > 0.0) {
                                            double d = hypot((double)ctx->posX[e * MAX_TICKS + t] - cx,
                                                             (double)ctx->posY[e * MAX_TICKS + t] - cy);
                                            if (d < 1050.0) {
                                                simHp[e] -= (double)ally->damage * 1.1;
                                                hitsTaken[e]++;
                                                eo.hitMask[e] = YES;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if ((actU->flags & HF_ALLY_BUFF) && !simAllyBuffed[otherAlly]) {
                            simAllyBuffed[otherAlly] = YES;
                            if (!ally->hasEnchant) {
                                double mult = keyHas(ally->key, "satyr") ? 1.50 : 1.05;
                                abilityValueScore += (double)ally->damage * mult;
                            }
                        }
                    }
                }
            }
        }

        // Отскок активного от стены (только если в этот тик НЕ было столкновения с шаром)
        if (t < maxTick && !activeBallHitThisTick[t] && !activeBallHitThisTick[t - 1]) {
            const int32_t *pxa = ctx->posX + ctx->activeIdx * MAX_TICKS;
            const int32_t *pya = ctx->posY + ctx->activeIdx * MAX_TICKS;
            double vx0 = (double)(pxa[t] - pxa[t - 1]);
            double vy0 = (double)(pya[t] - pya[t - 1]);
            double vx1 = (double)(pxa[t + 1] - pxa[t]);
            double vy1 = (double)(pya[t + 1] - pya[t]);
            double l0 = hypot(vx0, vy0), l1 = hypot(vx1, vy1);
            if (l0 > 12.0 && l1 > 12.0) {
                double cosA = (vx0 * vx1 + vy0 * vy1) / (l0 * l1);
                if (cosA < 0.88) wallBounces++;
            }
        }
    }

    // 2. Эффекты КОНЦА ХОДА:
    // Взрыв меток Мышей-Бандитов / мин UnchainedMage
    for (int i = 0; i < ctx->unitCount; i++) {
        if (miceMarks[i] > 0 && ctx->units[i].isEnemy && ctx->units[i].alive && simHp[i] > 0.0) {
            simHp[i] -= miceMarkDmg[i] * (double)miceMarks[i];
            eo.hitMask[i] = YES;
        }
    }

    // Топот Гиганта / Клаузи (реалистичный радиус 760 ед., либо SplashRadius из памяти!)
    if (actU->flags & HF_GIANT_AOE) {
        double mx = (double)ctx->posX[ctx->activeIdx * MAX_TICKS + maxTick];
        double my = (double)ctx->posY[ctx->activeIdx * MAX_TICKS + maxTick];
        double aoeR = (actU->splashRadius > 200) ? (double)actU->splashRadius : 760.0;
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].isEnemy && ctx->units[i].alive && simHp[i] > 0.0) {
                double ex = (double)ctx->posX[i * MAX_TICKS + maxTick];
                double ey = (double)ctx->posY[i * MAX_TICKS + maxTick];
                if (hypot(ex - mx, ey - my) <= aoeR) {
                    simHp[i] -= (double)actU->damage * 0.75;
                    hitsTaken[i]++;
                    eo.hitMask[i] = YES;
                }
            }
        }
    }
    // Голем: камень в ближайшего живого врага в конце хода
    if (actU->flags & HF_GOLEM_BOULDER) {
        double mx = (double)ctx->posX[ctx->activeIdx * MAX_TICKS + maxTick];
        double my = (double)ctx->posY[ctx->activeIdx * MAX_TICKS + maxTick];
        int closestE = -1; double bestD = 1e9;
        for (int i = 0; i < ctx->unitCount; i++) {
            if (ctx->units[i].isEnemy && ctx->units[i].alive && simHp[i] > 0.0) {
                double d = hypot((double)ctx->posX[i * MAX_TICKS + maxTick] - mx,
                                 (double)ctx->posY[i * MAX_TICKS + maxTick] - my);
                if (d < bestD) { bestD = d; closestE = i; }
            }
        }
        if (closestE >= 0) {
            simHp[closestE] -= (double)actU->damage * 0.85;
            eo.hitMask[closestE] = YES;
        }
    }

    // === ЧИСТАЯ ОЦЕНКА МАКСИМАЛЬНОГО УРОНА И ДОБИВАНИЙ ===
    int kills = 0, totalDmg = 0, totalEnemyHits = 0;
    double damageScore = 0.0;
    double killScore = 0.0;
    double tacticalScore = abilityValueScore * 1.50;

    for (int i = 0; i < ctx->unitCount; i++) {
        if (!ctx->units[i].isEnemy || !ctx->units[i].alive) continue;
        double remHp = (simHp[i] > 0.0) ? simHp[i] : 0.0;
        double dealt = (double)ctx->units[i].hp - remHp;
        if (dealt > 0.0) {
            totalDmg += (int)llround(dealt);
            totalEnemyHits += hitsTaken[i];
            double maxH = (double)(ctx->units[i].maxHp > 0 ? ctx->units[i].maxHp : 1);
            double threat = 1.0 + (double)ctx->units[i].damage / 50.0 + (ctx->units[i].isNextEnemy ? 0.25 : 0.0);
            damageScore += (dealt * 3.0 + (dealt / maxH) * 60.0) * threat;

            if (simHp[i] <= 0.0) {
                kills++;
                eo.killedMask[i] = YES;
                double kVal = (260.0 + (double)ctx->units[i].damage * 3.2) * (ctx->units[i].isNextEnemy ? 1.45 : 1.0);
                if (ctx->units[i].flags & HF_REVIVER) kVal *= 0.78;
                killScore += kVal;

                // Анти-оверкилл: при равных убийствах лучше докинуть урон в живых врагов
                double overkill = -simHp[i];
                killScore -= fmin(overkill * 0.25, 45.0);

                if (ctx->units[i].flags & HF_DEATH_BOMB) {
                    double ex = (double)ctx->posX[i * MAX_TICKS + maxTick];
                    double ey = (double)ctx->posY[i * MAX_TICKS + maxTick];
                    for (int a = 0; a < ctx->unitCount; a++) {
                        if (ctx->units[a].isAlly && ctx->units[a].alive) {
                            double ax = (double)ctx->posX[a * MAX_TICKS + maxTick];
                            double ay = (double)ctx->posY[a * MAX_TICKS + maxTick];
                            if (hypot(ax - ex, ay - ey) < 820.0) tacticalScore -= 85.0;
                        }
                    }
                }
            }
        }
    }

    double score = damageScore + killScore + tacticalScore;

    if (kills >= ctx->totalAliveEnemies && ctx->totalAliveEnemies > 0) {
        score += 500000.0;
    } else if (kills >= 2) {
        score += (double)(kills * kills) * 180.0;
    }

    if (kills < ctx->totalAliveEnemies) {
        for (int e = 0; e < ctx->unitCount; e++) {
            if (!ctx->units[e].isEnemy || !ctx->units[e].alive || simHp[e] <= 0.0 || !ctx->units[e].isNextEnemy) continue;
            double ex = (double)ctx->posX[e * MAX_TICKS + maxTick];
            double ey = (double)ctx->posY[e * MAX_TICKS + maxTick];
            int closeAllies = 0;
            for (int a = 0; a < ctx->unitCount; a++) {
                if (ctx->units[a].isAlly && ctx->units[a].alive) {
                    double ax = (double)ctx->posX[a * MAX_TICKS + maxTick];
                    double ay = (double)ctx->posY[a * MAX_TICKS + maxTick];
                    if (hypot(ax - ex, ay - ey) < 660.0) closeAllies++;
                }
            }
            if (closeAllies >= 2) score -= 20.0 * (double)(closeAllies - 1);
        }
    }

    if (totalEnemyHits == 0 && abilityValueScore < 1.0) {
        score -= 10000.0;
    }

    // Запись траекторий для ЛИН
    if (recordOut) {
        int stride = (maxTick > (MAX_PATH_PTS - 2)) ? (maxTick / (MAX_PATH_PTS - 2)) : 1;
        if (stride < 1) stride = 1;
        int pLen = 0;
        for (int t = 0; t <= maxTick && pLen < MAX_PATH_PTS; t++) {
            if ((t % stride == 0) || t == maxTick) {
                recordOut->path[pLen].x = ctx->posX[ctx->activeIdx * MAX_TICKS + t];
                recordOut->path[pLen].y = ctx->posY[ctx->activeIdx * MAX_TICKS + t];
                pLen++;
            }
        }
        recordOut->pathLen = pLen;

        recordOut->allyPathCount = 0;
        recordOut->enemyPathCount = 0;
        int subStride = (maxTick > 44) ? (maxTick / 44) : 1;
        if (subStride < 1) subStride = 1;
        for (int u = 0; u < ctx->unitCount; u++) {
            if (u == ctx->activeIdx || !moved[u]) continue;
            if (ctx->units[u].isAlly && recordOut->allyPathCount < 4) {
                int slot = recordOut->allyPathCount++;
                int n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) {
                    if ((t % subStride == 0) || t == maxTick) {
                        recordOut->allyPaths[slot][n].x = ctx->posX[u * MAX_TICKS + t];
                        recordOut->allyPaths[slot][n].y = ctx->posY[u * MAX_TICKS + t];
                        n++;
                    }
                }
                recordOut->allyPathLens[slot] = n;
            } else if (ctx->units[u].isEnemy && recordOut->enemyPathCount < 4) {
                int slot = recordOut->enemyPathCount++;
                int n = 0;
                for (int t = 0; t <= maxTick && n < 48; t++) {
                    if ((t % subStride == 0) || t == maxTick) {
                        recordOut->enemyPaths[slot][n].x = ctx->posX[u * MAX_TICKS + t];
                        recordOut->enemyPaths[slot][n].y = ctx->posY[u * MAX_TICKS + t];
                        n++;
                    }
                }
                recordOut->enemyPathLens[slot] = n;
            }
        }
    }

    eo.score = score;
    eo.kills = kills;
    eo.totalDmg = totalDmg;
    eo.enemyHits = totalEnemyHits;
    eo.wallBounces = wallBounces;
    return eo;
}

static void addUniqueAngle(double *arr, int *cnt, int maxCnt, double ang, double minSepRad) {
    if (*cnt >= maxCnt) return;
    while (ang > M_PI)  ang -= 2.0 * M_PI;
    while (ang < -M_PI) ang += 2.0 * M_PI;
    for (int i = 0; i < *cnt; i++) {
        double d = fabs(atan2(sin(ang - arr[i]), cos(ang - arr[i])));
        if (d < minSepRad) return;
    }
    arr[(*cnt)++] = ang;
}

static S4MoveResult computeGodMove(void) {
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
    ctx.arenaHalfW = 1900.0;
    ctx.arenaHalfH = 2600.0;
    ctx.posX = (int32_t *)calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    ctx.posY = (int32_t *)calloc((size_t)(MAX_UNITS * MAX_TICKS), sizeof(int32_t));
    if (!ctx.posX || !ctx.posY) {
        free(ctx.posX); free(ctx.posY);
        snprintf(res.status, sizeof(res.status), "Нет памяти");
        return res;
    }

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
        info.unitIndex    = uid;
        info.playerIndex  = callInt16(u, "get_PlayerIndex");
        info.hp           = callInt(u, "get_Health");
        info.maxHp        = callInt(u, "get_TotalHealth");
        info.damage       = callInt(u, "get_Damage");
        info.defence      = callAttrVal(u, 6);
        info.shield       = callAttrVal(u, 7);
        info.splashRadius = callAttrVal(u, 8);
        info.mass         = callInt(u, "get_Mass");
        info.radius       = callInt(u, "get_Diameter") / 2;
        info.pos          = callVec2(u, "get_Position");
        info.alive        = callBool(u, "get_IsAlive") && (info.hp > 0);
        info.playable     = callBool(u, "get_IsPlayable");
        info.isShared     = callBool(u, "get_IsSharedUnit") || (!info.playable && info.maxHp <= 0);
        info.isAlly       = !info.isShared && (info.playerIndex == ownerIdx);
        info.isEnemy      = !info.isShared && (info.playerIndex != ownerIdx);
        info.isNextEnemy  = (info.isEnemy && uid == nextEnemyUnitIdx);
        info.rawUnit      = u;
        il2StrToC(callM(u, "get_Key", 0, NULL, NULL), info.key, sizeof(info.key));
        info.flags = classifyHeroKey(info.key);

        void *enchObj = callM(u, "get_Enchant", 0, NULL, NULL);
        if (enchObj) {
            info.hasEnchant = YES;
            void *ek = callM(enchObj, "get_EnchantDescriptionKey", 0, NULL, NULL);
            if (!ek) ek = callM(enchObj, "get_EnchantShorthandKey", 0, NULL, NULL);
            il2StrToC(ek, info.enchantKey, sizeof(info.enchantKey));
            if (keyHas(info.enchantKey, "poison") || keyHas(info.enchantKey, "burn") || keyHas(info.enchantKey, "curse")) {
                info.hasPoison = YES;
            }
            if (keyHas(info.enchantKey, "def") || keyHas(info.enchantKey, "vuln") || keyHas(info.enchantKey, "sorc")) {
                info.hasDefDown = YES;
            }
        }

        int32_t uid32 = uid;
        void *aArg[1] = { &uid32 };
        void *actor = callM(turnState, "GetUnitActor", 1, aArg, NULL);
        info.actorID            = actor ? callInt(actor, "get_ID") : -1;
        info.externalID         = actor ? callByte(actor, "get_ExternalIdentifier") : 0;
        info.collisionBehaviour = actor ? callInt(actor, "get_CollisionBehaviour") : 0;
        if (info.isShared) {
            info.sharedKind = classifySharedObject(info.key, info.collisionBehaviour);
            if (info.radius <= 0) info.radius = 220;
        }

        int slot = ctx.unitCount++;
        ctx.units[slot] = info;
        if (uid == activeUIdx) { ctx.activeIdx = slot; ctx.activeActorID = info.actorID; }
        if (info.isEnemy && info.alive) nEnemies++;
    }
    ctx.totalAliveEnemies = nEnemies;

    if (ctx.activeIdx < 0 || ctx.activeActorID < 0 || nEnemies == 0) {
        free(ctx.posX); free(ctx.posY);
        snprintf(res.status, sizeof(res.status), "Нет цели (вр:%d)", nEnemies);
        return res;
    }

    void *engCls = gApi.obj_get_class(engine);
    void *wldCls = gApi.obj_get_class(world);
    void *scnCls = gApi.obj_get_class(scene);
    ctx.m_transformForce   = gApi.cls_get_method(engCls, "TransformForce", 2);
    ctx.m_worldSceneAdd    = gApi.cls_get_method(wldCls, "SceneAdd", 1);
    ctx.m_worldSceneRemove = gApi.cls_get_method(wldCls, "SceneRemove", 1);
    ctx.m_worldRunSim      = gApi.cls_get_method(wldCls, "RunSimulation", 6);
    ctx.m_sceneClone       = gApi.cls_get_method(scnCls, "Clone", 0);
    ctx.m_sceneUpdateClone = gApi.cls_get_method(scnCls, "UpdateSimulationClone", 1);
    ctx.m_sceneDestroy     = gApi.cls_get_method(scnCls, "Destroy", 0);
    ctx.m_sceneGetActor    = gApi.cls_get_method(scnCls, "GetActor", 1);
    ctx.m_sceneClearEvents = gApi.cls_get_method(scnCls, "ClearLastEvents", 0);

    int32_t aid0 = ctx.activeActorID;
    void *idArg0[1] = { &aid0 };
    void *origBall = callCached(ctx.m_sceneGetActor, scene, idArg0, NULL);
    if (origBall) {
        ctx.m_ballGetPos = gApi.cls_get_method(gApi.obj_get_class(origBall), "get_Position", 0);
    }

    if (!initReusableShotData(&ctx) || !ctx.m_worldRunSim) {
        free(ctx.posX); free(ctx.posY);
        snprintf(res.status, sizeof(res.status), "Нет RunSimulation");
        return res;
    }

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

    S4Vec2Int actP = ctx.units[ctx.activeIdx].pos;
    if (ctx.canReuseClone && ctx.m_ballGetPos) {
        evaluateAngle(&ctx, atan2((double)(-actP.y), (double)(-actP.x)), NULL);
        void *uA[1] = { scene };
        callCached(ctx.m_sceneUpdateClone, ctx.reusableClone, uA, NULL);
        void *bAfter = callCached(ctx.m_sceneGetActor, ctx.reusableClone, idArg0, NULL);
        BOOL okP = NO;
        void *rp = bAfter ? callCached(ctx.m_ballGetPos, bAfter, NULL, &okP) : NULL;
        if (!okP || !rp) {
            ctx.canReuseClone = NO;
        } else {
            S4Vec2Int pr = *(S4Vec2Int *)gApi.unbox(rp);
            if (abs(pr.x - actP.x) > 4 || abs(pr.y - actP.y) > 4) ctx.canReuseClone = NO;
        }
    }

    // === ЭТАП 1: ТОТАЛЬНЫЙ 360° ПРОЧЁС КАЖДЫЙ 1.0° (360 ЛУЧЕЙ!) + БИЛЬЯРДНЫЕ УГЛЫ ===
    double candAngles[520];
    int nCand = 0;

    double effW = ctx.arenaHalfW - (double)ctx.units[ctx.activeIdx].radius;
    double effH = ctx.arenaHalfH - (double)ctx.units[ctx.activeIdx].radius;
    for (int e = 0; e < ctx.unitCount; e++) {
        if (!ctx.units[e].isEnemy || !ctx.units[e].alive) continue;
        double ex = (double)ctx.units[e].pos.x, ey = (double)ctx.units[e].pos.y;
        double aE = atan2(ey - (double)actP.y, ex - (double)actP.x);
        addUniqueAngle(candAngles, &nCand, 520, aE, 0.009);
        addUniqueAngle(candAngles, &nCand, 520, aE + 2.5 * M_PI / 180.0, 0.009);
        addUniqueAngle(candAngles, &nCand, 520, aE - 2.5 * M_PI / 180.0, 0.009);

        // Зеркальные рикошеты от 4 стен
        double mx[4] = { -2.0 * effW - ex, 2.0 * effW - ex, ex, ex };
        double my[4] = { ey, ey, -2.0 * effH - ey, 2.0 * effH - ey };
        for (int w = 0; w < 4; w++) {
            addUniqueAngle(candAngles, &nCand, 520, atan2(my[w] - (double)actP.y, mx[w] - (double)actP.x), 0.009);
        }

        // Толкнуть врага в союзника
        double hitDE = (double)(ctx.units[ctx.activeIdx].radius + ctx.units[e].radius);
        for (int a = 0; a < ctx.unitCount; a++) {
            if (!ctx.units[a].isAlly || !ctx.units[a].alive || a == ctx.activeIdx) continue;
            double dx = (double)ctx.units[a].pos.x - ex;
            double dy = (double)ctx.units[a].pos.y - ey;
            double d = hypot(dx, dy);
            if (d > 10.0) {
                double gx = ex - (dx / d) * hitDE, gy = ey - (dy / d) * hitDE;
                addUniqueAngle(candAngles, &nCand, 520, atan2(gy - (double)actP.y, gx - (double)actP.x), 0.009);
            }
        }
    }
    // Запустить союзника во врага (Ассасин / Мыши / Варвар / любой союзник!)
    for (int a = 0; a < ctx.unitCount; a++) {
        if (!ctx.units[a].isAlly || !ctx.units[a].alive || a == ctx.activeIdx) continue;
        double ax = (double)ctx.units[a].pos.x, ay = (double)ctx.units[a].pos.y;
        addUniqueAngle(candAngles, &nCand, 520, atan2(ay - (double)actP.y, ax - (double)actP.x), 0.009);
        double hitDA = (double)(ctx.units[ctx.activeIdx].radius + ctx.units[a].radius);
        for (int e = 0; e < ctx.unitCount; e++) {
            if (!ctx.units[e].isEnemy || !ctx.units[e].alive) continue;
            double dx = (double)ctx.units[e].pos.x - ax;
            double dy = (double)ctx.units[e].pos.y - ay;
            double d = hypot(dx, dy);
            if (d > 10.0) {
                double gx = ax - (dx / d) * hitDA, gy = ay - (dy / d) * hitDA;
                addUniqueAngle(candAngles, &nCand, 520, atan2(gy - (double)actP.y, gx - (double)actP.x), 0.009);
            }
        }
    }
    // Полный круг 360° каждый 1.0°!
    for (int deg = 0; deg < 360; deg++) {
        addUniqueAngle(candAngles, &nCand, 520, (double)deg * M_PI / 180.0, 0.009);
    }

    double topScores[12];
    double topAngles[12];
    for (int t = 0; t < 12; t++) { topScores[t] = -1e9; topAngles[t] = 0.0; }

    S4EvalOut bestEo = {0};
    bestEo.score = -1e9;
    double bestAngle = candAngles[0];
    int simCount = 0;

    for (int c = 0; c < nCand; c++) {
        if (c >= 360 && nowMs() - tStart > 680.0) break;
        S4EvalOut eo = evaluateAngle(&ctx, candAngles[c], NULL);
        simCount++;
        if (eo.score > bestEo.score) {
            bestEo = eo;
            bestAngle = candAngles[c];
        }
        for (int t = 0; t < 12; t++) {
            if (eo.score > topScores[t]) {
                BOOL near = NO;
                for (int prev = 0; prev < t; prev++) {
                    double diff = fabs(atan2(sin(candAngles[c] - topAngles[prev]), cos(candAngles[c] - topAngles[prev])));
                    if (diff < 0.045) { near = YES; break; }
                }
                if (!near) {
                    for (int s = 11; s > t; s--) { topScores[s] = topScores[s-1]; topAngles[s] = topAngles[s-1]; }
                    topScores[t] = eo.score;
                    topAngles[t] = candAngles[c];
                }
                break;
            }
        }
    }

    // === ЭТАП 2: ЗУМ ПО ТОП-12 ПИКАМ (±0.80°, ШАГ 0.16°) ===
    double stage2Angles[3] = { bestAngle, bestAngle, bestAngle };
    double stage2Scores[3] = { bestEo.score, -1e9, -1e9 };
    for (int t = 0; t < 12; t++) {
        if (topScores[t] <= -1e8) continue;
        for (int st = -5; st <= 5; st++) {
            if (st == 0) continue;
            if (nowMs() - tStart > 960.0) break;
            double ang = topAngles[t] + (double)st * (0.16 * M_PI / 180.0);
            S4EvalOut eo = evaluateAngle(&ctx, ang, NULL);
            simCount++;
            if (eo.score > bestEo.score) {
                bestEo = eo;
                bestAngle = ang;
            }
            for (int k = 0; k < 3; k++) {
                if (eo.score > stage2Scores[k]) {
                    BOOL near = NO;
                    for (int prev = 0; prev < k; prev++) {
                        if (fabs(atan2(sin(ang - stage2Angles[prev]), cos(ang - stage2Angles[prev]))) < 0.035) { near = YES; break; }
                    }
                    if (!near) {
                        for (int s = 2; s > k; s--) { stage2Scores[s] = stage2Scores[s-1]; stage2Angles[s] = stage2Angles[s-1]; }
                        stage2Scores[k] = eo.score;
                        stage2Angles[k] = ang;
                    }
                    break;
                }
            }
        }
    }

    // === ЭТАП 3: СВЕРХТОЧНЫЙ ЗУМ ПО ТОП-3 (±0.18°, ШАГ 0.03°) ===
    double stage3Angles[2] = { bestAngle, bestAngle };
    double stage3Scores[2] = { bestEo.score, -1e9 };
    for (int p = 0; p < 3; p++) {
        if (stage2Scores[p] <= -1e8) continue;
        if (p > 0 && stage2Scores[p] < stage2Scores[0] * 0.78) continue;
        for (int st = -6; st <= 6; st++) {
            if (nowMs() - tStart > 1140.0) break;
            double ang = stage2Angles[p] + (double)st * (0.03 * M_PI / 180.0);
            S4EvalOut eo = evaluateAngle(&ctx, ang, NULL);
            simCount++;
            if (eo.score > bestEo.score) {
                bestEo = eo;
                bestAngle = ang;
            }
            if (eo.score > stage3Scores[0]) {
                if (fabs(atan2(sin(ang - stage3Angles[0]), cos(ang - stage3Angles[0]))) > 0.025) {
                    stage3Scores[1] = stage3Scores[0]; stage3Angles[1] = stage3Angles[0];
                }
                stage3Scores[0] = eo.score; stage3Angles[0] = ang;
            } else if (eo.score > stage3Scores[1] &&
                       fabs(atan2(sin(ang - stage3Angles[0]), cos(ang - stage3Angles[0]))) > 0.025) {
                stage3Scores[1] = eo.score; stage3Angles[1] = ang;
            }
        }
    }

    // === ЭТАП 4: МИКРОСКОПИЧЕСКАЯ СТАБИЛИЗАЦИЯ (±0.06°, ШАГ 0.015°) ===
    double bestRobust = -1e9;
    int nFinalPeaks = (stage3Scores[1] > stage3Scores[0] * 0.85) ? 2 : 1;
    for (int p = 0; p < nFinalPeaks; p++) {
        double mAng[9];
        S4EvalOut mEo[9];
        int mCnt = 0;
        for (int st = -4; st <= 4; st++) {
            if (nowMs() - tStart > 1250.0) break;
            double ang = stage3Angles[p] + (double)st * (0.015 * M_PI / 180.0);
            mAng[mCnt] = ang;
            mEo[mCnt]  = evaluateAngle(&ctx, ang, NULL);
            simCount++;
            mCnt++;
        }
        for (int i = 0; i < mCnt; i++) {
            double l1 = (i > 0) ? mEo[i - 1].score : mEo[i].score;
            double r1 = (i + 1 < mCnt) ? mEo[i + 1].score : mEo[i].score;
            double minNb = fmin(l1, r1);
            // Ценим не хрупкий спайк, а надёжный удар с высоким уроном и у соседей ±0.015°!
            double robust = mEo[i].score * 0.52 + (l1 + r1) * 0.16 + minNb * 0.16;
            if (robust > bestRobust) {
                bestRobust = robust;
                bestEo = mEo[i];
                bestAngle = mAng[i];
            }
        }
    }

    S4EvalOut finalEo = evaluateAngle(&ctx, bestAngle, &res);

    if (ctx.reusableCloneID >= 0 && ctx.m_worldSceneRemove) {
        void *remArg[1] = { &ctx.reusableCloneID };
        callCached(ctx.m_worldSceneRemove, world, remArg, NULL);
    }
    if (ctx.reusableClone && ctx.m_sceneDestroy) {
        callCached(ctx.m_sceneDestroy, ctx.reusableClone, NULL, NULL);
    }
    free(ctx.posX);
    free(ctx.posY);

    res.ok = YES;
    res.bestAngle = bestAngle;
    res.bestScore = finalEo.score;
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
    snprintf(res.status, sizeof(res.status), "%s | Уб:%d Ур:%d Х:%d С:%d | %dсл %.0fмс",
             ctx.units[ctx.activeIdx].key, finalEo.kills, finalEo.totalDmg, finalEo.enemyHits,
             finalEo.allyComboHits, simCount, elapsed);
    return res;
}

// ================= ЭМУЛЯЦИЯ СВЕРХТОЧНОГО СВАЙПА И ОВЕРЛЕЙ =================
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
@property (nonatomic, strong) CAShapeLayer *allyPathLayer;
@property (nonatomic, strong) CAShapeLayer *enemyPathLayer;
@property (nonatomic, strong) CAShapeLayer *dotLayer;
@property (nonatomic, strong) CAShapeLayer *killLayer;
@property (nonatomic, strong) CAShapeLayer *allyLayer;
@property (nonatomic, strong) UIButton *goBtn;
@property (nonatomic, strong) UIButton *lineBtn;
@property (nonatomic, strong) UIButton *cfgBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIButton *autoPlayBtn;
@property (nonatomic, weak) UIWindow *gameWindow;
@property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL autoPlay;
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

    self.enemyPathLayer = [CAShapeLayer layer];
    self.enemyPathLayer.fillColor = [UIColor clearColor].CGColor;
    self.enemyPathLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.55 blue:0.1 alpha:0.85].CGColor;
    self.enemyPathLayer.lineWidth = 2.2;
    self.enemyPathLayer.lineDashPattern = @[@5, @4];
    [self.overlay.layer addSublayer:self.enemyPathLayer];

    self.allyPathLayer = [CAShapeLayer layer];
    self.allyPathLayer.fillColor = [UIColor clearColor].CGColor;
    self.allyPathLayer.strokeColor = [UIColor colorWithRed:0.15 green:0.88 blue:1.0 alpha:0.9].CGColor;
    self.allyPathLayer.lineWidth = 2.6;
    self.allyPathLayer.lineDashPattern = @[@6, @3];
    [self.overlay.layer addSublayer:self.allyPathLayer];

    self.pathLayer = [CAShapeLayer layer];
    self.pathLayer.fillColor = [UIColor clearColor].CGColor;
    self.pathLayer.strokeColor = [UIColor colorWithRed:0.15 green:1.0 blue:0.35 alpha:0.96].CGColor;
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

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 284, 86, 270, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.84];
    self.statusLbl.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"GOD-AI v6 (Newton Exact)";
    [self.overlay addSubview:self.statusLbl];

    self.panel = [[UIView alloc] initWithFrame:CGRectMake(w - 210, 112, 196, 74)];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    self.panel.layer.cornerRadius = 12;
    self.panel.hidden = YES;
    [self.overlay addSubview:self.panel];

    self.autoPlayBtn = [self mkBtn:@"Авто-бой: ВЫКЛ" frame:CGRectMake(10, 10, 176, 28)
                               sel:@selector(toggleAutoPlay)
                                bg:[UIColor colorWithWhite:0.25 alpha:1.0]];
    [self.panel addSubview:self.autoPlayBtn];

    [self.panel addSubview:[self mkBtn:@"Скрыть линии" frame:CGRectMake(10, 44, 176, 22)
                                   sel:@selector(clearLines) bg:[UIColor colorWithWhite:0.18 alpha:1.0]]];

    [NSTimer scheduledTimerWithTimeInterval:0.8 repeats:YES block:^(NSTimer *t) {
        [self autoPlayTick];
    }];
}

- (void)togglePanel { self.panel.hidden = !self.panel.hidden; }
- (void)clearLines {
    self.pathLayer.path      = NULL;
    self.allyPathLayer.path  = NULL;
    self.enemyPathLayer.path = NULL;
    self.dotLayer.path       = NULL;
    self.killLayer.path      = NULL;
    self.allyLayer.path      = NULL;
}

- (void)toggleAutoPlay {
    self.autoPlay = !self.autoPlay;
    [self.autoPlayBtn setTitle:(self.autoPlay ? @"Авто-бой: ВКЛ" : @"Авто-бой: ВЫКЛ") forState:UIControlStateNormal];
    self.autoPlayBtn.backgroundColor = self.autoPlay
        ? [UIColor colorWithRed:0.82 green:0.32 blue:0.12 alpha:1.0]
        : [UIColor colorWithWhite:0.25 alpha:1.0];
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
    self.statusLbl.text = @"Ищу макс. урон 360°...";

    dispatch_async(dispatch_get_main_queue(), ^{
        S4MoveResult res = computeGodMove();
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
    UIBezierPath *bp  = [UIBezierPath bezierPath];
    UIBezierPath *abp = [UIBezierPath bezierPath];
    UIBezierPath *ebp = [UIBezierPath bezierPath];
    UIBezierPath *dp  = [UIBezierPath bezierPath];
    UIBezierPath *kp  = [UIBezierPath bezierPath];
    UIBezierPath *ap  = [UIBezierPath bezierPath];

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

    for (int s = 0; s < res.allyPathCount; s++) {
        int n = res.allyPathLens[s];
        if (n < 2) continue;
        for (int i = 0; i < n; i++) {
            CGPoint pt = physToScreen(proj, res.allyPaths[s][i]);
            if (i == 0) [abp moveToPoint:pt]; else [abp addLineToPoint:pt];
        }
    }
    for (int s = 0; s < res.enemyPathCount; s++) {
        int n = res.enemyPathLens[s];
        if (n < 2) continue;
        for (int i = 0; i < n; i++) {
            CGPoint pt = physToScreen(proj, res.enemyPaths[s][i]);
            if (i == 0) [ebp moveToPoint:pt]; else [ebp addLineToPoint:pt];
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

    self.pathLayer.path      = bp.CGPath;
    self.allyPathLayer.path  = abp.CGPath;
    self.enemyPathLayer.path = ebp.CGPath;
    self.dotLayer.path       = dp.CGPath;
    self.killLayer.path      = kp.CGPath;
    self.allyLayer.path      = ap.CGPath;
}

- (void)performPreciseSwipe:(S4MoveResult)res proj:(S4Proj)proj {
    UIView *targetView = self.gameView ?: [self findUnityViewIn:self.gameWindow] ?: self.gameWindow.rootViewController.view;
    if (!targetView) { self.busy = NO; return; }

    S4Vec2Int wStart = { 0, 0 };
    S4Vec2Int wEnd = {
        (int32_t)llround(-cos(res.bestAngle) * 1650.0),
        (int32_t)llround(-sin(res.bestAngle) * 1650.0)
    };
    CGPoint startPt = physToScreen(proj, wStart);
    CGPoint endPt   = physToScreen(proj, wEnd);

    CGRect b = self.gameWindow.bounds;
    double vx = (double)(endPt.x - startPt.x);
    double vy = (double)(endPt.y - startPt.y);
    double vLen = hypot(vx, vy);
    if (vLen < 60.0) {
        double flip = (res.ownerIdx == 1) ? -1.0 : 1.0;
        vx = -cos(res.bestAngle) * flip * 160.0;
        vy =  sin(res.bestAngle) * flip * 160.0;
        startPt = CGPointMake(b.size.width * 0.5, b.size.height * 0.50);
    } else if (vLen > 175.0) {
        double sc = 175.0 / vLen;
        vx *= sc; vy *= sc;
    }

    double minX = 22.0, maxX = (double)b.size.width - 22.0;
    double minY = 125.0, maxY = (double)b.size.height - 165.0;
    double sx = 1.0, sy = 1.0;
    if ((double)startPt.x + vx < minX && vx < -1e-6) sx = (minX - (double)startPt.x) / vx;
    if ((double)startPt.x + vx > maxX && vx >  1e-6) sx = (maxX - (double)startPt.x) / vx;
    if ((double)startPt.y + vy < minY && vy < -1e-6) sy = (minY - (double)startPt.y) / vy;
    if ((double)startPt.y + vy > maxY && vy >  1e-6) sy = (maxY - (double)startPt.y) / vy;
    double scaleSafe = fmin(1.0, fmin(sx, sy));
    if (scaleSafe > 0.35 && scaleSafe < 1.0) {
        vx *= scaleSafe;
        vy *= scaleSafe;
    }
    endPt = CGPointMake(startPt.x + (CGFloat)vx, startPt.y + (CGFloat)vy);

    S4FakeTouch *t = [S4FakeTouch new];
    t.s4Win = self.gameWindow; t.s4View = targetView;
    t.s4Loc = startPt; t.s4Prev = startPt;
    t.s4Phase = UITouchPhaseBegan; t.s4Time = CACurrentMediaTime();

    NSSet *set = [NSSet setWithObject:t];
    S4FakeEvent *ev = [S4FakeEvent new];
    ev.s4Touches = set; ev.s4Time = t.s4Time;

    [targetView touchesBegan:set withEvent:ev];

    __block int step = 0;
    const int totalSteps = 18;
    [NSTimer scheduledTimerWithTimeInterval:0.016 repeats:YES block:^(NSTimer *timer) {
        step++;
        CGFloat f = (CGFloat)step / (CGFloat)totalSteps;
        t.s4Prev = t.s4Loc;
        t.s4Loc = CGPointMake(startPt.x + (endPt.x - startPt.x) * f,
                              startPt.y + (endPt.y - startPt.y) * f);
        t.s4Time = CACurrentMediaTime();
        ev.s4Time = t.s4Time;
        if (step < totalSteps) {
            t.s4Phase = UITouchPhaseMoved;
            [targetView touchesMoved:set withEvent:ev];
        } else {
            t.s4Phase = UITouchPhaseEnded;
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
    UIWindow *fallback = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
            if (!fallback) fallback = w;
        }
    }
    return fallback;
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
