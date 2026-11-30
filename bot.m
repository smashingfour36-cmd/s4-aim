#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach/mach_time.h>
#import <stdint.h>
#import <string.h>
#import <math.h>

typedef struct { int32_t x; int32_t y; } S4Vec2Int;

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

static struct {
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
    void *m_findObjByType;
    void *c_mtv;
    void *c_rmc;
    void *c_shotStart;
    void *m_shotCtor;
    void *c_vec2i;
    void *m_vec2iCtor;
    int32_t pMultMtv;
    int32_t pMultRmc;
} gA = {0};

static double nowMs(void) {
    static mach_timebase_info_data_t tb = {0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

static void *findImg(const char *dll) {
    void *dom = gA.domain_get();
    if (!dom) return NULL;
    size_t cnt = 0;
    void **asms = gA.get_assemblies(dom, &cnt);
    for (size_t i = 0; i < cnt; i++) {
        void *img = gA.asm_image(asms[i]);
        const char *nm = img ? gA.img_name(img) : NULL;
        if (nm && strcasecmp(nm, dll) == 0) return img;
    }
    return NULL;
}

static BOOL initApi(void) {
    if (gA.m_getEngine) return YES;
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
    gA.domain_get       = dlsym(h, "il2cpp_domain_get");
    gA.thread_attach    = dlsym(h, "il2cpp_thread_attach");
    gA.get_assemblies   = dlsym(h, "il2cpp_domain_get_assemblies");
    gA.asm_image        = dlsym(h, "il2cpp_assembly_get_image");
    gA.img_name         = dlsym(h, "il2cpp_image_get_name");
    gA.cls_from_name    = dlsym(h, "il2cpp_class_from_name");
    gA.obj_get_class    = dlsym(h, "il2cpp_object_get_class");
    gA.cls_get_name     = dlsym(h, "il2cpp_class_get_name");
    gA.cls_get_type     = dlsym(h, "il2cpp_class_get_type");
    gA.type_get_object  = dlsym(h, "il2cpp_type_get_object");
    gA.cls_get_method   = dlsym(h, "il2cpp_class_get_method_from_name");
    gA.cls_get_field    = dlsym(h, "il2cpp_class_get_field_from_name");
    gA.field_get_value  = dlsym(h, "il2cpp_field_get_value");
    gA.field_static_get = dlsym(h, "il2cpp_field_static_get_value");
    gA.invoke           = dlsym(h, "il2cpp_runtime_invoke");
    gA.unbox            = dlsym(h, "il2cpp_object_unbox");
    gA.object_new       = dlsym(h, "il2cpp_object_new");

    void *dom = gA.domain_get ? gA.domain_get() : NULL;
    if (dom && gA.thread_attach) gA.thread_attach(dom);

    void *core = findImg("Geewa.Playground.PoolTheFlag.FSM.CoreGame.dll");
    void *phx  = findImg("Geewa.Physics.Client.dll");
    void *ac   = findImg("Assembly-CSharp.dll");
    void *uc   = findImg("UnityEngine.CoreModule.dll");

    if (core) {
        void *c = gA.cls_from_name(core, "Geewa.Playground.PoolTheFlag.FSM.CoreGame.Impl", "CoreImplementation");
        if (c) gA.m_getEngine = gA.cls_get_method(c, "get_Engine", 0);
    }
    if (phx) {
        gA.c_shotStart = gA.cls_from_name(phx, "Geewa.Multiplayer.Rooms.Messages", "ShotStartDataBase");
        if (gA.c_shotStart) gA.m_shotCtor = gA.cls_get_method(gA.c_shotStart, ".ctor", 3);
        gA.c_vec2i = gA.cls_from_name(phx, "Geewa.Multiplayer.Maths", "Vector2iBase");
        if (gA.c_vec2i) gA.m_vec2iCtor = gA.cls_get_method(gA.c_vec2i, ".ctor", 2);
    }
    if (ac) {
        gA.c_mtv = gA.cls_from_name(ac, "Assets.Scripts.View.Match", "MatchTableView");
        gA.c_rmc = gA.cls_from_name(ac, "", "rMatchControlls");
        if (gA.c_mtv && gA.field_static_get) {
            void *f = gA.cls_get_field(gA.c_mtv, "POWER_MULTIPLICATOR");
            if (f) gA.field_static_get(f, &gA.pMultMtv);
        }
        if (gA.c_rmc && gA.field_static_get) {
            void *f = gA.cls_get_field(gA.c_rmc, "POWER_MULTIPLICATOR");
            if (f) gA.field_static_get(f, &gA.pMultRmc);
        }
    }
    if (uc) {
        void *oc = gA.cls_from_name(uc, "UnityEngine", "Object");
        if (oc) {
            gA.m_findObjByType = gA.cls_get_method(oc, "FindFirstObjectByType", 1);
            if (!gA.m_findObjByType) gA.m_findObjByType = gA.cls_get_method(oc, "FindObjectOfType", 1);
        }
    }
    return gA.m_getEngine != NULL;
}

static void *callM(void *obj, const char *name, int argc, void **args, const char **errCls) {
    if (errCls) *errCls = NULL;
    if (!obj) return NULL;
    void *c = gA.obj_get_class(obj);
    void *m = c ? gA.cls_get_method(c, name, argc) : NULL;
    if (!m) { if (errCls) *errCls = "NO_METHOD"; return NULL; }
    void *exc = NULL;
    void *r = gA.invoke(m, obj, args, &exc);
    if (exc) {
        if (errCls) *errCls = gA.cls_get_name(gA.obj_get_class(exc));
        return NULL;
    }
    return r;
}

static int32_t cInt(void *o, const char *n) { void *r = callM(o, n, 0, NULL, NULL); return r ? *(int32_t *)gA.unbox(r) : 0; }
static int16_t cI16(void *o, const char *n) { void *r = callM(o, n, 0, NULL, NULL); return r ? *(int16_t *)gA.unbox(r) : 0; }
static BOOL cBool(void *o, const char *n)   { void *r = callM(o, n, 0, NULL, NULL); return r ? (*(uint8_t *)gA.unbox(r) != 0) : NO; }
static S4Vec2Int cV2(void *o, const char *n){ S4Vec2Int z={0,0}; void *r = callM(o, n, 0, NULL, NULL); return r ? *(S4Vec2Int *)gA.unbox(r) : z; }

static void *fPtr(void *o, const char *n) {
    if (!o) return NULL;
    void *f = gA.cls_get_field(gA.obj_get_class(o), n);
    void *v = NULL;
    if (f) gA.field_get_value(o, f, &v);
    return v;
}

static NSString *sNS(void *so) {
    if (!so) return @"?";
    int32_t l = *(int32_t *)((uint8_t *)so + 0x10);
    if (l <= 0 || l > 96) return @"?";
    return [NSString stringWithCharacters:(const unichar *)((uint8_t *)so + 0x14) length:(NSUInteger)l];
}

static const char *clsName(void *o) {
    if (!o) return "NULL";
    return gA.cls_get_name(gA.obj_get_class(o));
}

@interface S4Pass : UIView
@end
@implementation S4Pass
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface S4Diag : NSObject
@property (nonatomic, strong) S4Pass *ov;
@property (nonatomic, strong) UIButton *btn;
@property (nonatomic, strong) UILabel *liveLbl;
@property (nonatomic, strong) UITextView *tv;
@property (nonatomic, strong) UIButton *xBtn;
@property (nonatomic, assign) int32_t maxPullMag;
@property (nonatomic, assign) S4Vec2Int lastPullVec;
@property (nonatomic, copy) NSString *ctrlFound;
@end

@implementation S4Diag
+ (instancetype)shared {
    static S4Diag *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [S4Diag new]; });
    return s;
}

