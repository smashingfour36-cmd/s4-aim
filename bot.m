#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <pthread.h>
#import <sys/types.h>
#import <sys/socket.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <ctype.h>

// ================= DURAK ONLINE SCANNER + PACKET SNIFFER v1 =================
#define SNIFF_BUF_SIZE (256 * 1024)

static pthread_mutex_t gSniffLock = PTHREAD_MUTEX_INITIALIZER;
static char   gSniffBuf[SNIFF_BUF_SIZE];
static size_t gSniffLen = 0;
static volatile BOOL gSniffActive = NO;
static int gHookedNetSyms = 0;
static int gPacketCount = 0;

static ssize_t (*orig_send)(int, const void *, size_t, int) = NULL;
static ssize_t (*orig_recv)(int, void *, size_t, int) = NULL;
static ssize_t (*orig_write)(int, const void *, size_t) = NULL;
static ssize_t (*orig_read)(int, void *, size_t) = NULL;
static int32_t (*orig_SSLWrite)(void *, const void *, size_t, size_t *) = NULL;
static int32_t (*orig_SSLRead)(void *, void *, size_t, size_t *) = NULL;
static CFIndex (*orig_CFReadStreamRead)(CFReadStreamRef, UInt8 *, CFIndex) = NULL;
static CFIndex (*orig_CFWriteStreamWrite)(CFWriteStreamRef, const UInt8 *, CFIndex) = NULL;

static IMP gOrigJSONRead = NULL;
static IMP gOrigJSONWrite = NULL;
static IMP gOrigStreamRead = NULL;
static IMP gOrigStreamWrite = NULL;

static inline BOOL isSocketFd(int fd) {
    if (fd <= 2) return NO;
    struct sockaddr_storage ss;
    socklen_t slen = sizeof(ss);
    return (getpeername(fd, (struct sockaddr *)&ss, &slen) == 0);
}

static void appendSniffLog(const char *tag, const uint8_t *data, size_t len) {
    if (!gSniffActive || !data || len == 0) return;
    if (len > 1536) len = 1536;

    pthread_mutex_lock(&gSniffLock);
    if (gSniffLen + 160 < SNIFF_BUF_SIZE) {
        gPacketCount++;
        int n = snprintf(gSniffBuf + gSniffLen, SNIFF_BUF_SIZE - gSniffLen,
                         "\n[%s #%d len=%zu] ", tag, gPacketCount, len);
        if (n > 0) gSniffLen += (size_t)n;

        size_t printable = 0;
        for (size_t i = 0; i < len; i++) {
            uint8_t c = data[i];
            if ((c >= 32 && c <= 126) || c == '\n' || c == '\r' || c == '\t' || c >= 128) printable++;
        }

        if (printable * 10 >= len * 7) {
            for (size_t i = 0; i < len && gSniffLen + 5 < SNIFF_BUF_SIZE; i++) {
                uint8_t c = data[i];
                if (c == '\r') continue;
                else if (c == '\n') {
                    gSniffBuf[gSniffLen++] = ' ';
                    gSniffBuf[gSniffLen++] = '|';
                    gSniffBuf[gSniffLen++] = ' ';
                } else if (c >= 32 && c < 127) gSniffBuf[gSniffLen++] = (char)c;
                else if (c >= 128) gSniffBuf[gSniffLen++] = (char)c;
                else gSniffBuf[gSniffLen++] = '.';
            }
        } else {
            size_t hlen = (len > 128) ? 128 : len;
            for (size_t i = 0; i < hlen && gSniffLen + 4 < SNIFF_BUF_SIZE; i++) {
                int w = snprintf(gSniffBuf + gSniffLen, SNIFF_BUF_SIZE - gSniffLen, "%02X ", data[i]);
                if (w > 0) gSniffLen += (size_t)w;
            }
        }
        if (gSniffLen + 2 < SNIFF_BUF_SIZE) gSniffBuf[gSniffLen++] = '\n';
        gSniffBuf[gSniffLen] = 0;
    }
    pthread_mutex_unlock(&gSniffLock);
}

static ssize_t hk_send(int fd, const void *buf, size_t len, int flags) {
    if (gSniffActive && buf && len > 0 && len < 65536) {
        appendSniffLog("TCP_OUT", (const uint8_t *)buf, len);
    }
    return orig_send ? orig_send(fd, buf, len, flags) : -1;
}

