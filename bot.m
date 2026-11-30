#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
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
typedef void *(*fn_cls_get_method)(void *klass, const char *name, int argsCount);
typedef void *(*fn_cls_get_field)(void *klass, const char *name);
typedef void (*fn_field_get_value)(void *obj, void *field, void *value);
typedef void *(*fn_runtime_invoke)(void *method, void *obj, void **params, void **exc);
typedef void *(*fn_object_unbox)(void *obj);

typedef struct {
    void *h;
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
    fn_runtime_invoke invoke;
    fn_object_unbox unbox;
} IL2API;

static IL2API gApi = {0};

static BOOL initIL2API(void) {
    if (gApi.domain_get) return YES;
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
    gApi.h = h;
    gApi.domain_get     = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach  = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image      = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name       = dlsym(h, "il2cpp_image_get_name");
    gApi.cls_from_name  = dlsym(h, "il2cpp_class_from_name");
    gApi.obj_get_class  = dlsym(h, "il2cpp_object_get_class");
    gApi.cls_get_method = dlsym(h, "il2cpp_class_get_method_from_name");
    gApi.cls_get_field  = dlsym(h, "il2cpp_class_get_field_from_name");
    gApi.field_get_value= dlsym(h, "il2cpp_field_get_value");
    gApi.invoke         = dlsym(h, "il2cpp_runtime_invoke");
    gApi.unbox          = dlsym(h, "il2cpp_object_unbox");
    return (gApi.domain_get && gApi.get_assemblies && gApi.asm_image &&
            gApi.cls_from_name && gApi.obj_get_class && gApi.cls_get_method &&
            gApi.invoke && gApi.unbox);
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

static NSString *il2StrToNS(void *strObj) {
    if (!strObj) return @"?";
    int32_t len = *(int32_t *)((uint8_t *)strObj + 0x10);
    if (len <= 0 || len > 128) return @"?";
    const unichar *chars = (const unichar *)((uint8_t *)strObj + 0x14);
    return [NSString stringWithCharacters:chars length:(NSUInteger)len];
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

static int32_t readFieldInt32(void *obj, const char *fname) {
    if (!obj || !gApi.cls_get_field || !gApi.field_get_value) return 0;
    void *cls = gApi.obj_get_class(obj);
    void *f = cls ? gApi.cls_get_field(cls, fname) : NULL;
    if (!f) return 0;
    int32_t val = 0;
    gApi.field_get_value(obj, f, &val);
    return val;
}

static double nowMs(void) {
    static mach_timebase_info_data_t tb = {0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

@interface S4PassView : UIView
@end
@implementation S4PassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *hit = [super hitTest:p withEvent:e];
    return (hit == self) ? nil : hit;
}
@end

@interface S4LiveProbe : NSObject
@property (nonatomic, strong) S4PassView *overlay;
@property (nonatomic, strong) UIButton *scanBtn;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, strong) UIButton *closeBtn;
@property (nonatomic, weak) UIWindow *gameWindow;
@end

@implementation S4LiveProbe

+ (instancetype)shared {
    static S4LiveProbe *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [S4LiveProbe new]; });
    return inst;
}

