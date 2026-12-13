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
#import <time.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <ctype.h>

// ================= CATS EMPIRE (ADOBE AIR) SAFE SCANNER + SPLIT NET/SPEED v2.1 =================
#define NET_BUF_SIZE (320 * 1024)

static pthread_mutex_t gNetLock = PTHREAD_MUTEX_INITIALIZER;
static char   gNetBuf[NET_BUF_SIZE];
static size_t gNetLen = 0;
static volatile BOOL gNetActive = NO;
static int gPacketCount = 0;
static int gSkippedNoise = 0;
static int gNetHookedSyms = 0;
static int gSpeedHookedSyms = 0;
static int gSkippedRO = 0;
static BOOL gNetHooksInstalled = NO;
static BOOL gSpeedHooksInstalled = NO;

// Speedhack state (STRICTLY per-clock monotonic, never mixes clock IDs!)
static pthread_mutex_t gTimeLock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gMachBaseReal = 0, gMachBaseVirt = 0;
static double   gCABaseReal = 0.0, gCABaseVirt = 0.0;
static double   gMonoBaseReal = 0.0, gMonoBaseVirt = 0.0;
static double   gSpeedMult = 1.0;

// Original function pointers
static CFIndex  (*orig_CFReadStreamRead)(CFReadStreamRef, UInt8 *, CFIndex) = NULL;
static CFIndex  (*orig_CFWriteStreamWrite)(CFWriteStreamRef, const UInt8 *, CFIndex) = NULL;
static void    *(*orig_CFHTTPMsgCreateReq)(CFAllocatorRef, CFStringRef, CFURLRef, CFStringRef) = NULL;
static void     (*orig_CFHTTPMsgSetBody)(void *, CFDataRef) = NULL;
static int32_t  (*orig_SSLRead)(void *, void *, size_t, size_t *) = NULL;
static int32_t  (*orig_SSLWrite)(void *, const void *, size_t, size_t *) = NULL;
static ssize_t  (*orig_recv)(int, void *, size_t, int) = NULL;
static ssize_t  (*orig_send)(int, const void *, size_t, int) = NULL;
static uint64_t (*orig_mach_absolute_time)(void) = NULL;
static double   (*orig_CACurrentMediaTime)(void) = NULL;
static int      (*orig_clock_gettime)(clockid_t, struct timespec *) = NULL;

static IMP gOrigDataTaskReq = NULL;
static IMP gOrigConnInit = NULL;

static BOOL isNoiseTraffic(const char *s, size_t len) {
    if (!s || len == 0) return YES;
    char tmp[512];
    size_t cp = (len < sizeof(tmp) - 1) ? len : (sizeof(tmp) - 1);
    memcpy(tmp, s, cp);
    tmp[cp] = 0;
    static const char *noise[] = {
        "facebook.com", "fbcdn.", "unityads.unity3d.com", "unity3d.com",
        "firebase", "googleapis.com", "google-analytics", "app-measurement",
        "crashlytics", "applovin", "doubleclick", "adjust.com", "appsflyer",
        "batch_app_id", "mobile_sdk_gk", "app_events_feature_bitmask", NULL
    };
    for (int i = 0; noise[i]; i++) {
        if (strcasestr(tmp, noise[i])) return YES;
    }
    return NO;
}

