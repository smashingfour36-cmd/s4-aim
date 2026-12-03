#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

// ================= IL2CPP RUNTIME DUMPER + DIAGNOSTICS v2 (MilkChoco iOS) =================
typedef void *(*fn_domain_get)(void);
typedef void *(*fn_thread_attach)(void *domain);
typedef void **(*fn_domain_get_assemblies)(void *domain, size_t *size);
typedef void *(*fn_assembly_get_image)(void *assembly);
typedef const char *(*fn_image_get_name)(void *image);
typedef size_t (*fn_image_get_class_count)(void *image);
typedef void *(*fn_image_get_class)(void *image, size_t index);
typedef const char *(*fn_cls_get_name)(void *klass);
typedef const char *(*fn_cls_get_namespace)(void *klass);
typedef void *(*fn_cls_get_parent)(void *klass);
typedef void *(*fn_cls_get_fields)(void *klass, void **iter);
typedef const char *(*fn_field_get_name)(void *field);
typedef size_t (*fn_field_get_offset)(void *field);
typedef void *(*fn_field_get_type)(void *field);
typedef int (*fn_field_get_flags)(void *field);
typedef void *(*fn_cls_get_methods)(void *klass, void **iter);
typedef const char *(*fn_method_get_name)(void *method);
typedef void *(*fn_method_get_return_type)(void *method);
typedef uint32_t (*fn_method_get_param_count)(void *method);
typedef void *(*fn_method_get_param)(void *method, uint32_t index);
typedef uint32_t (*fn_method_get_flags)(void *method, uint32_t *iflags);
typedef void *(*fn_cls_from_type)(void *type);

static struct {
    fn_domain_get domain_get;
    fn_thread_attach thread_attach;
    fn_domain_get_assemblies get_assemblies;
    fn_assembly_get_image asm_image;
    fn_image_get_name img_name;
    fn_image_get_class_count img_cls_count;
    fn_image_get_class img_cls;
    fn_cls_get_name cls_name;
    fn_cls_get_namespace cls_ns;
    fn_cls_get_parent cls_parent;
    fn_cls_get_fields cls_fields;
    fn_field_get_name field_name;
    fn_field_get_offset field_offset;
    fn_field_get_type field_type;
    fn_field_get_flags field_flags;
    fn_cls_get_methods cls_methods;
    fn_method_get_name method_name;
    fn_method_get_return_type method_ret;
    fn_method_get_param_count method_pcnt;
    fn_method_get_param method_param;
    fn_method_get_flags method_flags;
    fn_cls_from_type cls_from_type;
    char foundInImage[256];
    BOOL loaded;
} gDumpApi = {0};

static BOOL isSystemImagePath(const char *nm) {
    if (!nm) return YES;
    return (strncmp(nm, "/System/", 8) == 0 ||
            strncmp(nm, "/usr/lib/", 9) == 0 ||
            strncmp(nm, "/Developer/", 11) == 0);
}

static void *findHandleWithSymbol(const char *symName, char *outImageName, size_t outMax) {
    if (outImageName && outMax > 0) outImageName[0] = 0;

    if (dlsym(RTLD_DEFAULT, symName)) {
        if (outImageName && outMax > 0) snprintf(outImageName, outMax, "RTLD_DEFAULT");
        return RTLD_DEFAULT;
    }
    void *mainH = dlopen(NULL, RTLD_LAZY);
    if (mainH && dlsym(mainH, symName)) {
        if (outImageName && outMax > 0) snprintf(outImageName, outMax, "MAIN_EXEC");
        return mainH;
    }
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm || isSystemImagePath(nm)) continue;
        void *c = dlopen(nm, RTLD_LAZY | RTLD_NOLOAD);
        if (c && dlsym(c, symName)) {
            if (outImageName && outMax > 0) snprintf(outImageName, outMax, "%s", nm);
            return c;
        }
    }
    return NULL;
}

