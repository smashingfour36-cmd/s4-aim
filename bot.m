#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <stdio.h>
#import <string.h>
#import <stdint.h>

typedef void *(*fn_domain_get)(void);
typedef void **(*fn_domain_get_assemblies)(void *domain, size_t *size);
typedef void *(*fn_assembly_get_image)(void *assembly);
typedef const char *(*fn_image_get_name)(void *image);
typedef size_t (*fn_image_get_class_count)(void *image);
typedef void *(*fn_image_get_class)(void *image, size_t index);
typedef const char *(*fn_class_get_name)(void *klass);
typedef const char *(*fn_class_get_namespace)(void *klass);
typedef void *(*fn_class_get_parent)(void *klass);
typedef void *(*fn_class_get_fields)(void *klass, void **iter);
typedef const char *(*fn_field_get_name)(void *field);
typedef size_t (*fn_field_get_offset)(void *field);
typedef int (*fn_field_get_flags)(void *field);
typedef void *(*fn_field_get_type)(void *field);
typedef void *(*fn_class_get_methods)(void *klass, void **iter);
typedef const char *(*fn_method_get_name)(void *method);
typedef uint32_t (*fn_method_get_param_count)(void *method);
typedef void *(*fn_method_get_param)(void *method, uint32_t index);
typedef const char *(*fn_method_get_param_name)(void *method, uint32_t index);
typedef void *(*fn_method_get_return_type)(void *method);
typedef uint32_t (*fn_method_get_flags)(void *method, uint32_t *iflags);
typedef void *(*fn_class_from_type)(void *type);

static void *findUnityHandle(void) {
    if (dlsym(RTLD_DEFAULT, "il2cpp_domain_get")) return RTLD_DEFAULT;
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "UnityFramework")) {
            void *h = dlopen(name, RTLD_LAZY | RTLD_NOLOAD);
            if (h && dlsym(h, "il2cpp_domain_get")) return h;
        }
    }
    return NULL;
}

static BOOL isSkippedAssembly(const char *name) {
    if (!name) return YES;
    static const char *prefixes[] = {
        "mscorlib", "netstandard", "System", "Mono.", "Microsoft.",
        "UnityEngine", "Unity.", "UnityEditor", "Newtonsoft", "Google",
        "Firebase", "Facebook", "AppsFlyer", "Adjust", "IronSource",
        "MaxSdk", "AppLovin", "Sentry", "DOTween", "TMPro", "Spine",
        "Zenject", "UniTask", "Cysharp", "Sirenix", "Protobuf",
        "BouncyCastle", "MessagePack", "OneSignal", "Helpshift",
        "GameAnalytics", "Amplitude", "Crashlytics", "Vungle",
        "AdMob", "Chartboost", "Fyber", "Tapjoy", "Pangle", "Mintegral",
        "InMobi", "BidMachine", "Yandex", "MyTracker", "Purchasing",
        "Cinemachine", "TextMeshPro", "I2", "Naughty", "SharpZip",
        "Ionic", "LitJson", "websocket", "WebSocket", "BestHTTP",
        "__Generated", NULL
    };
    for (int i = 0; prefixes[i]; i++) {
        if (strncasecmp(name, prefixes[i], strlen(prefixes[i])) == 0) return YES;
    }
    return NO;
}

static BOOL isSkippedNamespace(const char *ns) {
    if (!ns || !ns[0]) return NO;
    static const char *prefixes[] = {
        "System", "UnityEngine", "Unity.", "Microsoft", "Mono",
        "TMPro", "DG.Tweening", "Google", "Firebase", "Facebook",
        "AppsFlyer", "IronSource", "MaxSdk", "Sentry", "Newtonsoft",
        "Spine", "Zenject", "Cysharp", "BestHTTP", "LitJson", NULL
    };
    for (int i = 0; prefixes[i]; i++) {
        if (strncasecmp(ns, prefixes[i], strlen(prefixes[i])) == 0) return YES;
    }
    return NO;
}

static const char *safeTypeName(void *type, fn_class_from_type f_cft, fn_class_get_name f_cgn) {
    if (!type || !f_cft || !f_cgn) return "?";
    void *c = f_cft(type);
    if (!c) return "?";
    const char *n = f_cgn(c);
    return n ? n : "?";
}

@interface S4PassView : UIView
@end
@implementation S4PassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *hit = [super hitTest:p withEvent:e];
    return (hit == self) ? nil : hit;
}
@end

@interface S4RuntimeDumper : NSObject
@property (nonatomic, strong) S4PassView *overlay;
@property (nonatomic, strong) UIButton *dumpBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *gameWindow;
@property (nonatomic, copy) NSString *lastDumpPath;
@end

@implementation S4RuntimeDumper

+ (instancetype)shared {
    static S4RuntimeDumper *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [S4RuntimeDumper new]; });
    return inst;
}