- (void)attach:(UIWindow *)win {
    if (self.ov || !win) return;
    self.ov = [[S4Pass alloc] initWithFrame:win.bounds];
    self.ov.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.ov];

    CGFloat w = win.bounds.size.width;
    self.btn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.btn.frame = CGRectMake(w - 92, 52, 80, 30);
    [self.btn setTitle:@"DIAG" forState:UIControlStateNormal];
    [self.btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    self.btn.backgroundColor = [UIColor colorWithRed:0.9 green:0.35 blue:0.1 alpha:0.95];
    self.btn.layer.cornerRadius = 15;
    [self.btn addTarget:self action:@selector(runDiag) forControlEvents:UIControlEventTouchUpInside];
    [self.ov addSubview:self.btn];

    self.liveLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 52, w - 112, 30)];
    self.liveLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.82];
    self.liveLbl.textColor = [UIColor colorWithRed:1.0 green:0.9 blue:0.3 alpha:1.0];
    self.liveLbl.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    self.liveLbl.textAlignment = NSTextAlignmentCenter;
    self.liveLbl.layer.cornerRadius = 8;
    self.liveLbl.clipsToBounds = YES;
    self.liveLbl.text = @"Потяни рогатку 100%, потом жми DIAG";
    [self.ov addSubview:self.liveLbl];

    self.tv = [[UITextView alloc] initWithFrame:CGRectMake(8, 90, w - 16, 460)];
    self.tv.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.94];
    self.tv.textColor = [UIColor colorWithRed:0.4 green:1.0 blue:0.55 alpha:1.0];
    self.tv.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightRegular];
    self.tv.editable = NO;
    self.tv.layer.cornerRadius = 10;
    self.tv.hidden = YES;
    [self.ov addSubview:self.tv];

    self.xBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.xBtn.frame = CGRectMake(w - 38, 96, 26, 26);
    [self.xBtn setTitle:@"✕" forState:UIControlStateNormal];
    [self.xBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.xBtn.backgroundColor = [UIColor colorWithRed:0.8 green:0.2 blue:0.2 alpha:0.9];
    self.xBtn.layer.cornerRadius = 13;
    self.xBtn.hidden = YES;
    [self.xBtn addTarget:self action:@selector(hideTV) forControlEvents:UIControlEventTouchUpInside];
    [self.ov addSubview:self.xBtn];

    [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *t) {
        [self pollAimForce];
    }];
}