static BOOL initDumperAPI(void) {
    if (gDumpApi.loaded) return YES;
    void *h = findHandleWithSymbol("il2cpp_domain_get", gDumpApi.foundInImage, sizeof(gDumpApi.foundInImage));
    if (!h) return NO;

    gDumpApi.domain_get     = dlsym(h, "il2cpp_domain_get");
    gDumpApi.thread_attach  = dlsym(h, "il2cpp_thread_attach");
    gDumpApi.get_assemblies = dlsym(h, "il2cpp_domain_get_assemblies");
    gDumpApi.asm_image      = dlsym(h, "il2cpp_assembly_get_image");
    gDumpApi.img_name       = dlsym(h, "il2cpp_image_get_name");
    gDumpApi.img_cls_count  = dlsym(h, "il2cpp_image_get_class_count");
    gDumpApi.img_cls        = dlsym(h, "il2cpp_image_get_class");
    gDumpApi.cls_name       = dlsym(h, "il2cpp_class_get_name");
    gDumpApi.cls_ns         = dlsym(h, "il2cpp_class_get_namespace");
    gDumpApi.cls_parent     = dlsym(h, "il2cpp_class_get_parent");
    gDumpApi.cls_fields     = dlsym(h, "il2cpp_class_get_fields");
    gDumpApi.field_name     = dlsym(h, "il2cpp_field_get_name");
    gDumpApi.field_offset   = dlsym(h, "il2cpp_field_get_offset");
    gDumpApi.field_type     = dlsym(h, "il2cpp_field_get_type");
    gDumpApi.field_flags    = dlsym(h, "il2cpp_field_get_flags");
    gDumpApi.cls_methods    = dlsym(h, "il2cpp_class_get_methods");
    gDumpApi.method_name    = dlsym(h, "il2cpp_method_get_name");
    gDumpApi.method_ret     = dlsym(h, "il2cpp_method_get_return_type");
    gDumpApi.method_pcnt    = dlsym(h, "il2cpp_method_get_param_count");
    gDumpApi.method_param   = dlsym(h, "il2cpp_method_get_param");
    gDumpApi.method_flags   = dlsym(h, "il2cpp_method_get_flags");
    gDumpApi.cls_from_type  = dlsym(h, "il2cpp_class_from_type");

    gDumpApi.loaded = (gDumpApi.domain_get && gDumpApi.get_assemblies &&
                       gDumpApi.asm_image && gDumpApi.img_name);
    return gDumpApi.loaded;
}

static const char *safeTypeName(void *t) {
    if (!t || !gDumpApi.cls_from_type || !gDumpApi.cls_name) return "var";
    void *k = gDumpApi.cls_from_type(t);
    if (!k) return "var";
    const char *nm = gDumpApi.cls_name(k);
    return (nm && nm[0]) ? nm : "var";
}

static BOOL shouldDumpAssembly(const char *nm) {
    if (!nm || !nm[0]) return NO;
    if (strncasecmp(nm, "mscorlib", 8) == 0) return NO;
    if (strncasecmp(nm, "System", 6) == 0) return NO;
    if (strncasecmp(nm, "Mono.", 5) == 0) return NO;
    if (strncasecmp(nm, "UnityEngine.", 12) == 0) return NO;
    if (strncasecmp(nm, "Unity.", 6) == 0) return NO;
    if (strncasecmp(nm, "Newtonsoft", 10) == 0) return NO;
    if (strncasecmp(nm, "Google.", 7) == 0) return NO;
    if (strncasecmp(nm, "Firebase", 8) == 0) return NO;
    if (strncasecmp(nm, "Facebook", 8) == 0) return NO;
    if (strncasecmp(nm, "AppsFlyer", 9) == 0) return NO;
    if (strncasecmp(nm, "Adjust", 6) == 0) return NO;
    if (strncasecmp(nm, "DOTween", 7) == 0) return NO;
    if (strncasecmp(nm, "spine", 5) == 0) return NO;
    if (strncasecmp(nm, "Purchasing", 10) == 0) return NO;
    return YES;
}