static void appendNetLog(const char *tag, const uint8_t *data, size_t len) {
    if (!gNetActive || !data || len == 0) return;
    if (isNoiseTraffic((const char *)data, len)) {
        gSkippedNoise++;
        return;
    }
    if (len > 2048) len = 2048;

    pthread_mutex_lock(&gNetLock);
    if (gNetLen + 160 < NET_BUF_SIZE) {
        gPacketCount++;
        int n = snprintf(gNetBuf + gNetLen, NET_BUF_SIZE - gNetLen,
                         "\n[%s #%d len=%zu]\n", tag, gPacketCount, len);
        if (n > 0) gNetLen += (size_t)n;

        size_t printable = 0;
        for (size_t i = 0; i < len; i++) {
            uint8_t c = data[i];
            if ((c >= 32 && c <= 126) || c == '\n' || c == '\r' || c == '\t' || c >= 128) printable++;
        }

        if (printable * 10 >= len * 6) {
            for (size_t i = 0; i < len && gNetLen + 4 < NET_BUF_SIZE; i++) {
                uint8_t c = data[i];
                if (c == '\r') continue;
                else if (c >= 32 || c == '\n' || c == '\t' || c >= 128) gNetBuf[gNetLen++] = (char)c;
                else gNetBuf[gNetLen++] = '.';
            }
        } else {
            size_t hlen = (len > 160) ? 160 : len;
            for (size_t i = 0; i < hlen && gNetLen + 4 < NET_BUF_SIZE; i++) {
                int w = snprintf(gNetBuf + gNetLen, NET_BUF_SIZE - gNetLen, "%02X ", data[i]);
                if (w > 0) gNetLen += (size_t)w;
            }
            if (gNetLen + 12 < NET_BUF_SIZE) {
                int w = snprintf(gNetBuf + gNetLen, NET_BUF_SIZE - gNetLen, "\nASCII: ");
                if (w > 0) gNetLen += (size_t)w;
                for (size_t i = 0; i < hlen && gNetLen + 3 < NET_BUF_SIZE; i++) {
                    uint8_t c = data[i];
                    gNetBuf[gNetLen++] = (c >= 32 && c <= 126) ? (char)c : '.';
                }
            }
        }
        if (gNetLen + 2 < NET_BUF_SIZE) gNetBuf[gNetLen++] = '\n';
        gNetBuf[gNetLen] = 0;
    }
    pthread_mutex_unlock(&gNetLock);
}

// ================= SAFE SPEEDHACK (ONLY CLOCK_MONOTONIC + MACH + CA) =================
static uint64_t hk_mach_absolute_time(void) {
    uint64_t realNow = orig_mach_absolute_time ? orig_mach_absolute_time() : 0;
    pthread_mutex_lock(&gTimeLock);
    if (gMachBaseReal == 0) {
        gMachBaseReal = realNow;
        gMachBaseVirt = realNow;
    }
    uint64_t d = (realNow >= gMachBaseReal) ? (realNow - gMachBaseReal) : 0;
    uint64_t virt = gMachBaseVirt + (uint64_t)((double)d * gSpeedMult);
    pthread_mutex_unlock(&gTimeLock);
    return virt;
}

static double hk_CACurrentMediaTime(void) {
    double realNow = orig_CACurrentMediaTime ? orig_CACurrentMediaTime() : 0.0;
    pthread_mutex_lock(&gTimeLock);
    if (gCABaseReal == 0.0) {
        gCABaseReal = realNow;
        gCABaseVirt = realNow;
    }
    double d = (realNow >= gCABaseReal) ? (realNow - gCABaseReal) : 0.0;
    double virt = gCABaseVirt + d * gSpeedMult;
    pthread_mutex_unlock(&gTimeLock);
    return virt;
}

static int hk_clock_gettime(clockid_t clk_id, struct timespec *tp) {
    int rc = orig_clock_gettime ? orig_clock_gettime(clk_id, tp) : -1;
    // Масштабируем ТОЛЬКО CLOCK_MONOTONIC — не трогаем REALTIME, UPTIME_RAW и CPUTIME!
    if (rc == 0 && tp && clk_id == CLOCK_MONOTONIC) {
        double realSec = (double)tp->tv_sec + (double)tp->tv_nsec * 1e-9;
        pthread_mutex_lock(&gTimeLock);
        if (gMonoBaseReal == 0.0) {
            gMonoBaseReal = realSec;
            gMonoBaseVirt = realSec;
        }
        double d = (realSec >= gMonoBaseReal) ? (realSec - gMonoBaseReal) : 0.0;
        double virtSec = gMonoBaseVirt + d * gSpeedMult;
        pthread_mutex_unlock(&gTimeLock);
        time_t s = (time_t)virtSec;
        long ns = (long)((virtSec - (double)s) * 1e9);
        if (ns < 0) ns = 0;
        if (ns >= 1000000000L) { s++; ns -= 1000000000L; }
        tp->tv_sec = s;
        tp->tv_nsec = ns;
    }
    return rc;
}

