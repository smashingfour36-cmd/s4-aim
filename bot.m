#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <pthread.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <ctype.h>

// ================= CATS EMPIRE UNIVERSAL IL2CPP + HTTP/JSON SCANNER v1 =================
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
} gApi = {0};

static BOOL isSysPath(const char *nm) {
    if (!nm) return YES;
    return (strncmp(nm, "/System/", 8) == 0 ||
            strncmp(nm, "/usr/lib/", 9) == 0 ||
            strncmp(nm, "/Developer/", 11) == 0);
}

static void *findSymHandle(const char *sym, char *outImg, size_t outMax) {
    if (outImg && outMax > 0) outImg[0] = 0;
    if (dlsym(RTLD_DEFAULT, sym)) {
        if (outImg && outMax > 0) snprintf(outImg, outMax, "RTLD_DEFAULT");
        return RTLD_DEFAULT;
    }
    void *mainH = dlopen(NULL, RTLD_LAZY);
    if (mainH && dlsym(mainH, sym)) {
        if (outImg && outMax > 0) snprintf(outImg, outMax, "MAIN_EXEC");
        return mainH;
    }
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm || isSysPath(nm)) continue;
        void *c = dlopen(nm, RTLD_LAZY | RTLD_NOLOAD);
        if (c && dlsym(c, sym)) {
            if (outImg && outMax > 0) snprintf(outImg, outMax, "%s", nm);
            return c;
        }
    }
    return NULL;
}

static BOOL initIL2CPP(void) {
    if (gApi.loaded) return YES;
    void *h = findSymHandle("il2cpp_domain_get", gApi.foundInImage, sizeof(gApi.foundInImage));
    if (!h) return NO;

    gApi.domain_get     = dlsym(h, "il2cpp_domain_get");
    gApi.thread_attach  = dlsym(h, "il2cpp_thread_attach");
    gApi.get_assemblies = dlsym(h, "il2cpp_domain_get_assemblies");
    gApi.asm_image      = dlsym(h, "il2cpp_assembly_get_image");
    gApi.img_name       = dlsym(h, "il2cpp_image_get_name");
    gApi.img_cls_count  = dlsym(h, "il2cpp_image_get_class_count");
    gApi.img_cls        = dlsym(h, "il2cpp_image_get_class");
    gApi.cls_name       = dlsym(h, "il2cpp_class_get_name");
    gApi.cls_ns         = dlsym(h, "il2cpp_class_get_namespace");
    gApi.cls_parent     = dlsym(h, "il2cpp_class_get_parent");
    gApi.cls_fields     = dlsym(h, "il2cpp_class_get_fields");
    gApi.field_name     = dlsym(h, "il2cpp_field_get_name");
    gApi.field_offset   = dlsym(h, "il2cpp_field_get_offset");
    gApi.field_type     = dlsym(h, "il2cpp_field_get_type");
    gApi.field_flags    = dlsym(h, "il2cpp_field_get_flags");
    gApi.cls_methods    = dlsym(h, "il2cpp_class_get_methods");
    gApi.method_name    = dlsym(h, "il2cpp_method_get_name");
    gApi.method_ret     = dlsym(h, "il2cpp_method_get_return_type");
    gApi.method_pcnt    = dlsym(h, "il2cpp_method_get_param_count");
    gApi.method_param   = dlsym(h, "il2cpp_method_get_param");
    gApi.method_flags   = dlsym(h, "il2cpp_method_get_flags");
    gApi.cls_from_type  = dlsym(h, "il2cpp_class_from_type");

    gApi.loaded = (gApi.domain_get && gApi.get_assemblies && gApi.asm_image && gApi.img_name);
    return gApi.loaded;
}

static const char *typeName(void *t) {
    if (!t || !gApi.cls_from_type || !gApi.cls_name) return "var";
    void *k = gApi.cls_from_type(t);
    if (!k) return "var";
    const char *nm = gApi.cls_name(k);
    return (nm && nm[0]) ? nm : "var";
}