static int runIL2CPPDumpToFile(const char *outPath, int *outAssemblies, int *outClasses) {
    if (outAssemblies) *outAssemblies = 0;
    if (outClasses) *outClasses = 0;
    if (!initDumperAPI()) return -1;

    void *dom = gDumpApi.domain_get();
    if (!dom) return -2;
    if (gDumpApi.thread_attach) gDumpApi.thread_attach(dom);

    FILE *fp = fopen(outPath, "w");
    if (!fp) return -3;

    size_t asmCount = 0;
    void **asms = gDumpApi.get_assemblies(dom, &asmCount);
    fprintf(fp, "// MilkChoco IL2CPP Runtime Dump (source: %s, assemblies: %zu)\n", gDumpApi.foundInImage, asmCount);
    fprintf(fp, "// img_cls_count=%d img_cls=%d cls_name=%d\n",
            gDumpApi.img_cls_count != NULL, gDumpApi.img_cls != NULL, gDumpApi.cls_name != NULL);

    for (size_t i = 0; i < asmCount; i++) {
        void *img = gDumpApi.asm_image(asms[i]);
        const char *nm = img ? gDumpApi.img_name(img) : NULL;
        size_t cc = (img && gDumpApi.img_cls_count) ? gDumpApi.img_cls_count(img) : 0;
        if (nm) fprintf(fp, "//  - %s (%zu classes)\n", nm, cc);
    }
    fprintf(fp, "\n");

    int dumpedAsms = 0, dumpedClasses = 0;
    if (gDumpApi.img_cls_count && gDumpApi.img_cls && gDumpApi.cls_name) {
        for (size_t i = 0; i < asmCount; i++) {
            void *img = gDumpApi.asm_image(asms[i]);
            const char *anm = img ? gDumpApi.img_name(img) : NULL;
            if (!anm || !shouldDumpAssembly(anm)) continue;

            size_t cc = gDumpApi.img_cls_count(img);
            dumpedAsms++;
            fprintf(fp, "================ ASSEMBLY: %s (%zu) ================\n", anm, cc);

            for (size_t ci = 0; ci < cc; ci++) {
                void *k = gDumpApi.img_cls(img, ci);
                if (!k) continue;
                const char *cname = gDumpApi.cls_name(k);
                if (!cname || !cname[0] || cname[0] == '<') continue;
                const char *ns = gDumpApi.cls_ns ? gDumpApi.cls_ns(k) : NULL;
                void *par = gDumpApi.cls_parent ? gDumpApi.cls_parent(k) : NULL;
                const char *pname = (par && gDumpApi.cls_name) ? gDumpApi.cls_name(par) : NULL;

                dumpedClasses++;
                if (ns && ns[0]) fprintf(fp, "class %s.%s", ns, cname);
                else fprintf(fp, "class %s", cname);
                if (pname && pname[0] && strcmp(pname, "Object") != 0) fprintf(fp, " : %s", pname);
                fprintf(fp, "\n{\n");

                if (gDumpApi.cls_fields && gDumpApi.field_name) {
                    void *fiter = NULL, *fld = NULL;
                    while ((fld = gDumpApi.cls_fields(k, &fiter)) != NULL) {
                        const char *fn = gDumpApi.field_name(fld);
                        if (!fn || !fn[0]) continue;
                        size_t off = gDumpApi.field_offset ? gDumpApi.field_offset(fld) : 0;
                        int flg = gDumpApi.field_flags ? gDumpApi.field_flags(fld) : 0;
                        const char *ft = gDumpApi.field_type ? safeTypeName(gDumpApi.field_type(fld)) : "var";
                        fprintf(fp, "  %s%s %s; // 0x%zX\n", (flg & 0x0010) ? "static " : "", ft, fn, off);
                    }
                }

                if (gDumpApi.cls_methods && gDumpApi.method_name) {
                    void *miter = NULL, *mth = NULL;
                    while ((mth = gDumpApi.cls_methods(k, &miter)) != NULL) {
                        const char *mn = gDumpApi.method_name(mth);
                        if (!mn || !mn[0]) continue;
                        uint32_t mflg = gDumpApi.method_flags ? gDumpApi.method_flags(mth, NULL) : 0;
                        const char *rt = gDumpApi.method_ret ? safeTypeName(gDumpApi.method_ret(mth)) : "Void";
                        uint32_t pc = gDumpApi.method_pcnt ? gDumpApi.method_pcnt(mth) : 0;
                        fprintf(fp, "  %s%s %s(", (mflg & 0x0010) ? "static " : "", rt, mn);
                        for (uint32_t p = 0; p < pc; p++) {
                            const char *pt = gDumpApi.method_param ? safeTypeName(gDumpApi.method_param(mth, p)) : "var";
                            fprintf(fp, "%s%s p%u", (p > 0 ? ", " : ""), pt, p);
                        }
                        fprintf(fp, ");\n");
                    }
                }
                fprintf(fp, "}\n");
            }
        }
    }

    fclose(fp);
    if (outAssemblies) *outAssemblies = dumpedAsms;
    if (outClasses) *outClasses = dumpedClasses;
    return 0;
}