static void setSpeedMultiplier(double newMult) {
    uint64_t mNow = orig_mach_absolute_time ? orig_mach_absolute_time() : 0;
    double caNow = orig_CACurrentMediaTime ? orig_CACurrentMediaTime() : 0.0;
    struct timespec ts = {0, 0};
    double clkNow = 0.0;
    if (orig_clock_gettime && orig_clock_gettime(CLOCK_MONOTONIC, &ts) == 0) {
        clkNow = (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
    }

    pthread_mutex_lock(&gTimeLock);
    if (mNow > 0) {
        if (gMachBaseReal == 0) { gMachBaseReal = mNow; gMachBaseVirt = mNow; }
        else {
            uint64_t d = (mNow >= gMachBaseReal) ? (mNow - gMachBaseReal) : 0;
            gMachBaseVirt += (uint64_t)((double)d * gSpeedMult);
            gMachBaseReal = mNow;
        }
    }
    if (caNow > 0.0) {
        if (gCABaseReal == 0.0) { gCABaseReal = caNow; gCABaseVirt = caNow; }
        else {
            double d = (caNow >= gCABaseReal) ? (caNow - gCABaseReal) : 0.0;
            gCABaseVirt += d * gSpeedMult;
            gCABaseReal = caNow;
        }
    }
    if (clkNow > 0.0) {
        if (gMonoBaseReal == 0.0) { gMonoBaseReal = clkNow; gMonoBaseVirt = clkNow; }
        else {
            double d = (clkNow >= gMonoBaseReal) ? (clkNow - gMonoBaseReal) : 0.0;
            gMonoBaseVirt += d * gSpeedMult;
            gMonoBaseReal = clkNow;
        }
    }
    gSpeedMult = newMult;
    pthread_mutex_unlock(&gTimeLock);
}

// ================= ADOBE AIR NETWORK HOOKS =================
static CFIndex hk_CFReadStreamRead(CFReadStreamRef stream, UInt8 *buffer, CFIndex bufferLength) {
    CFIndex r = orig_CFReadStreamRead ? orig_CFReadStreamRead(stream, buffer, bufferLength) : -1;
    if (gNetActive && r > 0 && buffer) {
        appendNetLog("CF_IN", (const uint8_t *)buffer, (size_t)r);
    }
    return r;
}

static CFIndex hk_CFWriteStreamWrite(CFWriteStreamRef stream, const UInt8 *buffer, CFIndex bufferLength) {
    if (gNetActive && buffer && bufferLength > 0 && bufferLength < 65536) {
        appendNetLog("CF_OUT", (const uint8_t *)buffer, (size_t)bufferLength);
    }
    return orig_CFWriteStreamWrite ? orig_CFWriteStreamWrite(stream, buffer, bufferLength) : -1;
}

static void *hk_CFHTTPMsgCreateReq(CFAllocatorRef alloc, CFStringRef method, CFURLRef url, CFStringRef ver) {
    if (gNetActive && url) {
        CFStringRef uStr = CFURLGetString(url);
        char mBuf[32] = "GET", uBuf[768] = {0}, out[832] = {0};
        if (method) CFStringGetCString(method, mBuf, sizeof(mBuf), kCFStringEncodingUTF8);
        if (uStr)   CFStringGetCString(uStr, uBuf, sizeof(uBuf), kCFStringEncodingUTF8);
        int n = snprintf(out, sizeof(out), "%s %s", mBuf, uBuf);
        if (n > 0) appendNetLog("CFHTTP_REQ", (const uint8_t *)out, (size_t)n);
    }
    return orig_CFHTTPMsgCreateReq ? orig_CFHTTPMsgCreateReq(alloc, method, url, ver) : NULL;
}

static void hk_CFHTTPMsgSetBody(void *msg, CFDataRef body) {
    if (gNetActive && body) {
        CFIndex blen = CFDataGetLength(body);
        const UInt8 *bp = CFDataGetBytePtr(body);
        if (bp && blen > 0 && blen < 65536) {
            appendNetLog("CFHTTP_BODY", (const uint8_t *)bp, (size_t)blen);
        }
    }
    if (orig_CFHTTPMsgSetBody) orig_CFHTTPMsgSetBody(msg, body);
}

static int32_t hk_SSLRead(void *ctx, void *data, size_t dataLength, size_t *processed) {
    int32_t st = orig_SSLRead ? orig_SSLRead(ctx, data, dataLength, processed) : -1;
    if (gNetActive && processed && *processed > 0 && data) {
        appendNetLog("SSL_IN", (const uint8_t *)data, *processed);
    }
    return st;
}

static int32_t hk_SSLWrite(void *ctx, const void *data, size_t dataLength, size_t *processed) {
    if (gNetActive && data && dataLength > 0 && dataLength < 65536) {
        appendNetLog("SSL_OUT", (const uint8_t *)data, dataLength);
    }
    return orig_SSLWrite ? orig_SSLWrite(ctx, data, dataLength, processed) : -1;
}

static ssize_t hk_recv(int fd, void *buf, size_t len, int flags) {
    ssize_t r = orig_recv ? orig_recv(fd, buf, len, flags) : -1;
    if (gNetActive && r > 0 && buf) {
        appendNetLog("TCP_IN", (const uint8_t *)buf, (size_t)r);
    }
    return r;
}

static ssize_t hk_send(int fd, const void *buf, size_t len, int flags) {
    if (gNetActive && buf && len > 0 && len < 65536) {
        appendNetLog("TCP_OUT", (const uint8_t *)buf, len);
    }
    return orig_send ? orig_send(fd, buf, len, flags) : -1;
}

// ================= SAFE BOUNDS-CHECKED MACH-O REBINDING =================
typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} CERebind;