- (void)hideTV { self.tv.hidden = YES; self.xBtn.hidden = YES; }

- (void)pollAimForce {
    if (!initApi() || !gA.m_findObjByType || !gA.cls_get_type || !gA.type_get_object) return;
    void *clsArr[2] = { gA.c_rmc, gA.c_mtv };
    const char *names[2] = { "rMC", "MTV" };
    for (int i = 0; i < 2; i++) {
        if (!clsArr[i]) continue;
        void *t = gA.cls_get_type(clsArr[i]);
        void *st = t ? gA.type_get_object(t) : NULL;
        if (!st) continue;
        void *a[1] = { st };
        void *exc = NULL;
        void *ctrl = gA.invoke(gA.m_findObjByType, NULL, a, &exc);
        if (exc || !ctrl) continue;
        self.ctrlFound = [NSString stringWithUTF8String:names[i]];
        void *ti = fPtr(ctrl, "currentTurnInput");
        if (!ti) continue;
        S4Vec2Int fv = cV2(ti, "get_Force");
        int32_t mag = (int32_t)llround(hypot((double)fv.x, (double)fv.y));
        if (mag > 0) {
            self.lastPullVec = fv;
            if (mag > self.maxPullMag) self.maxPullMag = mag;
            self.liveLbl.text = [NSString stringWithFormat:@"%s F=(%d,%d) mag=%d max=%d",
                                 names[i], fv.x, fv.y, mag, self.maxPullMag];
        }
        return;
    }
}