static BOOL isGameAssembly(const char *nm) {
    if (!nm || !nm[0]) return NO;
    static const char *skip[] = {
        "mscorlib", "System", "Mono.", "UnityEngine.", "Unity.", "Newtonsoft",
        "Google.", "Firebase", "Facebook", "AppsFlyer", "Adjust", "DOTween",
        "Purchasing", "IronSource", "AppLovin", "MaxSdk", "AdMob", "Spine",
        "TextMeshPro", "UniTask", "Zenject", "Extenject", "protobuf", NULL
    };
    for (int i = 0; skip[i]; i++) {
        if (strncasecmp(nm, skip[i], strlen(skip[i])) == 0) return NO;
    }
    return YES;
}

static int dumpIL2CPP(const char *outPath, int *outAsms, int *outClasses) {
    if (outAsms) *outAsms = 0;
    if (outClasses) *outClasses = 0;
    if (!initIL2CPP()) return -1;

    void *dom = gApi.domain_get();
    if (!dom) return -2;
    if (gApi.thread_attach) gApi.thread_attach(dom);

    FILE *fp = fopen(outPath, "w");
    if (!fp) return -3;

    size_t asmCount = 0;
    void **asms = gApi.get_assemblies(dom, &asmCount);
    fprintf(fp, "// Cats Empire IL2CPP Dump (source: %s, assemblies: %zu)\n", gApi.foundInImage, asmCount);
    for (size_t i = 0; i < asmCount; i++) {
        void *img = gApi.asm_image(asms[i]);
        const char *nm = img ? gApi.img_name(img) : NULL;
        size_t cc = (img && gApi.img_cls_count) ? gApi.img_cls_count(img) : 0;
        if (nm) fprintf(fp, "//  - %s (%zu classes)\n", nm, cc);
    }
    fprintf(fp, "\n");

    int dumpedAsms = 0, dumpedClasses = 0;
    if (gApi.img_cls_count && gApi.img_cls && gApi.cls_name) {
        for (size_t i = 0; i < asmCount; i++) {
            void *img = gApi.asm_image(asms[i]);
            const char *anm = img ? gApi.img_name(img) : NULL;
            if (!anm || !isGameAssembly(anm)) continue;

            size_t cc = gApi.img_cls_count(img);
            dumpedAsms++;
            fprintf(fp, "================ ASSEMBLY: %s (%zu) ================\n", anm, cc);

            for (size_t ci = 0; ci < cc; ci++) {
                void *k = gApi.img_cls(img, ci);
                if (!k) continue;
                const char *cname = gApi.cls_name(k);
                if (!cname || !cname[0] || cname[0] == '<') continue;
                const char *ns = gApi.cls_ns ? gApi.cls_ns(k) : NULL;
                void *par = gApi.cls_parent ? gApi.cls_parent(k) : NULL;
                const char *pname = (par && gApi.cls_name) ? gApi.cls_name(par) : NULL;

                dumpedClasses++;
                if (ns && ns[0]) fprintf(fp, "class %s.%s", ns, cname);
                else fprintf(fp, "class %s", cname);
                if (pname && pname[0] && strcmp(pname, "Object") != 0) fprintf(fp, " : %s", pname);
                fprintf(fp, "\n{\n");

                if (gApi.cls_fields && gApi.field_name) {
                    void *fiter = NULL, *fld = NULL;
                    while ((fld = gApi.cls_fields(k, &fiter)) != NULL) {
                        const char *fn = gApi.field_name(fld);
                        if (!fn || !fn[0]) continue;
                        size_t off = gApi.field_offset ? gApi.field_offset(fld) : 0;
                        int flg = gApi.field_flags ? gApi.field_flags(fld) : 0;
                        const char *ft = gApi.field_type ? typeName(gApi.field_type(fld)) : "var";
                        fprintf(fp, "  %s%s %s; // 0x%zX\n", (flg & 0x0010) ? "static " : "", ft, fn, off);
                    }
                }

                if (gApi.cls_methods && gApi.method_name) {
                    void *miter = NULL, *mth = NULL;
                    while ((mth = gApi.cls_methods(k, &miter)) != NULL) {
                        const char *mn = gApi.method_name(mth);
                        if (!mn || !mn[0]) continue;
                        uint32_t mflg = gApi.method_flags ? gApi.method_flags(mth, NULL) : 0;
                        const char *rt = gApi.method_ret ? typeName(gApi.method_ret(mth)) : "Void";
                        uint32_t pc = gApi.method_pcnt ? gApi.method_pcnt(mth) : 0;
                        fprintf(fp, "  %s%s %s(", (mflg & 0x0010) ? "static " : "", rt, mn);
                        for (uint32_t p = 0; p < pc; p++) {
                            const char *pt = gApi.method_param ? typeName(gApi.method_param(mth, p)) : "var";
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
    if (outAsms) *outAsms = dumpedAsms;
    if (outClasses) *outClasses = dumpedClasses;
    return 0;
}

static BOOL isCatsKeyword(const char *s) {
    static const char *kws[] = {
        "cat", "clan", "fish", "charm", "soul", "raid", "attack", "steal", "boss",
        "yard", "room", "safe", "skill", "breed", "merge", "mix", "heal", "energy",
        "gold", "coin", "gem", "money", "reward", "quest", "tournament", "pyramid",
        "ad", "video", "shop", "buy", "price", "timer", "cooldown", "speed", "damage",
        "hp", "health", "cheat", "hack", "il2cpp", "unity", "cocos", "http", "api", NULL
    };
    for (int i = 0; kws[i]; i++) if (strcasestr(s, kws[i])) return YES;
    return NO;
}

static void writeDiagReport(const char *diagPath, int errCode, const char *bundlePath, char *outMeta, size_t metaMax) {
    if (outMeta && metaMax > 0) outMeta[0] = 0;
    FILE *fp = fopen(diagPath, "w");
    if (!fp) return;

    fprintf(fp, "=== CATS EMPIRE DIAGNOSTIC REPORT ===\n");
    fprintf(fp, "IL2CPP Dump Code: %d\nBundle: %s\n\n", errCode, bundlePath ? bundlePath : "(null)");

    const char *probes[] = {
        "il2cpp_domain_get", "il2cpp_init", "mono_domain_get",
        "UnityMain", "UnitySendMessage", "glDrawElements", NULL
    };
    fprintf(fp, "--- Symbol Probes ---\n");
    for (int i = 0; probes[i]; i++) {
        char where[256] = {0};
        void *h = findSymHandle(probes[i], where, sizeof(where));
        fprintf(fp, "  %-24s : %s\n", probes[i], h ? where : "NOT FOUND");
    }

    fprintf(fp, "\n--- Non-System Images ---\n");
    uint32_t icnt = _dyld_image_count();
    for (uint32_t i = 0; i < icnt; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm || isSysPath(nm)) continue;
        fprintf(fp, "  [%u] slide=0x%lx  %s\n", i, (unsigned long)_dyld_get_image_vmaddr_slide(i), nm);
    }

    if (bundlePath && bundlePath[0]) {
        const char *rel[] = {
            "Data/Managed/Metadata/global-metadata.dat",
            "Frameworks/UnityFramework.framework/Data/Managed/Metadata/global-metadata.dat",
            "Data/Managed/global-metadata.dat",
            NULL
        };
        fprintf(fp, "\n--- IL2CPP Metadata Check ---\n");
        for (int i = 0; rel[i]; i++) {
            char full[1024];
            snprintf(full, sizeof(full), "%s/%s", bundlePath, rel[i]);
            FILE *mf = fopen(full, "rb");
            if (mf) {
                fseek(mf, 0, SEEK_END); long sz = ftell(mf); fseek(mf, 0, SEEK_SET);
                uint32_t hdr[2] = {0};
                if (fread(hdr, 1, sizeof(hdr), mf) == sizeof(hdr)) {
                    fprintf(fp, "  FOUND: %s (size=%ld, magic=0x%08X, ver=%u)\n", rel[i], sz, hdr[0], hdr[1]);
                }
                fclose(mf);
                if (outMeta && metaMax > 0 && !outMeta[0]) snprintf(outMeta, metaMax, "%s", full);
            } else {
                fprintf(fp, "  missing: %s\n", rel[i]);
            }
        }
    }

    // Ключевые строки главного бинарника
    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    if (hdr && hdr->magic == MH_MAGIC_64) {
        const uint8_t *cs = NULL; uint64_t csz = 0;
        const uint8_t *cp = (const uint8_t *)(hdr + 1);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            const struct load_command *lc = (const struct load_command *)cp;
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                    for (uint32_t s = 0; s < seg->nsects; s++) {
                        if (strcmp(secs[s].sectname, "__cstring") == 0) {
                            cs = (const uint8_t *)(secs[s].addr + (uint64_t)slide);
                            csz = secs[s].size;
                        }
                    }
                }
            }
            cp += lc->cmdsize;
        }
        if (cs && csz > 0 && csz < 64 * 1024 * 1024) {
            fprintf(fp, "\n--- Gameplay Strings (max 500) ---\n");
            int cnt = 0; uint64_t off = 0;
            while (off < csz && cnt < 500) {
                const char *s = (const char *)(cs + off);
                size_t len = strnlen(s, (size_t)(csz - off));
                if (len >= 4 && len <= 120 && isCatsKeyword(s)) {
                    BOOL ok = YES;
                    for (size_t k = 0; k < len; k++) {
                        unsigned char ch = (unsigned char)s[k];
                        if (ch < 32 || ch > 126) { ok = NO; break; }
                    }
                    if (ok) { fprintf(fp, "  %s\n", s); cnt++; }
                }
                off += len + 1;
            }
        }
    }
    fclose(fp);
}

// ================= SAFE LAZY HTTP / JSON SNIFFER (ZERO MACH-O PATCHING) =================
#define NET_BUF_SIZE (256 * 1024)
static pthread_mutex_t gNetLock = PTHREAD_MUTEX_INITIALIZER;
static char   gNetBuf[NET_BUF_SIZE];
static size_t gNetLen = 0;
static volatile BOOL gNetActive = NO;
static int    gNetCount = 0;
static BOOL   gNetHooked = NO;

static IMP gOrigJSONRead = NULL;
static IMP gOrigJSONWrite = NULL;
static IMP gOrigDataTaskReq = NULL;
static IMP gOrigUploadTaskReq = NULL;

static void logNetText(const char *tag, const char *text, size_t len) {
    if (!gNetActive || !text || len == 0) return;
    if (len > 2048) len = 2048;
    pthread_mutex_lock(&gNetLock);
    if (gNetLen + 128 < NET_BUF_SIZE) {
        gNetCount++;
        int n = snprintf(gNetBuf + gNetLen, NET_BUF_SIZE - gNetLen, "\n[%s #%d len=%zu]\n", tag, gNetCount, len);
        if (n > 0) gNetLen += (size_t)n;
        for (size_t i = 0; i < len && gNetLen + 2 < NET_BUF_SIZE; i++) {
            unsigned char c = (unsigned char)text[i];
            if (c == '\r') continue;
            gNetBuf[gNetLen++] = (c >= 32 || c == '\n' || c == '\t' || c >= 128) ? (char)c : '.';
        }
        if (gNetLen + 2 < NET_BUF_SIZE) gNetBuf[gNetLen++] = '\n';
        gNetBuf[gNetLen] = 0;
    }
    pthread_mutex_unlock(&gNetLock);
}

static id ce_jsonRead(id self, SEL _cmd, NSData *data, NSJSONReadingOptions opt, NSError **err) {
    if (gNetActive && data && data.length > 0 && data.length < 65536) {
        logNetText("JSON_IN", (const char *)data.bytes, (size_t)data.length);
    }
    return ((id (*)(id, SEL, NSData *, NSJSONReadingOptions, NSError **))gOrigJSONRead)(self, _cmd, data, opt, err);
}

static NSData *ce_jsonWrite(id self, SEL _cmd, id obj, NSJSONWritingOptions opt, NSError **err) {
    NSData *res = ((NSData *(*)(id, SEL, id, NSJSONWritingOptions, NSError **))gOrigJSONWrite)(self, _cmd, obj, opt, err);
    if (gNetActive && res && res.length > 0 && res.length < 65536) {
        logNetText("JSON_OUT", (const char *)res.bytes, (size_t)res.length);
    }
    return res;
}

static void logURLRequest(const char *tag, NSURLRequest *req, NSData *extraBody) {
    if (!gNetActive || !req) return;
    NSString *url = req.URL.absoluteString ?: @"(no url)";
    NSString *method = req.HTTPMethod ?: @"GET";
    NSData *body = extraBody ?: req.HTTPBody;
    NSString *bodyStr = @"";
    if (body && body.length > 0 && body.length < 4096) {
        bodyStr = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: [NSString stringWithFormat:@"<bin %lu bytes>", (unsigned long)body.length];
    }
    NSString *msg = [NSString stringWithFormat:@"%@ %@\nBODY: %@", method, url, bodyStr];
    logNetText(tag, msg.UTF8String, strlen(msg.UTF8String));
}

static id ce_dataTaskReq(id self, SEL _cmd, NSURLRequest *req, void (^cb)(NSData *, NSURLResponse *, NSError *)) {
    if (gNetActive && req) logURLRequest("HTTP_REQ", req, nil);
    void (^wrap)(NSData *, NSURLResponse *, NSError *) = cb ? ^(NSData *d, NSURLResponse *r, NSError *e) {
        if (gNetActive && d && d.length > 0 && d.length < 32768) {
            NSString *u = r.URL.absoluteString ?: @"";
            NSString *b = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"<bin>";
            NSString *m = [NSString stringWithFormat:@"RESP %@\n%@", u, b];
            logNetText("HTTP_RES", m.UTF8String, strlen(m.UTF8String));
        }
        cb(d, r, e);
    } : nil;
    return ((id (*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)))gOrigDataTaskReq)(self, _cmd, req, wrap);
}

static id ce_uploadTaskReq(id self, SEL _cmd, NSURLRequest *req, NSData *body, void (^cb)(NSData *, NSURLResponse *, NSError *)) {
    if (gNetActive && req) logURLRequest("HTTP_UP", req, body);
    return ((id (*)(id, SEL, NSURLRequest *, NSData *, void (^)(NSData *, NSURLResponse *, NSError *)))gOrigUploadTaskReq)(self, _cmd, req, body, cb);
}

static void installLazyNetHooks(void) {
    if (gNetHooked) return;
    gNetHooked = YES;
    Method mR = class_getClassMethod([NSJSONSerialization class], @selector(JSONObjectWithData:options:error:));
    if (mR) gOrigJSONRead = method_setImplementation(mR, (IMP)ce_jsonRead);
    Method mW = class_getClassMethod([NSJSONSerialization class], @selector(dataWithJSONObject:options:error:));
    if (mW) gOrigJSONWrite = method_setImplementation(mW, (IMP)ce_jsonWrite);
    Method mDT = class_getInstanceMethod([NSURLSession class], @selector(dataTaskWithRequest:completionHandler:));
    if (mDT) gOrigDataTaskReq = method_setImplementation(mDT, (IMP)ce_dataTaskReq);
    Method mUT = class_getInstanceMethod([NSURLSession class], @selector(uploadTaskWithRequest:fromData:completionHandler:));
    if (mUT) gOrigUploadTaskReq = method_setImplementation(mUT, (IMP)ce_uploadTaskReq);
}

// ================= FLOATING UI: [SCAN] + [NET] =================
@interface CEPassView : UIView
@end
@implementation CEPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface CEScannerUI : NSObject
@property (nonatomic, strong) CEPassView *overlay;
@property (nonatomic, strong) UIButton *scanBtn, *netBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *win;
@property (nonatomic, assign) BOOL busy;
@end

@implementation CEScannerUI
+ (instancetype)shared {
    static CEScannerUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [CEScannerUI new]; });
    return s;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.win = win;
    self.overlay = [[CEPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    CGFloat w = win.bounds.size.width;
    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scanBtn.frame = CGRectMake(w - 184, 52, 86, 32);
    [self.scanBtn setTitle:@"SCAN CATS" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    self.scanBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.55 blue:0.92 alpha:0.95];
    self.scanBtn.layer.cornerRadius = 16;
    [self.scanBtn addTarget:self action:@selector(onTapScan) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.scanBtn];

    self.netBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.netBtn.frame = CGRectMake(w - 92, 52, 80, 32);
    [self.netBtn setTitle:@"NET LOG" forState:UIControlStateNormal];
    [self.netBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.netBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    self.netBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.68 blue:0.32 alpha:0.95];
    self.netBtn.layer.cornerRadius = 16;
    [self.netBtn addTarget:self action:@selector(onTapNet) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.netBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 252, 88, 240, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"CATS SCAN v1 | Готов";
    [self.overlay addSubview:self.statusLbl];
}

- (UIViewController *)topVC {
    UIViewController *vc = self.win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)shareItems:(NSArray *)items anchor:(UIView *)anchor {
    if (items.count == 0) return;
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    UIViewController *vc = [self topVC];
    if (avc.popoverPresentationController) {
        avc.popoverPresentationController.sourceView = anchor;
        avc.popoverPresentationController.sourceRect = anchor.bounds;
    }
    if (vc) [vc presentViewController:avc animated:YES completion:nil];
}

- (void)onTapScan {
    if (self.busy) return;
    self.busy = YES;
    self.statusLbl.text = @"Дамлю Cats Empire...";
    NSString *tmp = NSTemporaryDirectory();
    NSString *dumpPath = [tmp stringByAppendingPathComponent:@"cats_dump.txt"];
    NSString *diagPath = [tmp stringByAppendingPathComponent:@"cats_diag.txt"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int nAsm = 0, nCls = 0;
        int rc = dumpIL2CPP(dumpPath.UTF8String, &nAsm, &nCls);
        char metaBuf[1024] = {0};
        if (rc != 0 || nCls == 0) {
            writeDiagReport(diagPath.UTF8String, rc, bundlePath.UTF8String, metaBuf, sizeof(metaBuf));
        }
        NSString *metaStr = metaBuf[0] ? [NSString stringWithUTF8String:metaBuf] : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (rc == 0 && nCls > 0) {
                self.statusLbl.text = [NSString stringWithFormat:@"OK: %d DLL, %d кл.", nAsm, nCls];
                [self shareItems:@[[NSURL fileURLWithPath:dumpPath]] anchor:self.scanBtn];
            } else {
                NSMutableArray *share = [NSMutableArray array];
                if ([[NSFileManager defaultManager] fileExistsAtPath:diagPath]) {
                    [share addObject:[NSURL fileURLWithPath:diagPath]];
                }
                if (metaStr.length > 0) {
                    NSString *dst = [tmp stringByAppendingPathComponent:@"global-metadata.dat"];
                    [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
                    if ([[NSFileManager defaultManager] copyItemAtPath:metaStr toPath:dst error:nil]) {
                        [share addObject:[NSURL fileURLWithPath:dst]];
                    }
                }
                self.statusLbl.text = [NSString stringWithFormat:@"Код %d -> cats_diag.txt", rc];
                [self shareItems:share anchor:self.scanBtn];
            }
        });
    });
}