static void writeFallbackDiagReport(const char *diagPath, int errCode, const char *bundlePath, char *outMetaPath, size_t metaPathMax) {
    if (outMetaPath && metaPathMax > 0) outMetaPath[0] = 0;
    FILE *fp = fopen(diagPath, "w");
    if (!fp) return;

    fprintf(fp, "=== MILKCHOCO DIAGNOSTIC REPORT ===\n");
    fprintf(fp, "Runtime Dump Error Code: %d\n", errCode);
    fprintf(fp, "Bundle Path: %s\n\n", bundlePath ? bundlePath : "(null)");

    const char *probeSyms[] = {
        "il2cpp_domain_get", "il2cpp_init", "il2cpp_class_from_name",
        "il2cpp_image_get_class_count", "il2cpp_runtime_invoke",
        "mono_domain_get", "UnityMain", "UnitySendMessage", NULL
    };
    fprintf(fp, "--- Symbol Probes ---\n");
    for (int i = 0; probeSyms[i]; i++) {
        char where[256] = {0};
        void *h = findHandleWithSymbol(probeSyms[i], where, sizeof(where));
        fprintf(fp, "  %-30s : %s\n", probeSyms[i], h ? where : "NOT FOUND");
    }

    fprintf(fp, "\n--- Loaded App Images (non-system) ---\n");
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm || isSystemImagePath(nm)) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        fprintf(fp, "  [%u] slide=0x%lx  %s\n", i, (unsigned long)slide, nm);
    }

    // Проверяем global-metadata.dat в типичных путях Unity iOS
    if (bundlePath && bundlePath[0]) {
        const char *relPaths[] = {
            "Data/Managed/Metadata/global-metadata.dat",
            "Frameworks/UnityFramework.framework/Data/Managed/Metadata/global-metadata.dat",
            "Data/Managed/global-metadata.dat",
            NULL
        };
        fprintf(fp, "\n--- IL2CPP Metadata Check ---\n");
        for (int i = 0; relPaths[i]; i++) {
            char full[1024];
            snprintf(full, sizeof(full), "%s/%s", bundlePath, relPaths[i]);
            FILE *mf = fopen(full, "rb");
            if (mf) {
                fseek(mf, 0, SEEK_END);
                long sz = ftell(mf);
                fseek(mf, 0, SEEK_SET);
                uint32_t hdr[8] = {0};
                size_t nr = fread(hdr, 1, sizeof(hdr), mf);
                fclose(mf);
                fprintf(fp, "  FOUND: %s (size=%ld bytes)\n", relPaths[i], sz);
                if (nr >= 8) {
                    fprintf(fp, "  Magic=0x%08X (standard=0xFAB11BAF) Version=%u\n", hdr[0], hdr[1]);
                }
                if (outMetaPath && metaPathMax > 0 && !outMetaPath[0]) {
                    snprintf(outMetaPath, metaPathMax, "%s", full);
                }
            } else {
                fprintf(fp, "  missing: %s\n", relPaths[i]);
            }
        }
    }
    fclose(fp);
}