static BOOL makePtrWritable(void *addr) {
    uintptr_t page = (uintptr_t)addr & ~(uintptr_t)(vm_page_size - 1);
    kern_return_t kr = vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                                  VM_PROT_READ | VM_PROT_WRITE);
    if (kr == KERN_SUCCESS) return YES;
    kr = vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                    VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    return (kr == KERN_SUCCESS);
}

static int rebindMainBinary(CERebind *rebinds, size_t nRebinds) {
    int hooked = 0;
    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return 0;

    const struct segment_command_64 *linkedit_seg = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;

    const uint8_t *cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit_seg = seg;
        } else if (lc->cmd == LC_SYMTAB) symtab_cmd = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysymtab_cmd = (const struct dysymtab_command *)lc;
        cmdPtr += lc->cmdsize;
    }
    if (!linkedit_seg || !symtab_cmd || !dysymtab_cmd || dysymtab_cmd->nindirectsyms == 0) return 0;

    uintptr_t lb = (uintptr_t)slide + (uintptr_t)linkedit_seg->vmaddr - (uintptr_t)linkedit_seg->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(lb + symtab_cmd->symoff);
    const char *strtab = (const char *)(lb + symtab_cmd->stroff);
    const uint32_t *ind = (const uint32_t *)(lb + dysymtab_cmd->indirectsymoff);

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
                    if (st != S_LAZY_SYMBOL_POINTERS && st != S_NON_LAZY_SYMBOL_POINTERS) continue;
                    if (secs[s].size < sizeof(void *)) continue;
                    size_t count = (size_t)(secs[s].size / sizeof(void *));
                    if ((uint64_t)secs[s].reserved1 + (uint64_t)count > (uint64_t)dysymtab_cmd->nindirectsyms) continue;

                    const uint32_t *indices = ind + secs[s].reserved1;
                    void **bindings = (void **)((uintptr_t)slide + (uintptr_t)secs[s].addr);
                    for (size_t k = 0; k < count; k++) {
                        uint32_t si = indices[k];
                        if (si == INDIRECT_SYMBOL_ABS || si == INDIRECT_SYMBOL_LOCAL ||
                            si == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) || si >= symtab_cmd->nsyms) continue;
                        uint32_t so = symtab[si].n_un.n_strx;
                        if (so >= symtab_cmd->strsize) continue;
                        const char *sn = strtab + so;
                        if (!sn || sn[0] != '_') continue;
                        const char *clean = sn + 1;
                        for (size_t r = 0; r < nRebinds; r++) {
                            if (strcmp(clean, rebinds[r].name) == 0) {
                                if (isDataConst && !makePtrWritable(&bindings[k])) { gSkippedRO++; break; }
                                if (rebinds[r].replaced && *(rebinds[r].replaced) == NULL) {
                                    void *realFn = dlsym(RTLD_DEFAULT, clean);
                                    *(rebinds[r].replaced) = realFn ? realFn : bindings[k];
                                }
                                bindings[k] = rebinds[r].replacement;
                                hooked++;
                                break;
                            }
                        }
                    }
                }
            }
        }
        cmdPtr += lc->cmdsize;
    }
    return hooked;
}

static void logObjCRequest(const char *tag, NSURLRequest *req) {
    if (!gNetActive || !req) return;
    NSString *url = req.URL.absoluteString ?: @"";
    if (isNoiseTraffic(url.UTF8String, strlen(url.UTF8String))) { gSkippedNoise++; return; }
    NSString *method = req.HTTPMethod ?: @"GET";
    NSData *body = req.HTTPBody;
    NSString *bodyStr = @"";
    if (body && body.length > 0 && body.length < 4096) {
        bodyStr = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: [NSString stringWithFormat:@"<bin %lu>", (unsigned long)body.length];
    }
    NSString *msg = [NSString stringWithFormat:@"%@ %@\nBODY: %@", method, url, bodyStr];
    appendNetLog(tag, (const uint8_t *)msg.UTF8String, strlen(msg.UTF8String));
}