- (void)onTapNet {
    if (!gNetActive) {
        installLazyNetHooks();
        pthread_mutex_lock(&gNetLock);
        gNetLen = 0; gNetCount = 0; gNetBuf[0] = 0;
        pthread_mutex_unlock(&gNetLock);
        gNetActive = YES;
        [self.netBtn setTitle:@"STOP●" forState:UIControlStateNormal];
        self.netBtn.backgroundColor = [UIColor colorWithRed:0.88 green:0.20 blue:0.18 alpha:0.96];
        self.statusLbl.text = @"Запись сети: зайди в рейд/магазин!";
    } else {
        gNetActive = NO;
        [self.netBtn setTitle:@"NET LOG" forState:UIControlStateNormal];
        self.netBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.68 blue:0.32 alpha:0.95];

        NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cats_net.txt"];
        pthread_mutex_lock(&gNetLock);
        FILE *fp = fopen(outPath.UTF8String, "w");
        if (fp) {
            fprintf(fp, "=== CATS EMPIRE HTTP/JSON LOG (events=%d bytes=%zu) ===\n", gNetCount, gNetLen);
            if (gNetLen > 0) fwrite(gNetBuf, 1, gNetLen, fp);
            fclose(fp);
        }
        int cnt = gNetCount;
        pthread_mutex_unlock(&gNetLock);

        self.statusLbl.text = [NSString stringWithFormat:@"Записано пакетов: %d", cnt];
        [self shareItems:@[[NSURL fileURLWithPath:outPath]] anchor:self.netBtn];
    }
}
@end

static UIWindow *ceActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}

__attribute__((constructor))
static void initCatsScanner(void) {
    // Без хуков при старте — ждём 3 сек, пока игра загрузится
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = ceActiveWindow();
            if (w) { [[CEScannerUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