static ssize_t hk_recv(int fd, void *buf, size_t len, int flags) {
    ssize_t r = orig_recv ? orig_recv(fd, buf, len, flags) : -1;
    if (gSniffActive && r > 0 && buf) {
        appendSniffLog("TCP_IN", (const uint8_t *)buf, (size_t)r);
    }
    return r;
}

static ssize_t hk_write(int fd, const void *buf, size_t len) {
    if (gSniffActive && buf && len > 0 && len < 65536 && isSocketFd(fd)) {
        appendSniffLog("SOCK_OUT", (const uint8_t *)buf, len);
    }
    return orig_write ? orig_write(fd, buf, len) : -1;
}

static ssize_t hk_read(int fd, void *buf, size_t len) {
    ssize_t r = orig_read ? orig_read(fd, buf, len) : -1;
    if (gSniffActive && r > 0 && buf && isSocketFd(fd)) {
        appendSniffLog("SOCK_IN", (const uint8_t *)buf, (size_t)r);
    }
    return r;
}

static int32_t hk_SSLWrite(void *ctx, const void *data, size_t dataLength, size_t *processed) {
    if (gSniffActive && data && dataLength > 0 && dataLength < 65536) {
        appendSniffLog("SSL_OUT", (const uint8_t *)data, dataLength);
    }
    return orig_SSLWrite ? orig_SSLWrite(ctx, data, dataLength, processed) : -1;
}

static int32_t hk_SSLRead(void *ctx, void *data, size_t dataLength, size_t *processed) {
    int32_t st = orig_SSLRead ? orig_SSLRead(ctx, data, dataLength, processed) : -1;
    if (gSniffActive && processed && *processed > 0 && data) {
        appendSniffLog("SSL_IN", (const uint8_t *)data, *processed);
    }
    return st;
}

static CFIndex hk_CFReadStreamRead(CFReadStreamRef stream, UInt8 *buffer, CFIndex bufferLength) {
    CFIndex r = orig_CFReadStreamRead ? orig_CFReadStreamRead(stream, buffer, bufferLength) : -1;
    if (gSniffActive && r > 0 && buffer) {
        appendSniffLog("CF_IN", (const uint8_t *)buffer, (size_t)r);
    }
    return r;
}

static CFIndex hk_CFWriteStreamWrite(CFWriteStreamRef stream, const UInt8 *buffer, CFIndex bufferLength) {
    if (gSniffActive && buffer && bufferLength > 0 && bufferLength < 65536) {
        appendSniffLog("CF_OUT", (const uint8_t *)buffer, (size_t)bufferLength);
    }
    return orig_CFWriteStreamWrite ? orig_CFWriteStreamWrite(stream, buffer, bufferLength) : -1;
}

// ================= SAFE MACH-O SYMBOL REBINDING =================
typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} DRRebind;

static void rebindSection64(const struct section_64 *sect, intptr_t slide,
                            const struct nlist_64 *symtab, const char *strtab,
                            const uint32_t *indirect_symtab,
                            DRRebind *rebinds, size_t rebindCount, BOOL needProtect) {
    uint32_t *indirect_indices = (uint32_t *)(indirect_symtab + sect->reserved1);
    void **bindings = (void **)((uintptr_t)slide + (uintptr_t)sect->addr);
    size_t count = (size_t)(sect->size / sizeof(void *));

    for (size_t i = 0; i < count; i++) {
        uint32_t symtab_index = indirect_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS || symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;

        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        const char *sym_name = strtab + strtab_offset;
        if (!sym_name || sym_name[0] != '_') continue;
        const char *clean = sym_name + 1;

        for (size_t r = 0; r < rebindCount; r++) {
            if (strcmp(clean, rebinds[r].name) == 0) {
                if (rebinds[r].replaced && *(rebinds[r].replaced) == NULL) {
                    void *realFn = dlsym(RTLD_DEFAULT, clean);
                    if (realFn) *(rebinds[r].replaced) = realFn;
                    else *(rebinds[r].replaced) = bindings[i];
                }
                if (needProtect) {
                    uintptr_t page = (uintptr_t)&bindings[i] & ~(uintptr_t)(vm_page_size - 1);
                    vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                               VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
                }
                bindings[i] = rebinds[r].replacement;
                gHookedNetSyms++;
                break;
            }
        }
    }
}