static id ce_dataTaskReq(id self, SEL _cmd, NSURLRequest *req, void (^cb)(NSData *, NSURLResponse *, NSError *)) {
    if (gNetActive && req) logObjCRequest("NSURL_REQ", req);
    void (^wrap)(NSData *, NSURLResponse *, NSError *) = cb ? ^(NSData *d, NSURLResponse *r, NSError *e) {
        if (gNetActive && d && d.length > 0 && d.length < 32768) {
            NSString *u = r.URL.absoluteString ?: @"";
            if (!isNoiseTraffic(u.UTF8String, strlen(u.UTF8String))) {
                NSString *b = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"<bin>";
                NSString *m = [NSString stringWithFormat:@"RESP %@\n%@", u, b];
                appendNetLog("NSURL_RES", (const uint8_t *)m.UTF8String, strlen(m.UTF8String));
            }
        }
        cb(d, r, e);
    } : nil;
    return ((id (*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)))gOrigDataTaskReq)(self, _cmd, req, wrap);
}

static id ce_connInit(id self, SEL _cmd, NSURLRequest *req, id del) {
    if (gNetActive && req) logObjCRequest("NSCONN_REQ", req);
    return ((id (*)(id, SEL, NSURLRequest *, id))gOrigConnInit)(self, _cmd, req, del);
}

static void installNetHooksOnly(void) {
    if (gNetHooksInstalled) return;
    gNetHooksInstalled = YES;

    orig_CFReadStreamRead    = dlsym(RTLD_DEFAULT, "CFReadStreamRead");
    orig_CFWriteStreamWrite  = dlsym(RTLD_DEFAULT, "CFWriteStreamWrite");
    orig_CFHTTPMsgCreateReq  = dlsym(RTLD_DEFAULT, "CFHTTPMessageCreateRequest");
    orig_CFHTTPMsgSetBody    = dlsym(RTLD_DEFAULT, "CFHTTPMessageSetBody");
    orig_SSLRead             = dlsym(RTLD_DEFAULT, "SSLRead");
    orig_SSLWrite            = dlsym(RTLD_DEFAULT, "SSLWrite");
    orig_recv                = dlsym(RTLD_DEFAULT, "recv");
    orig_send                = dlsym(RTLD_DEFAULT, "send");

    CERebind netRebinds[] = {
        { "CFReadStreamRead",           (void *)hk_CFReadStreamRead,    (void **)&orig_CFReadStreamRead },
        { "CFWriteStreamWrite",         (void *)hk_CFWriteStreamWrite,  (void **)&orig_CFWriteStreamWrite },
        { "CFHTTPMessageCreateRequest", (void *)hk_CFHTTPMsgCreateReq,  (void **)&orig_CFHTTPMsgCreateReq },
        { "CFHTTPMessageSetBody",       (void *)hk_CFHTTPMsgSetBody,    (void **)&orig_CFHTTPMsgSetBody },
        { "SSLRead",                    (void *)hk_SSLRead,             (void **)&orig_SSLRead },
        { "SSLWrite",                   (void *)hk_SSLWrite,            (void **)&orig_SSLWrite },
        { "recv",                       (void *)hk_recv,                (void **)&orig_recv },
        { "send",                       (void *)hk_send,                (void **)&orig_send },
    };
    gNetHookedSyms = rebindMainBinary(netRebinds, sizeof(netRebinds) / sizeof(netRebinds[0]));

    Method mDT = class_getInstanceMethod([NSURLSession class], @selector(dataTaskWithRequest:completionHandler:));
    if (mDT) gOrigDataTaskReq = method_setImplementation(mDT, (IMP)ce_dataTaskReq);
    Class connCls = NSClassFromString(@"NSURLConnection");
    if (connCls) {
        Method mC = class_getInstanceMethod(connCls, @selector(initWithRequest:delegate:));
        if (mC) gOrigConnInit = method_setImplementation(mC, (IMP)ce_connInit);
    }
}