- (void)attachToWindow:(UIWindow *)window {
    if (self.overlay || !window) return;
    self.gameWindow = window;

    self.overlay = [[S4PassView alloc] initWithFrame:window.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:self.overlay];

    CGFloat w = window.bounds.size.width;
    self.dumpBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.dumpBtn.frame = CGRectMake(w - 116, 56, 104, 34);
    [self.dumpBtn setTitle:@"DUMP S4" forState:UIControlStateNormal];
    [self.dumpBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.dumpBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    self.dumpBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.65 blue:0.28 alpha:0.95];
    self.dumpBtn.layer.cornerRadius = 17;
    [self.dumpBtn addTarget:self action:@selector(runDump) forControlEvents:UIControlEventTouchUpInside];
    [self.dumpBtn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panBtn:)]];
    [self.overlay addSubview:self.dumpBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 186, 94, 174, 24)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.82];
    self.statusLbl.textColor = [UIColor colorWithRed:0.4 green:1.0 blue:0.55 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"Жми в меню игры";
    [self.overlay addSubview:self.statusLbl];
}

- (void)panBtn:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.overlay];
    self.dumpBtn.center = p;
    self.statusLbl.center = CGPointMake(p.x, p.y + 32);
}

- (void)shareFileAtPath:(NSString *)path {
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    avc.popoverPresentationController.sourceView = self.dumpBtn;
    avc.popoverPresentationController.sourceRect = self.dumpBtn.bounds;

    UIViewController *vc = self.gameWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (vc) [vc presentViewController:avc animated:YES completion:nil];
}