- (void)runDiag {
    NSMutableString *o = [NSMutableString string];
    if (!initApi()) { [self show:@"NO IL2CPP"]; return; }

    void *exc = NULL;
    void *eng = gA.invoke(gA.m_getEngine, NULL, NULL, &exc);
    if (exc || !eng) { [self show:@"Engine=NULL (зайди в матч)"]; return; }

    void *rules = fPtr(eng, "rules");
    void *mm    = fPtr(eng, "matchModel");
    void *ts    = fPtr(eng, "turnState");
    void *dts   = fPtr(eng, "dummyTurnState");
    void *phx   = fPtr(eng, "physics");
    void *wld   = phx ? fPtr(phx, "world") : NULL;
    void *scn   = phx ? fPtr(phx, "scene") : NULL;
    void *uOn   = callM(eng, "get_UnitOnTurn", 0, NULL, NULL);

    [o appendFormat:@"ENG:%s rules:%s dts:%s\n", clsName(eng), clsName(rules), clsName(dts)];
    [o appendFormat:@"PMult MTV=%d RMC=%d | Ctrl=%@ MaxPull=%d (%d,%d)\n",
        gA.pMultMtv, gA.pMultRmc, self.ctrlFound ?: @"none",
        self.maxPullMag, self.lastPullVec.x, self.lastPullVec.y];

    void *tSetup = mm ? fPtr(mm, "tableSetup") : NULL;
    if (tSetup) {
        [o appendFormat:@"ARENA: %@ W=%d H=%d\n",
            sNS(callM(tSetup, "get_Key", 0, NULL, NULL)), cInt(tSetup, "get_Width"), cInt(tSetup, "get_Height")];
    }

    // 1. Все юниты (включая sharedObstacles / гриб / объекты арены!)
    int32_t uCnt = ts ? cInt(ts, "get_MatchUnitCount") : 0;
    int32_t actAid = -1;
    int16_t actUid = uOn ? cI16(uOn, "get_UnitIndex") : -1;
    [o appendFormat:@"--- UNITS (%d) active=#%d ---\n", uCnt, actUid];
    for (int32_t i = 0; i <= uCnt + 2 && i < 24; i++) {
        void *a[1] = { &i };
        void *u = callM(ts, "GetUnitAt", 1, a, NULL);
        if (!u) continue;
        int16_t uid = cI16(u, "get_UnitIndex");
        int16_t pid = cI16(u, "get_PlayerIndex");
        BOOL sh = cBool(u, "get_IsSharedUnit");
        BOOL pl = cBool(u, "get_IsPlayable");
        S4Vec2Int pos = cV2(u, "get_Position");
        int32_t uid32 = uid; void *ua[1] = { &uid32 };
        void *act = callM(ts, "GetUnitActor", 1, ua, NULL);
        int32_t aid = act ? cInt(act, "get_ID") : -1;
        int32_t cb  = act ? cInt(act, "get_CollisionBehaviour") : -1;
        if (uid == actUid) actAid = aid;
        [o appendFormat:@"#%d P%d %@ sh:%d pl:%d R:%d (%d,%d) act:%s id:%d cb:%d\n",
            uid, pid, sNS(callM(u, "get_Key", 0, NULL, NULL)), sh, pl,
            cInt(u, "get_Diameter")/2, pos.x, pos.y, clsName(act), aid, cb];
    }

    // 2. Статические и динамические акторы в Scene (покажет гриб/стены/триггеры!)
    if (scn) {
        void *stList = fPtr(scn, "staticActors");
        void *dyList = fPtr(scn, "dynamicActors");
        int32_t stN = stList ? cInt(stList, "get_Count") : 0;
        int32_t dyN = dyList ? cInt(dyList, "get_Count") : 0;
        [o appendFormat:@"--- SCENE static:%d dynamic:%d ---\n", stN, dyN];
        for (int32_t i = 0; i < stN && i < 10; i++) {
            void *ia[1] = { &i };
            void *ac = callM(stList, "get_Item", 1, ia, NULL);
            if (!ac) continue;
            void *col = fPtr(ac, "collider");
            [o appendFormat:@"ST[%d] %s id:%d cb:%d act:%d col:%s\n",
                i, clsName(ac), cInt(ac, "get_ID"), cInt(ac, "get_CollisionBehaviour"),
                cBool(ac, "get_IsActive"), clsName(col)];
        }
    }

    // 3. Тест World.RunSimulation (NULL коллбэки) на разных силах!
    if (wld && scn && uOn && actAid >= 0 && gA.object_new && gA.c_shotStart && gA.c_vec2i) {
        int32_t testF[3] = { 10000, 50000, self.maxPullMag > 100 ? self.maxPullMag : 100000 };
        [o appendString:@"--- RunSimulation TEST ---\n"];
        for (int ti = 0; ti < 3; ti++) {
            S4Vec2Int rawF = { 0, testF[ti] };
            void *tfa[2] = { &rawF, uOn };
            void *tfr = callM(eng, "TransformForce", 2, tfa, NULL);
            S4Vec2Int tf = tfr ? *(S4Vec2Int *)gA.unbox(tfr) : rawF;

            void *cl = callM(scn, "Clone", 0, NULL, NULL);
            if (!cl) { [o appendString:@"Clone=NULL\n"]; break; }
            if (!*(void **)((uint8_t *)cl + 0x70)) *(void **)((uint8_t *)cl + 0x70) = *(void **)((uint8_t *)scn + 0x70);

            void *addA[1] = { cl };
            const char *err1 = NULL, *err2 = NULL;
            void *idR = callM(wld, "SceneAdd", 1, addA, &err1);
            int32_t cid = idR ? *(int32_t *)gA.unbox(idR) : -1;

            void *dir = gA.object_new(gA.c_vec2i);
            void *spn = gA.object_new(gA.c_vec2i);
            void *ssd = gA.object_new(gA.c_shotStart);
            int32_t z = 0;
            if (gA.m_vec2iCtor) {
                void *va1[2] = { &tf.x, &tf.y }; gA.invoke(gA.m_vec2iCtor, dir, va1, &exc);
                void *va2[2] = { &z, &z };       gA.invoke(gA.m_vec2iCtor, spn, va2, &exc);
            }
            if (gA.m_shotCtor) {
                void *sa[3] = { dir, spn, &actAid }; gA.invoke(gA.m_shotCtor, ssd, sa, &exc);
            }

            void *idArg[1] = { &actAid };
            void *b0 = callM(cl, "GetActor", 1, idArg, NULL);
            S4Vec2Int p0 = b0 ? cV2(b0, "get_Position") : (S4Vec2Int){0,0};

            int32_t fps = 60;
            void *ra[6] = { &cid, &fps, ssd, NULL, NULL, NULL };
            double t0 = nowMs();
            void *sd = (cid >= 0) ? callM(wld, "RunSimulation", 6, ra, &err2) : NULL;
            double dt = nowMs() - t0;

            S4Vec2Int p1 = b0 ? cV2(b0, "get_Position") : (S4Vec2Int){0,0};
            int32_t evN = 0, simN = 0;
            if (sd) {
                void *el = *(void **)((uint8_t *)sd + 0x18);
                void *sl = *(void **)((uint8_t *)sd + 0x10);
                if (el) evN = cInt(el, "get_Count");
                if (sl) simN = cInt(sl, "get_Count");
            }
            [o appendFormat:@"F=%d->tf(%d,%d) %.1fms err=%s/%s ev=%d sim=%d d=%.0f\n",
                testF[ti], tf.x, tf.y, dt, err1?:"ok", err2?:"ok", evN, simN,
                hypot((double)(p1.x - p0.x), (double)(p1.y - p0.y))];

            if (cid >= 0) { void *rem[1] = { &cid }; callM(wld, "SceneRemove", 1, rem, NULL); }
            callM(cl, "Destroy", 0, NULL, NULL);
        }
    }

    [self show:o];
}

- (void)show:(NSString *)t {
    self.tv.text = t;
    self.tv.hidden = NO;
    self.xBtn.hidden = NO;
}
@end

static UIWindow *activeWin(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            if (w.isKeyWindow) return w;
            if (!fb) fb = w;
        }
    }
    return fb;
}

__attribute__((constructor))
static void initDiag(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            UIWindow *w = activeWin();
            if (w) { [[S4Diag shared] attach:w]; [t invalidate]; }
        }];
    });
}