// ================= FLOATING UI BUTTON + iOS SHARE SHEET =================
@interface MCDumpPassView : UIView
@end
@implementation MCDumpPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface MCDumperUI : NSObject
@property (nonatomic, strong) MCDumpPassView *overlay;
@property (nonatomic, strong) UIButton *dumpBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *win;
@property (nonatomic, assign) BOOL busy;
@end

@implementation MCDumperUI
+ (instancetype)shared {
    static MCDumperUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [MCDumperUI new]; });
    return s;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.win = win;
    self.overlay = [[MCDumpPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    CGFloat w = win.bounds.size.width;
    self.dumpBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.dumpBtn.frame = CGRectMake(w - 118, 56, 102, 34);
    [self.dumpBtn setTitle:@"DUMP v2" forState:UIControlStateNormal];
    [self.dumpBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.dumpBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.dumpBtn.backgroundColor = [UIColor colorWithRed:0.88 green:0.25 blue:0.15 alpha:0.95];
    self.dumpBtn.layer.cornerRadius = 17;
    [self.dumpBtn addTarget:self action:@selector(onTapDump) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.dumpBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 270, 96, 254, 22)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:10.0 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"DUMP v2 готов (жми в лобби)";
    [self.overlay addSubview:self.statusLbl];
}

- (UIViewController *)topVC {
    UIViewController *vc = self.win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)presentShareItems:(NSArray *)items {
    if (items.count == 0) return;
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    UIViewController *vc = [self topVC];
    if (avc.popoverPresentationController) {
        avc.popoverPresentationController.sourceView = self.dumpBtn;
        avc.popoverPresentationController.sourceRect = self.dumpBtn.bounds;
    }
    if (vc) [vc presentViewController:avc animated:YES completion:nil];
}

- (void)onTapDump {
    if (self.busy) return;
    self.busy = YES;
    self.statusLbl.text = @"Сканирую MilkChoco...";
    NSString *tmpDir = NSTemporaryDirectory();
    NSString *dumpPath = [tmpDir stringByAppendingPathComponent:@"mc_dump.txt"];
    NSString *diagPath = [tmpDir stringByAppendingPathComponent:@"mc_diag.txt"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int nAsm = 0, nCls = 0;
        int rc = runIL2CPPDumpToFile(dumpPath.UTF8String, &nAsm, &nCls);
        char metaFound[1024] = {0};
        if (rc != 0 || nCls == 0) {
            writeFallbackDiagReport(diagPath.UTF8String, rc, bundlePath.UTF8String, metaFound, sizeof(metaFound));
        }
        NSString *metaPathStr = metaFound[0] ? [NSString stringWithUTF8String:metaFound] : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (rc == 0 && nCls > 0) {
                self.statusLbl.text = [NSString stringWithFormat:@"OK: %d DLL, %d кл.", nAsm, nCls];
                [self presentShareItems:@[[NSURL fileURLWithPath:dumpPath]]];
            } else {
                NSMutableArray *share = [NSMutableArray array];
                if ([[NSFileManager defaultManager] fileExistsAtPath:diagPath]) {
                    [share addObject:[NSURL fileURLWithPath:diagPath]];
                }
                if (rc == 0 && [[NSFileManager defaultManager] fileExistsAtPath:dumpPath]) {
                    [share addObject:[NSURL fileURLWithPath:dumpPath]];
                }
                if (metaPathStr.length > 0) {
                    NSString *metaDst = [tmpDir stringByAppendingPathComponent:@"global-metadata.dat"];
                    [[NSFileManager defaultManager] removeItemAtPath:metaDst error:nil];
                    if ([[NSFileManager defaultManager] copyItemAtPath:metaPathStr toPath:metaDst error:nil]) {
                        [share addObject:[NSURL fileURLWithPath:metaDst]];
                    }
                }
                self.statusLbl.text = [NSString stringWithFormat:@"Код %d -> сохранён mc_diag.txt", rc];
                [self presentShareItems:share];
            }
        });
    });
}
@end

static UIWindow *mcActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}

__attribute__((constructor))
static void initMCDumper(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = mcActiveWindow();
            if (w) { [[MCDumperUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