- (void)runDump {
    if (self.lastDumpPath && [[NSFileManager defaultManager] fileExistsAtPath:self.lastDumpPath]) {
        [self shareFileAtPath:self.lastDumpPath];
        return;
    }

    void *h = findUnityHandle();
    if (!h) {
        self.statusLbl.text = @"UnityFramework не найден";
        return;
    }

    fn_domain_get            f_domain_get     = dlsym(h, "il2cpp_domain_get");
    fn_domain_get_assemblies f_get_assemblies = dlsym(h, "il2cpp_domain_get_assemblies");
    fn_assembly_get_image    f_asm_image      = dlsym(h, "il2cpp_assembly_get_image");
    fn_image_get_name        f_img_name       = dlsym(h, "il2cpp_image_get_name");
    fn_image_get_class_count f_img_cls_cnt    = dlsym(h, "il2cpp_image_get_class_count");
    fn_image_get_class       f_img_cls        = dlsym(h, "il2cpp_image_get_class");
    fn_class_get_name        f_cls_name       = dlsym(h, "il2cpp_class_get_name");
    fn_class_get_namespace   f_cls_ns         = dlsym(h, "il2cpp_class_get_namespace");
    fn_class_get_parent      f_cls_parent     = dlsym(h, "il2cpp_class_get_parent");
    fn_class_get_fields      f_cls_fields     = dlsym(h, "il2cpp_class_get_fields");
    fn_field_get_name        f_fld_name       = dlsym(h, "il2cpp_field_get_name");
    fn_field_get_offset      f_fld_offset     = dlsym(h, "il2cpp_field_get_offset");
    fn_field_get_flags       f_fld_flags      = dlsym(h, "il2cpp_field_get_flags");
    fn_field_get_type        f_fld_type       = dlsym(h, "il2cpp_field_get_type");
    fn_class_get_methods     f_cls_methods    = dlsym(h, "il2cpp_class_get_methods");
    fn_method_get_name       f_mth_name       = dlsym(h, "il2cpp_method_get_name");
    fn_method_get_param_count f_mth_pcnt      = dlsym(h, "il2cpp_method_get_param_count");
    fn_method_get_param      f_mth_param      = dlsym(h, "il2cpp_method_get_param");
    fn_method_get_param_name f_mth_pname      = dlsym(h, "il2cpp_method_get_param_name");
    fn_method_get_return_type f_mth_ret       = dlsym(h, "il2cpp_method_get_return_type");
    fn_method_get_flags      f_mth_flags      = dlsym(h, "il2cpp_method_get_flags");
    fn_class_from_type       f_cls_from_type  = dlsym(h, "il2cpp_class_from_type");

    if (!f_domain_get || !f_get_assemblies || !f_asm_image || !f_img_cls_cnt || !f_img_cls) {
        self.statusLbl.text = @"Нет IL2CPP API";
        return;
    }

    void *domain = f_domain_get();
    if (!domain) {
        self.statusLbl.text = @"Domain = NULL";
        return;
    }

    size_t asmCount = 0;
    void **asms = f_get_assemblies(domain, &asmCount);
    if (!asms || asmCount == 0) {
        self.statusLbl.text = @"0 сборок";
        return;
    }

    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *outPath = [docs stringByAppendingPathComponent:@"s4_dump.txt"];
    FILE *fp = fopen(outPath.UTF8String, "w");
    if (!fp) {
        self.statusLbl.text = @"Ошибка файла";
        return;
    }

    fprintf(fp, "=== ALL ASSEMBLIES (%zu) ===\n", asmCount);
    for (size_t i = 0; i < asmCount; i++) {
        void *img = f_asm_image(asms[i]);
        if (!img) continue;
        const char *iname = f_img_name ? f_img_name(img) : "?";
        size_t ccnt = f_img_cls_cnt(img);
        fprintf(fp, "  [%zu] %s (%zu classes)%s\n", i, iname ? iname : "?", ccnt,
                isSkippedAssembly(iname) ? " [SKIP]" : " [DUMP]");
    }
    fprintf(fp, "\n");

    int dumpedClasses = 0;
    for (size_t i = 0; i < asmCount; i++) {
        void *img = f_asm_image(asms[i]);
        if (!img) continue;
        const char *iname = f_img_name ? f_img_name(img) : "?";
        if (isSkippedAssembly(iname)) continue;

        size_t ccnt = f_img_cls_cnt(img);
        fprintf(fp, "================ ASSEMBLY: %s (%zu) ================\n", iname, ccnt);

        for (size_t ci = 0; ci < ccnt; ci++) {
            void *klass = f_img_cls(img, ci);
            if (!klass) continue;
            const char *cname = f_cls_name ? f_cls_name(klass) : NULL;
            if (!cname || cname[0] == '<') continue;
            const char *ns = f_cls_ns ? f_cls_ns(klass) : "";
            if (isSkippedNamespace(ns)) continue;

            void *parent = f_cls_parent ? f_cls_parent(klass) : NULL;
            const char *pname = (parent && f_cls_name) ? f_cls_name(parent) : NULL;

            if (ns && ns[0]) fprintf(fp, "\nclass %s.%s", ns, cname);
            else             fprintf(fp, "\nclass %s", cname);
            if (pname && strcmp(pname, "Object") != 0) fprintf(fp, " : %s", pname);
            fprintf(fp, "\n{\n");

            if (f_cls_fields && f_fld_name && f_fld_offset) {
                void *iter = NULL;
                void *fld = NULL;
                while ((fld = f_cls_fields(klass, &iter)) != NULL) {
                    const char *fn = f_fld_name(fld);
                    if (!fn) continue;
                    int flg = f_fld_flags ? f_fld_flags(fld) : 0;
                    int isStatic = (flg & 0x0010) != 0;
                    size_t off = f_fld_offset(fld);
                    const char *ft = safeTypeName(f_fld_type ? f_fld_type(fld) : NULL, f_cls_from_type, f_cls_name);
                    fprintf(fp, "  %s%s %s; // 0x%zX\n", isStatic ? "static " : "", ft, fn, off);
                }
            }

            if (f_cls_methods && f_mth_name) {
                void *iter = NULL;
                void *mth = NULL;
                while ((mth = f_cls_methods(klass, &iter)) != NULL) {
                    const char *mn = f_mth_name(mth);
                    if (!mn || mn[0] == '<') continue;
                    uint32_t iflags = 0;
                    uint32_t mflg = f_mth_flags ? f_mth_flags(mth, &iflags) : 0;
                    int isStatic = (mflg & 0x0010) != 0;
                    const char *rt = safeTypeName(f_mth_ret ? f_mth_ret(mth) : NULL, f_cls_from_type, f_cls_name);
                    uint32_t pcnt = f_mth_pcnt ? f_mth_pcnt(mth) : 0;

                    fprintf(fp, "  %s%s %s(", isStatic ? "static " : "", rt, mn);
                    for (uint32_t p = 0; p < pcnt; p++) {
                        const char *pt = safeTypeName(f_mth_param ? f_mth_param(mth, p) : NULL, f_cls_from_type, f_cls_name);
                        const char *pn = f_mth_pname ? f_mth_pname(mth, p) : NULL;
                        if (p > 0) fprintf(fp, ", ");
                        if (pn && pn[0]) fprintf(fp, "%s %s", pt, pn);
                        else             fprintf(fp, "%s", pt);
                    }
                    fprintf(fp, ");\n");
                }
            }

            fprintf(fp, "}\n");
            dumpedClasses++;
        }
    }

    long bytes = ftell(fp);
    fclose(fp);

    self.lastDumpPath = outPath;
    self.statusLbl.text = [NSString stringWithFormat:@"OK: %d кл (%.1f МБ)", dumpedClasses, (double)bytes / (1024.0 * 1024.0)];
    [self.dumpBtn setTitle:@"ОТПРАВИТЬ" forState:UIControlStateNormal];
    [self shareFileAtPath:outPath];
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
static void initS4Dumper(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIWindow *w = getActiveWindow();
            if (w) {
                [[S4RuntimeDumper shared] attachToWindow:w];
                [timer invalidate];
            }
        }];
    });
}