static void installSpeedHooksOnly(void) {
    if (gSpeedHooksInstalled) return;
    gSpeedHooksInstalled = YES;

    orig_mach_absolute_time  = dlsym(RTLD_DEFAULT, "mach_absolute_time");
    orig_CACurrentMediaTime  = dlsym(RTLD_DEFAULT, "CACurrentMediaTime");
    orig_clock_gettime       = dlsym(RTLD_DEFAULT, "clock_gettime");

    CERebind spdRebinds[] = {
        { "mach_absolute_time", (void *)hk_mach_absolute_time, (void **)&orig_mach_absolute_time },
        { "CACurrentMediaTime", (void *)hk_CACurrentMediaTime, (void **)&orig_CACurrentMediaTime },
        { "clock_gettime",      (void *)hk_clock_gettime,      (void **)&orig_clock_gettime },
    };
    gSpeedHookedSyms = rebindMainBinary(spdRebinds, sizeof(spdRebinds) / sizeof(spdRebinds[0]));
}

// ================= ADOBE AIR BUNDLE & SERVER SCANNER =================
static BOOL isAirBoilerplate(const char *s) {
    static const char *skip[] = {
        "adobe.com", "macromedia.com", "w3.org", "apple.com", "firebase", "google",
        "facebook", "fbcdn", "unity3d", "unityads", "applovin", "crashlytics",
        "openssl", "boringssl", "protobuf", "nanopb", "wxlift", "schemas.xml", NULL
    };
    for (int i = 0; skip[i]; i++) if (strcasestr(s, skip[i])) return YES;
    return NO;
}

static BOOL isInterestingAirString(const char *s) {
    if (isAirBoilerplate(s)) return NO;
    static const char *kws[] = {
        "http://", "https://", "ws://", "wss://", ".swf", ".json", ".xml", ".dat",
        "cats", "empire", "mobitale", "clan", "raid", "fish", "charm", "yard",
        "safe", "pyramid", "boss", "steal", "attack", "breed", "reward", "quest",
        "promo", "bonus", "tournament", "energy", "heal", "shop", "buy", NULL
    };
    for (int i = 0; kws[i]; i++) if (strcasestr(s, kws[i])) return YES;
    return NO;
}