static void installNetHooks(void) {
    orig_send              = dlsym(RTLD_DEFAULT, "send");
    orig_recv              = dlsym(RTLD_DEFAULT, "recv");
    orig_write             = dlsym(RTLD_DEFAULT, "write");
    orig_read              = dlsym(RTLD_DEFAULT, "read");
    orig_SSLWrite          = dlsym(RTLD_DEFAULT, "SSLWrite");
    orig_SSLRead           = dlsym(RTLD_DEFAULT, "SSLRead");
    orig_CFReadStreamRead  = dlsym(RTLD_DEFAULT, "CFReadStreamRead");
    orig_CFWriteStreamWrite= dlsym(RTLD_DEFAULT, "CFWriteStreamWrite");

    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return;

    const struct segment_command_64 *linkedit_seg = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;

    const uint8_t *cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit_seg = seg;
        } else if (lc->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)lc;
        } else if (lc->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)lc;
        }
        cmdPtr += lc->cmdsize;
    }
    if (!linkedit_seg || !symtab_cmd || !dysymtab_cmd) return;

    uintptr_t linkedit_base = (uintptr_t)slide + (uintptr_t)linkedit_seg->vmaddr - (uintptr_t)linkedit_seg->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
    const char *strtab = (const char *)(linkedit_base + symtab_cmd->stroff);
    const uint32_t *indirect_symtab = (const uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    DRRebind rebinds[] = {
        { "send",               (void *)hk_send,               (void **)&orig_send },
        { "recv",               (void *)hk_recv,               (void **)&orig_recv },
        { "write",              (void *)hk_write,              (void **)&orig_write },
        { "read",               (void *)hk_read,               (void **)&orig_read },
        { "SSLWrite",           (void *)hk_SSLWrite,           (void **)&orig_SSLWrite },
        { "SSLRead",            (void *)hk_SSLRead,            (void **)&orig_SSLRead },
        { "CFReadStreamRead",   (void *)hk_CFReadStreamRead,   (void **)&orig_CFReadStreamRead },
        { "CFWriteStreamWrite", (void *)hk_CFWriteStreamWrite, (void **)&orig_CFWriteStreamWrite },
    };
    size_t nRebinds = sizeof(rebinds) / sizeof(rebinds[0]);

    cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            BOOL isData = (strcmp(seg->segname, SEG_DATA) == 0);
            BOOL isDataConst = (strcmp(seg->segname, "__DATA_CONST") == 0);
            if (isData || isDataConst) {
                const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                for (uint32_t s = 0; s < seg->nsects; s++) {
                    uint32_t st = secs[s].flags & SECTION_TYPE;
                    if (st == S_LAZY_SYMBOL_POINTERS || st == S_NON_LAZY_SYMBOL_POINTERS) {
                        rebindSection64(&secs[s], slide, symtab, strtab, indirect_symtab, rebinds, nRebinds, isDataConst);
                    }
                }
            }
        }
        cmdPtr += lc->cmdsize;
    }
}

// ================= STATIC & RUNTIME SCANNER FOR DURAK ONLINE =================
static BOOL isSysImg(const char *nm) {
    if (!nm) return YES;
    return (strncmp(nm, "/System/", 8) == 0 || strncmp(nm, "/usr/lib/", 9) == 0 || strncmp(nm, "/Developer/", 11) == 0);
}

static BOOL isSdkNoise(const char *s) {
    if (!s || !s[0]) return YES;
    static const char *noise[] = {
        "firebase", "google", "applovin", "admob", "facebook", "appsflyer", "adjust",
        "vungle", "unityads", "mintegral", "bytedance", "pag_", "hmd", "adx", "fyber",
        "ironsource", "chartboost", "inmobi", "yandex", "appmetrica", "mytarget", "vk_",
        "protobuf", "nanopb", "boringssl", "openssl", "http://", "https://", "NSt3__1", NULL
    };
    for (int i = 0; noise[i]; i++) if (strcasestr(s, noise[i])) return YES;
    return NO;
}