- (void)attachToWindow:(UIWindow *)window {
    if (self.overlay || !window) return;
    self.gameWindow = window;

    self.overlay = [[S4PassView alloc] initWithFrame:window.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:self.overlay];

    CGFloat w = window.bounds.size.width;
    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scanBtn.frame = CGRectMake(w - 94, 56, 82, 32);
    [self.scanBtn setTitle:@"SCAN" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    self.scanBtn.backgroundColor = [UIColor colorWithRed:0.1 green:0.68 blue:0.28 alpha:0.95];
    self.scanBtn.layer.cornerRadius = 16;
    [self.scanBtn addTarget:self action:@selector(runProbe) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.scanBtn];

    self.logView = [[UITextView alloc] initWithFrame:CGRectMake(10, 96, w - 20, 390)];
    self.logView.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.92];
    self.logView.textColor = [UIColor colorWithRed:0.35 green:1.0 blue:0.5 alpha:1.0];
    self.logView.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.logView.editable = NO;
    self.logView.layer.cornerRadius = 10;
    self.logView.hidden = YES;
    [self.overlay addSubview:self.logView];

    self.closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.closeBtn.frame = CGRectMake(w - 42, 102, 26, 26);
    [self.closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [self.closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.closeBtn.backgroundColor = [UIColor colorWithRed:0.8 green:0.2 blue:0.2 alpha:0.9];
    self.closeBtn.layer.cornerRadius = 13;
    self.closeBtn.hidden = YES;
    [self.closeBtn addTarget:self action:@selector(hideLog) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.closeBtn];
}

- (void)hideLog {
    self.logView.hidden = YES;
    self.closeBtn.hidden = YES;
}

- (void)runProbe {
    NSMutableString *out = [NSMutableString string];
    if (!initIL2API()) {
        [out appendString:@"ERR: IL2CPP API not found\n"];
        [self showLog:out];
        return;
    }

    void *dom = gApi.domain_get();
    if (dom && gApi.thread_attach) gApi.thread_attach(dom);

    void *coreImg = findImage("Geewa.Playground.PoolTheFlag.FSM.CoreGame.dll");
    if (!coreImg) {
        [out appendString:@"ERR: FSM.CoreGame.dll not found\n"];
        [self showLog:out];
        return;
    }

    void *coreCls = gApi.cls_from_name(coreImg, "Geewa.Playground.PoolTheFlag.FSM.CoreGame.Impl", "CoreImplementation");
    void *getEngM = coreCls ? gApi.cls_get_method(coreCls, "get_Engine", 0) : NULL;
    if (!getEngM) {
        [out appendString:@"ERR: CoreImplementation.get_Engine not found\n"];
        [self showLog:out];
        return;
    }

    void *exc = NULL;
    void *engine = gApi.invoke(getEngM, NULL, NULL, &exc);
    if (exc || !engine) {
        [out appendFormat:@"Engine=NULL (зайди в матч и жми SCAN)\n"];
        [self showLog:out];
        return;
    }

    int16_t ownerIdx = callInt16(engine, "get_OwnerIndex");
    BOOL isMyTurn = callBool(engine, "get_IsOwnerOnTurn");
    int32_t powerCoef = readFieldInt32(engine, "powerCoef");
    void *unitOnTurn = callM(engine, "get_UnitOnTurn", 0, NULL, NULL);
    int16_t activeUIdx = unitOnTurn ? callInt16(unitOnTurn, "get_UnitIndex") : -1;
    NSString *activeKey = unitOnTurn ? il2StrToNS(callM(unitOnTurn, "get_Key", 0, NULL, NULL)) : @"none";

    [out appendFormat:@"ENGINE OK! owner=%d myTurn=%d pCoef=%d\n", ownerIdx, isMyTurn, powerCoef];
    [out appendFormat:@"ACTIVE: #%d %@\n", activeUIdx, activeKey];

    void *turnState = readFieldPtr(engine, "turnState");
    void *physics = readFieldPtr(engine, "physics");
    void *scene = physics ? readFieldPtr(physics, "scene") : NULL;
    [out appendFormat:@"turnState=%p scene=%p\n", turnState, scene];

    int32_t uCount = turnState ? callInt(turnState, "get_MatchUnitCount") : 0;
    [out appendFormat:@"--- UNITS (%d) ---\n", uCount];

    int32_t activeActorID = -1;
    for (int32_t i = 0; i < uCount && i < 20; i++) {
        void *arg[1] = { &i };
        void *u = callM(turnState, "GetUnitAt", 1, arg, NULL);
        if (!u) continue;
        int16_t pid = callInt16(u, "get_PlayerIndex");
        int16_t uid = callInt16(u, "get_UnitIndex");
        NSString *key = il2StrToNS(callM(u, "get_Key", 0, NULL, NULL));
        int32_t hp = callInt(u, "get_Health");
        int32_t maxHp = callInt(u, "get_TotalHealth");
        int32_t dmg = callInt(u, "get_Damage");
        int32_t mass = callInt(u, "get_Mass");
        int32_t diam = callInt(u, "get_Diameter");
        int32_t pwr = callInt(u, "get_Power");
        BOOL alive = callBool(u, "get_IsAlive");
        S4Vec2Int pos = callVec2(u, "get_Position");

        int32_t uid32 = uid;
        void *aArg[1] = { &uid32 };
        void *actor = callM(turnState, "GetUnitActor", 1, aArg, NULL);
        int32_t aid = actor ? callInt(actor, "get_ID") : -1;
        if (uid == activeUIdx) activeActorID = aid;

        [out appendFormat:@"#%d P%d %@ %s HP:%d/%d D:%d M:%d R:%d Pw:%d (%d,%d) a:%d\n",
            uid, pid, key, alive ? "OK" : "X", hp, maxHp, dmg, mass, diam/2, pwr, pos.x, pos.y, aid];
    }

    // Тест TransformForce + клонирования сцены + 120 шагов родной физики
    if (scene && unitOnTurn && activeActorID >= 0) {
        S4Vec2Int rawF = { 0, 10000 };
        void *tfArgs[2] = { &rawF, unitOnTurn };
        BOOL tfOk = NO;
        void *tfRet = callM(engine, "TransformForce", 2, tfArgs, &tfOk);
        S4Vec2Int tf = (tfOk && tfRet) ? *(S4Vec2Int *)gApi.unbox(tfRet) : rawF;
        [out appendFormat:@"\nTransformForce(0,10000) -> (%d,%d) ok=%d\n", tf.x, tf.y, tfOk];

        double t0 = nowMs();
        void *cloned = callM(scene, "Clone", 0, NULL, NULL);
        double tClone = nowMs() - t0;

        if (cloned) {
            void *idArg[1] = { &activeActorID };
            void *ball = callM(cloned, "GetActor", 1, idArg, NULL);
            if (ball) {
                S4Vec2Int p0 = callVec2(ball, "get_Position");
                S4Vec2Int vel = (tf.x != 0 || tf.y != 0) ? tf : (S4Vec2Int){ 0, 40000 };
                void *vArg[1] = { &vel };
                BOOL svOk = NO;
                callM(ball, "set_Velocity", 1, vArg, &svOk);
                // На всякий случай сбрасываем isSleeping (+0x7C)
                *(uint8_t *)((uint8_t *)ball + 0x7C) = 0;

                int32_t fps = 60; uint8_t b0 = 0, b1 = 0;
                void *stArgs[3] = { &fps, &b0, &b1 };
                int totalEv = 0;
                double tSim0 = nowMs();
                for (int s = 0; s < 120; s++) {
                    callM(cloned, "Step", 3, stArgs, NULL);
                    void *evList = callM(cloned, "GetLastEvents", 0, NULL, NULL);
                    if (evList) totalEv += callInt(evList, "get_Count");
                    callM(cloned, "ClearLastEvents", 0, NULL, NULL);
                }
                double tSim = nowMs() - tSim0;
                S4Vec2Int p1 = callVec2(ball, "get_Position");
                [out appendFormat:@"CLONE OK! clone=%.2fms sim120=%.2fms sv=%d\n", tClone, tSim, svOk];
                [out appendFormat:@"BALL (%d,%d) -> (%d,%d) ev=%d\n", p0.x, p0.y, p1.x, p1.y, totalEv];
            } else {
                [out appendString:@"ERR: cloned.GetActor returned NULL\n"];
            }
            callM(cloned, "Destroy", 0, NULL, NULL);
        } else {
            [out appendString:@"ERR: scene.Clone() returned NULL\n"];
        }
    }

    [self showLog:out];
}

- (void)showLog:(NSString *)text {
    self.logView.text = text;
    self.logView.hidden = NO;
    self.closeBtn.hidden = NO;
}

@end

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
static void initS4Probe(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIWindow *w = getActiveWindow();
            if (w) { [[S4LiveProbe shared] attachToWindow:w]; [timer invalidate]; }
        }];
    });
}