static int runAirScanToFile(const char *outPath, const char *bundlePath, int *outFiles, int *outHits) {
    if (outFiles) *outFiles = 0;
    if (outHits) *outHits = 0;
    FILE *fp = fopen(outPath, "w");
    if (!fp) return -1;

    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    fprintf(fp, "=== CATS EMPIRE (ADOBE AIR) DEEP SCAN v2.1 ===\n");
    fprintf(fp, "NetHooks=%d SpeedHooks=%d SkippedRO=%d\n\n", gNetHookedSyms, gSpeedHookedSyms, gSkippedRO);

    if (hdr && hdr->magic == MH_MAGIC_64) {
        const struct segment_command_64 *linkedit_seg = NULL;
        const struct symtab_command *symtab_cmd = NULL;
        const uint8_t *cs = NULL; uint64_t csz = 0;
        const uint8_t *cp = (const uint8_t *)(hdr + 1);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            const struct load_command *lc = (const struct load_command *)cp;
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit_seg = seg;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                    for (uint32_t s = 0; s < seg->nsects; s++) {
                        if (strcmp(secs[s].sectname, "__cstring") == 0) {
                            cs = (const uint8_t *)(secs[s].addr + (uint64_t)slide);
                            csz = secs[s].size;
                        }
                    }
                }
            } else if (lc->cmd == LC_SYMTAB) symtab_cmd = (const struct symtab_command *)lc;
            cp += lc->cmdsize;
        }

        if (linkedit_seg && symtab_cmd) {
            fprintf(fp, "--- Imported Net / Time / SSL Symbols ---\n");
            uintptr_t lb = (uintptr_t)slide + (uintptr_t)linkedit_seg->vmaddr - (uintptr_t)linkedit_seg->fileoff;
            const struct nlist_64 *symtab = (const struct nlist_64 *)(lb + symtab_cmd->symoff);
            const char *strtab = (const char *)(lb + symtab_cmd->stroff);
            int sc = 0;
            for (uint32_t i = 0; i < symtab_cmd->nsyms && sc < 120; i++) {
                uint32_t so = symtab[i].n_un.n_strx;
                if (so >= symtab_cmd->strsize) continue;
                const char *sn = strtab + so;
                if (sn[0] == '_' && (strcasestr(sn, "CFReadStream") || strcasestr(sn, "CFWriteStream") ||
                    strcasestr(sn, "CFHTTP") || strcasestr(sn, "SSL") || strcasestr(sn, "socket") ||
                    strcasestr(sn, "send") || strcasestr(sn, "recv") || strcasestr(sn, "connect") ||
                    strcasestr(sn, "gettime") || strcasestr(sn, "mach_absolute") || strcasestr(sn, "MediaTime") ||
                    strcasestr(sn, "URLSession") || strcasestr(sn, "URLConnection"))) {
                    fprintf(fp, "  %s\n", sn);
                    sc++;
                }
            }
        }

        int hits = 0;
        if (cs && csz > 0 && csz < 64 * 1024 * 1024) {
            fprintf(fp, "\n--- Game URLs & Cats Empire Strings (max 600) ---\n");
            uint64_t off = 0;
            while (off < csz && hits < 600) {
                const char *s = (const char *)(cs + off);
                size_t len = strnlen(s, (size_t)(csz - off));
                if (len >= 5 && len <= 180 && isInterestingAirString(s)) {
                    BOOL ok = YES;
                    for (size_t k = 0; k < len; k++) {
                        unsigned char ch = (unsigned char)s[k];
                        if (ch < 32 || ch > 126) { ok = NO; break; }
                    }
                    if (ok) { fprintf(fp, "  %s\n", s); hits++; }
                }
                off += len + 1;
            }
        }
        if (outHits) *outHits = hits;
    }

    int fcnt = 0;
    fprintf(fp, "\n--- Bundle Files (max 300) ---\n");
    if (bundlePath && bundlePath[0]) {
        @autoreleasepool {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *root = [NSString stringWithUTF8String:bundlePath];
            NSArray<NSString *> *top = [fm contentsOfDirectoryAtPath:root error:nil];
            for (NSString *it in top) {
                if (fcnt >= 300) break;
                NSString *full = [root stringByAppendingPathComponent:it];
                BOOL isDir = NO;
                [fm fileExistsAtPath:full isDirectory:&isDir];
                if (isDir) {
                    fprintf(fp, "  [DIR] %s/\n", it.UTF8String); fcnt++;
                    if ([it isEqualToString:@"Frameworks"] || [it hasPrefix:@"_CodeSignature"]) continue;
                    NSArray<NSString *> *sub = [fm contentsOfDirectoryAtPath:full error:nil];
                    int sc = 0;
                    for (NSString *si in sub) {
                        if (sc >= 45 || fcnt >= 300) break;
                        fprintf(fp, "        %s/%s\n", it.UTF8String, si.UTF8String);
                        sc++; fcnt++;
                    }
                    if ((int)sub.count > sc) fprintf(fp, "        ... (%lu total)\n", (unsigned long)sub.count);
                } else {
                    NSDictionary *attr = [fm attributesOfItemAtPath:full error:nil];
                    unsigned long long sz = [attr[NSFileSize] unsignedLongLongValue];
                    fprintf(fp, "  [FILE] %s (%llu bytes)\n", it.UTF8String, sz); fcnt++;
                }
            }
            NSString *xmlPath = [root stringByAppendingPathComponent:@"META-INF/AIR/application.xml"];
            NSData *xd = [NSData dataWithContentsOfFile:xmlPath];
            if (xd && xd.length > 0 && xd.length < 32768) {
                fprintf(fp, "\n--- META-INF/AIR/application.xml ---\n");
                fwrite(xd.bytes, 1, (size_t)xd.length, fp);
                fprintf(fp, "\n");
            }
        }
    }
    if (outFiles) *outFiles = fcnt;
    fclose(fp);
    return 0;
}

// ================= FLOATING UI: [x1] + [AIR SCAN] + [AIR NET] =================
@interface CEAirPassView : UIView
@end
@implementation CEAirPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface CEAirUI : NSObject
@property (nonatomic, strong) CEAirPassView *overlay;
@property (nonatomic, strong) UIButton *scanBtn, *netBtn, *spdBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *win;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) int speedIdx;
@end