static BOOL isDurakKeyword(const char *s) {
    static const char *kws[] = {
        "durak", "card", "deck", "hand", "trump", "suit", "rank", "table", "beat", "defend",
        "attack", "take", "pass", "bita", "otboy", "discard", "turn", "mode", "transfer",
        "throw", "toss", "player", "game", "room", "lobby", "match", "socket", "packet",
        "protocol", "msg", "cmd", "json", "tcp", "ws://", "wss://", "rsoft", "rstgames",
        "cocos", "director", "scene", "sprite", "il2cpp", "unity", NULL
    };
    for (int i = 0; kws[i]; i++) if (strcasestr(s, kws[i])) return YES;
    return NO;
}

static int runDurakScanToFile(const char *outPath, const char *bundlePath, int *outClasses, int *outStrings) {
    if (outClasses) *outClasses = 0;
    if (outStrings) *outStrings = 0;

    FILE *fp = fopen(outPath, "w");
    if (!fp) return -1;

    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    const char *imgPath = _dyld_get_image_name(0);

    fprintf(fp, "=== DURAK ONLINE UNIVERSAL SCAN REPORT ===\n");
    fprintf(fp, "Executable: %s\n", imgPath ? imgPath : "(null)");
    fprintf(fp, "Slide: 0x%lx  NetHooks: %d\n\n", (unsigned long)slide, gHookedNetSyms);

    fprintf(fp, "--- Engine Probes ---\n");
    const char *syms[] = { "il2cpp_domain_get", "mono_domain_get", "UnityMain", "FlutterEngine", "glDrawElements", "send", "recv", "SSLRead", "SSLWrite", "CFReadStreamRead", NULL };
    for (int i = 0; syms[i]; i++) {
        fprintf(fp, "  %-22s : %s\n", syms[i], dlsym(RTLD_DEFAULT, syms[i]) ? "FOUND" : "no");
    }

    fprintf(fp, "\n--- Non-System Loaded Images ---\n");
    uint32_t icnt = _dyld_image_count();
    for (uint32_t i = 0; i < icnt; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm || isSysImg(nm)) continue;
        fprintf(fp, "  [%u] %s\n", i, nm);
    }

    int clsPrinted = 0;
    fprintf(fp, "\n--- Filtered ObjC Classes in Main Binary ---\n");
    if (imgPath) {
        unsigned int ocCnt = 0;
        const char **ocNames = objc_copyClassNamesForImage(imgPath, &ocCnt);
        fprintf(fp, "Total ObjC classes: %u\n", ocCnt);
        for (unsigned int i = 0; i < ocCnt && clsPrinted < 350; i++) {
            const char *cn = ocNames[i];
            if (!cn || isSdkNoise(cn)) continue;
            fprintf(fp, "  class %s\n", cn);
            clsPrinted++;
            if (isDurakKeyword(cn)) {
                Class cls = objc_getClass(cn);
                if (cls) {
                    unsigned int mCnt = 0;
                    Method *ms = class_copyMethodList(cls, &mCnt);
                    for (unsigned int m = 0; m < mCnt && m < 40; m++) {
                        fprintf(fp, "    - %s\n", sel_getName(method_getName(ms[m])));
                    }
                    if (ms) free(ms);

                    unsigned int ivCnt = 0;
                    Ivar *ivs = class_copyIvarList(cls, &ivCnt);
                    for (unsigned int v = 0; v < ivCnt && v < 30; v++) {
                        fprintf(fp, "    ivar %s (%s) +0x%tx\n",
                                ivar_getName(ivs[v]) ?: "?", ivar_getTypeEncoding(ivs[v]) ?: "?", ivar_getOffset(ivs[v]));
                    }
                    if (ivs) free(ivs);
                }
            }
        }
        if (ocNames) free(ocNames);
    }

    int strCount = 0;
    if (hdr && hdr->magic == MH_MAGIC_64) {
        const uint8_t *cstringPtr = NULL;
        uint64_t cstringSize = 0;
        const uint8_t *cmdPtr = (const uint8_t *)(hdr + 1);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            const struct load_command *lc = (const struct load_command *)cmdPtr;
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                    for (uint32_t s = 0; s < seg->nsects; s++) {
                        if (strcmp(secs[s].sectname, "__cstring") == 0) {
                            cstringPtr = (const uint8_t *)(secs[s].addr + (uint64_t)slide);
                            cstringSize = secs[s].size;
                        }
                    }
                }
            }
            cmdPtr += lc->cmdsize;
        }
        if (cstringPtr && cstringSize > 0 && cstringSize < 64 * 1024 * 1024) {
            fprintf(fp, "\n--- Durak / Protocol / Card Strings (max 900) ---\n");
            uint64_t off = 0;
            while (off < cstringSize) {
                const char *s = (const char *)(cstringPtr + off);
                uint64_t rem = cstringSize - off;
                size_t len = strnlen(s, (size_t)rem);
                if (len >= 3 && len <= 120 && !isSdkNoise(s) && isDurakKeyword(s)) {
                    BOOL ok = YES;
                    for (size_t k = 0; k < len; k++) {
                        unsigned char ch = (unsigned char)s[k];
                        if (ch < 32 || ch > 126) { ok = NO; break; }
                    }
                    if (ok) {
                        strCount++;
                        if (strCount <= 900) fprintf(fp, "  [0x%llx] %s\n", (unsigned long long)off, s);
                    }
                }
                off += len + 1;
            }
        }
    }

    fprintf(fp, "\n--- Bundle Top Files ---\n");
    if (bundlePath && bundlePath[0]) {
        @autoreleasepool {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:[NSString stringWithUTF8String:bundlePath] error:nil];
            int n = 0;
            for (NSString *it in items) {
                if (n++ >= 120) break;
                fprintf(fp, "  %s\n", it.UTF8String);
            }
        }
    }

    fprintf(fp, "\n=== SUMMARY: ObjC=%d  Strings=%d  NetHooks=%d ===\n", clsPrinted, strCount, gHookedNetSyms);
    fclose(fp);
    if (outClasses) *outClasses = clsPrinted;
    if (outStrings) *outStrings = strCount;
    return 0;
}

// ================= SWIZZLED NSJSONSerialization & NSStream =================
static id dr_swizzled_jsonRead(id self, SEL _cmd, NSData *data, NSJSONReadingOptions opt, NSError **err) {
    if (gSniffActive && data && data.length > 0 && data.length < 32768) {
        appendSniffLog("JSON_IN", (const uint8_t *)data.bytes, (size_t)data.length);
    }
    return ((id (*)(id, SEL, NSData *, NSJSONReadingOptions, NSError **))gOrigJSONRead)(self, _cmd, data, opt, err);
}

static NSData *dr_swizzled_jsonWrite(id self, SEL _cmd, id obj, NSJSONWritingOptions opt, NSError **err) {
    NSData *res = ((NSData *(*)(id, SEL, id, NSJSONWritingOptions, NSError **))gOrigJSONWrite)(self, _cmd, obj, opt, err);
    if (gSniffActive && res && res.length > 0 && res.length < 32768) {
        appendSniffLog("JSON_OUT", (const uint8_t *)res.bytes, (size_t)res.length);
    }
    return res;
}

static NSInteger dr_swizzled_streamRead(id self, SEL _cmd, uint8_t *buf, NSUInteger len) {
    NSInteger r = ((NSInteger (*)(id, SEL, uint8_t *, NSUInteger))gOrigStreamRead)(self, _cmd, buf, len);
    if (gSniffActive && r > 0 && buf) {
        appendSniffLog("STRM_IN", buf, (size_t)r);
    }
    return r;
}

static NSInteger dr_swizzled_streamWrite(id self, SEL _cmd, const uint8_t *buf, NSUInteger len) {
    if (gSniffActive && buf && len > 0 && len < 65536) {
        appendSniffLog("STRM_OUT", buf, (size_t)len);
    }
    return ((NSInteger (*)(id, SEL, const uint8_t *, NSUInteger))gOrigStreamWrite)(self, _cmd, buf, len);
}

// ================= FLOATING UI: [SCAN] + [SNIFF] =================
@interface DRPassView : UIView
@end
@implementation DRPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface DRScannerUI : NSObject
@property (nonatomic, strong) DRPassView *overlay;
@property (nonatomic, strong) UIButton *scanBtn, *sniffBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *win;
@property (nonatomic, assign) BOOL busy;
@end