@implementation CEAirUI
+ (instancetype)shared {
    static CEAirUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [CEAirUI new]; });
    return s;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.win = win;
    self.overlay = [[CEAirPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    CGFloat w = win.bounds.size.width;
    self.spdBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.spdBtn.frame = CGRectMake(w - 236, 48, 52, 32);
    [self.spdBtn setTitle:@"x1" forState:UIControlStateNormal];
    [self.spdBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.spdBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    self.spdBtn.backgroundColor = [UIColor colorWithRed:0.46 green:0.24 blue:0.86 alpha:0.95];
    self.spdBtn.layer.cornerRadius = 16;
    [self.spdBtn addTarget:self action:@selector(onTapSpeed) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.spdBtn];

    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scanBtn.frame = CGRectMake(w - 178, 48, 84, 32);
    [self.scanBtn setTitle:@"AIR SCAN" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    self.scanBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.55 blue:0.92 alpha:0.95];
    self.scanBtn.layer.cornerRadius = 16;
    [self.scanBtn addTarget:self action:@selector(onTapScan) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.scanBtn];

    self.netBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.netBtn.frame = CGRectMake(w - 88, 48, 78, 32);
    [self.netBtn setTitle:@"AIR NET" forState:UIControlStateNormal];
    [self.netBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.netBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    self.netBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.68 blue:0.32 alpha:0.95];
    self.netBtn.layer.cornerRadius = 16;
    [self.netBtn addTarget:self action:@selector(onTapNet) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.netBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 256, 84, 246, 20)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"CATS AIR v2.1 | Готов";
    [self.overlay addSubview:self.statusLbl];
}

- (UIViewController *)topVC {
    UIViewController *vc = self.win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)sharePath:(NSString *)path anchor:(UIView *)anchor {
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

- (void)onTapSpeed {
    installSpeedHooksOnly();
    static const double mults[4] = { 1.0, 2.0, 3.0, 5.0 };
    self.speedIdx = (self.speedIdx + 1) % 4;
    double m = mults[self.speedIdx];
    setSpeedMultiplier(m);
    [self.spdBtn setTitle:[NSString stringWithFormat:@"x%.0f", m] forState:UIControlStateNormal];
    self.spdBtn.backgroundColor = (m > 1.0)
        ? [UIColor colorWithRed:0.90 green:0.42 blue:0.10 alpha:0.96]
        : [UIColor colorWithRed:0.46 green:0.24 blue:0.86 alpha:0.95];
    self.statusLbl.text = [NSString stringWithFormat:@"Скорость x%.0f | Spd:%d", m, gSpeedHookedSyms];
}

- (void)onTapScan {
    if (self.busy) return;
    self.busy = YES;
    self.statusLbl.text = @"Сканирую Adobe AIR...";
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cats_air_scan.txt"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int nf = 0, nh = 0;
        int rc = runAirScanToFile(outPath.UTF8String, bundlePath.UTF8String, &nf, &nh);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (rc == 0) {
                self.statusLbl.text = [NSString stringWithFormat:@"OK: Файлов=%d Стр=%d", nf, nh];
                [self sharePath:outPath anchor:self.scanBtn];
            } else {
                self.statusLbl.text = [NSString stringWithFormat:@"Ошибка скана: %d", rc];
            }
        });
    });
}

- (void)onTapNet {
    if (!gNetActive) {
        installNetHooksOnly();
        pthread_mutex_lock(&gNetLock);
        gNetLen = 0; gPacketCount = 0; gSkippedNoise = 0; gNetBuf[0] = 0;
        pthread_mutex_unlock(&gNetLock);
        gNetActive = YES;
        [self.netBtn setTitle:@"STOP●" forState:UIControlStateNormal];
        self.netBtn.backgroundColor = [UIColor colorWithRed:0.88 green:0.20 blue:0.18 alpha:0.96];
        self.statusLbl.text = [NSString stringWithFormat:@"Запись (Net:%d) — иди в рейд!", gNetHookedSyms];
    } else {
        gNetActive = NO;
        [self.netBtn setTitle:@"AIR NET" forState:UIControlStateNormal];
        self.netBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.68 blue:0.32 alpha:0.95];

        NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cats_air_net.txt"];
        pthread_mutex_lock(&gNetLock);
        FILE *fp = fopen(outPath.UTF8String, "w");
        if (fp) {
            fprintf(fp, "=== CATS EMPIRE AIR NET LOG v2.1 (netHooks=%d ro=%d pkts=%d noiseSkip=%d bytes=%zu) ===\n",
                    gNetHookedSyms, gSkippedRO, gPacketCount, gSkippedNoise, gNetLen);
            if (gNetLen > 0) fwrite(gNetBuf, 1, gNetLen, fp);
            fclose(fp);
        }
        int cnt = gPacketCount;
        pthread_mutex_unlock(&gNetLock);

        self.statusLbl.text = [NSString stringWithFormat:@"Пакетов игры: %d (шум:%d)", cnt, gSkippedNoise];
        [self sharePath:outPath anchor:self.netBtn];
    }
}
@end

static UIWindow *ceAirActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}

__attribute__((constructor))
static void initCatsAirTool(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = ceAirActiveWindow();
            if (w) { [[CEAirUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