@implementation DRScannerUI
+ (instancetype)shared {
    static DRScannerUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [DRScannerUI new]; });
    return s;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.win = win;
    self.overlay = [[DRPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    CGFloat w = win.bounds.size.width;
    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scanBtn.frame = CGRectMake(w - 178, 52, 78, 32);
    [self.scanBtn setTitle:@"SCAN" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    self.scanBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.56 blue:0.92 alpha:0.95];
    self.scanBtn.layer.cornerRadius = 16;
    [self.scanBtn addTarget:self action:@selector(onTapScan) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.scanBtn];

    self.sniffBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.sniffBtn.frame = CGRectMake(w - 94, 52, 82, 32);
    [self.sniffBtn setTitle:@"SNIFF" forState:UIControlStateNormal];
    [self.sniffBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.sniffBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    self.sniffBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.32 alpha:0.95];
    self.sniffBtn.layer.cornerRadius = 16;
    [self.sniffBtn addTarget:self action:@selector(onTapSniff) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.sniffBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 252, 88, 240, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = [NSString stringWithFormat:@"DURAK SCAN v1 | Net:%d", gHookedNetSyms];
    [self.overlay addSubview:self.statusLbl];
}

- (UIViewController *)topVC {
    UIViewController *vc = self.win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)shareFileAtPath:(NSString *)path anchor:(UIView *)anchor {
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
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
    self.statusLbl.text = @"Сканирую Дурак Онлайн...";
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"durak_scan.txt"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int nCls = 0, nStr = 0;
        int rc = runDurakScanToFile(outPath.UTF8String, bundlePath.UTF8String, &nCls, &nStr);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (rc == 0) {
                self.statusLbl.text = [NSString stringWithFormat:@"OK: Cls=%d Str=%d", nCls, nStr];
                [self shareFileAtPath:outPath anchor:self.scanBtn];
            } else {
                self.statusLbl.text = [NSString stringWithFormat:@"Ошибка скана: %d", rc];
            }
        });
    });
}

- (void)onTapSniff {
    if (!gSniffActive) {
        pthread_mutex_lock(&gSniffLock);
        gSniffLen = 0;
        gPacketCount = 0;
        gSniffBuf[0] = 0;
        pthread_mutex_unlock(&gSniffLock);
        gSniffActive = YES;
        [self.sniffBtn setTitle:@"STOP●" forState:UIControlStateNormal];
        self.sniffBtn.backgroundColor = [UIColor colorWithRed:0.88 green:0.20 blue:0.18 alpha:0.96];
        self.statusLbl.text = @"Запись пакетов: сыграй 2-3 хода!";
    } else {
        gSniffActive = NO;
        [self.sniffBtn setTitle:@"SNIFF" forState:UIControlStateNormal];
        self.sniffBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.32 alpha:0.95];

        NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"durak_net.txt"];
        pthread_mutex_lock(&gSniffLock);
        FILE *fp = fopen(outPath.UTF8String, "w");
        if (fp) {
            fprintf(fp, "=== DURAK ONLINE PACKET LOG (packets=%d, bytes=%zu) ===\n", gPacketCount, gSniffLen);
            if (gSniffLen > 0) fwrite(gSniffBuf, 1, gSniffLen, fp);
            fclose(fp);
        }
        int cnt = gPacketCount;
        pthread_mutex_unlock(&gSniffLock);

        self.statusLbl.text = [NSString stringWithFormat:@"Сохранено пакетов: %d", cnt];
        [self shareFileAtPath:outPath anchor:self.sniffBtn];
    }
}
@end

static UIWindow *drActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}

__attribute__((constructor))
static void initDurakScanner(void) {
    installNetHooks();

    Method mR = class_getClassMethod([NSJSONSerialization class], @selector(JSONObjectWithData:options:error:));
    if (mR) gOrigJSONRead = method_setImplementation(mR, (IMP)dr_swizzled_jsonRead);

    Method mW = class_getClassMethod([NSJSONSerialization class], @selector(dataWithJSONObject:options:error:));
    if (mW) gOrigJSONWrite = method_setImplementation(mW, (IMP)dr_swizzled_jsonWrite);

    Class inCls = NSClassFromString(@"__NSCFInputStream") ?: [NSInputStream class];
    Method mSR = class_getInstanceMethod(inCls, @selector(read:maxLength:));
    if (mSR) gOrigStreamRead = method_setImplementation(mSR, (IMP)dr_swizzled_streamRead);

    Class outCls = NSClassFromString(@"__NSCFOutputStream") ?: [NSOutputStream class];
    Method mSW = class_getInstanceMethod(outCls, @selector(write:maxLength:));
    if (mSW) gOrigStreamWrite = method_setImplementation(mSW, (IMP)dr_swizzled_streamWrite);

    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = drActiveWindow();
            if (w) { [[DRScannerUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
