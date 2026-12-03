#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <ctype.h>

// ================= NATIVE C++ / COCOS2D-X MACH-O SCANNER FOR MILKCHOCO =================

static BOOL strHasI(const char *s, const char *sub) {
    if (!s || !sub) return NO;
    return strcasestr(s, sub) != NULL;
}

static BOOL isNoiseString(const char *s) {
    if (!s || !s[0]) return YES;
    static const char *noise[] = {
        "firebase", "google", "applovin", "admob", "facebook", "appsflyer",
        "protobuf", "nanopb", "boringssl", "openssl", "curl_", "sqlite",
        "NSt3__1", "N4absl", "N8firebase", "N6google", "NS_", "UIKit",
        "CoreFoundation", "AVFoundation", "http://", "https://", NULL
    };
    for (int i = 0; noise[i]; i++) {
        if (strcasestr(s, noise[i])) return YES;
    }
    return NO;
}

// Проверяет, похожа ли строка из __cstring на C++ RTTI имя класса (например "11CPlayerUnit", "N7cocos2d6CameraE")
static BOOL looksLikeCppRTTI(const char *s, size_t len) {
    if (len < 4 || len > 110) return NO;
    // Вариант 1: N<digits><ident>...E (класс в namespace, например Cocos2d)
    if (s[0] == 'N' && isdigit((unsigned char)s[1]) && s[len - 1] == 'E') {
        for (size_t i = 0; i < len; i++) {
            unsigned char ch = (unsigned char)s[i];
            if (!(isalnum(ch) || ch == '_')) return NO;
        }
        return YES;
    }
    // Вариант 2: <digits><ClassName> без пробелов, где digits == длине оставшейся части
    if (isdigit((unsigned char)s[0])) {
        size_t pos = 0, num = 0;
        while (pos < len && isdigit((unsigned char)s[pos]) && pos < 3) {
            num = num * 10 + (size_t)(s[pos] - '0');
            pos++;
        }
        if (num >= 3 && pos + num == len && (isalpha((unsigned char)s[pos]) || s[pos] == '_')) {
            for (size_t i = pos; i < len; i++) {
                unsigned char ch = (unsigned char)s[i];
                if (!(isalnum(ch) || ch == '_')) return NO;
            }
            return YES;
        }
    }
    return NO;
}

static BOOL isGameplayKeyword(const char *s) {
    static const char *kws[] = {
        "player", "character", "hero", "enemy", "unit", "avatar", "bot",
        "weapon", "gun", "rifle", "sniper", "pistol", "bullet", "ammo", "shot", "shoot", "fire",
        "recoil", "spread", "reload", "damage", "dmg", "health", "hp", "shield", "armor", "die", "kill",
        "aim", "target", "crosshair", "camera", "fov", "zoom", "scope", "raycast", "hitbox", "head",
        "invisible", "stealth", "ghost", "skill", "ability", "cooltime", "cooldown", "bomb", "grenade",
        "speed", "move", "jump", "gravity", "fly", "wall", "map", "stage", "room", "match", "team",
        "xign", "appsign", "cheat", "hack", "cocos", "Director", "Sprite3D", "Mesh", "Bone", NULL
    };
    for (int i = 0; kws[i]; i++) {
        if (strHasI(s, kws[i])) return YES;
    }
    return NO;
}

static int scanMainMachOToFile(const char *outPath, const char *bundlePath, int *outRTTI, int *outStrings) {
    if (outRTTI) *outRTTI = 0;
    if (outStrings) *outStrings = 0;

    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    const char *imgPath = _dyld_get_image_name(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return -1;

    FILE *fp = fopen(outPath, "w");
    if (!fp) return -2;

    fprintf(fp, "=== MILKCHOCO NATIVE MACH-O SCAN REPORT ===\n");
    fprintf(fp, "Executable: %s\n", imgPath ? imgPath : "(null)");
    fprintf(fp, "Header: %p  Slide: 0x%lx  ncmds: %u\n\n", (const void *)hdr, (unsigned long)slide, hdr->ncmds);

    // 1. Все сегменты и секции главного бинарника
    fprintf(fp, "--- Mach-O Segments & Sections ---\n");
    const uint8_t *cstringPtr = NULL;
    uint64_t cstringSize = 0;
    const uint8_t *cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            fprintf(fp, "  SEG %-16s vm=0x%llx sz=0x%llx nsects=%u\n",
                    seg->segname, (unsigned long long)seg->vmaddr, (unsigned long long)seg->vmsize, seg->nsects);
            const struct section_64 *secs = (const struct section_64 *)(seg + 1);
            for (uint32_t s = 0; s < seg->nsects; s++) {
                fprintf(fp, "    SEC %-16s addr=0x%llx sz=0x%llx\n",
                        secs[s].sectname, (unsigned long long)secs[s].addr, (unsigned long long)secs[s].size);
                if (strcmp(seg->segname, "__TEXT") == 0 && strcmp(secs[s].sectname, "__cstring") == 0) {
                    cstringPtr = (const uint8_t *)(secs[s].addr + (uint64_t)slide);
                    cstringSize = secs[s].size;
                }
            }
        }
        cmdPtr += lc->cmdsize;
    }

    // 2. Objective-C классы внутри главного бинарника
    fprintf(fp, "\n--- Objective-C Classes in Main Binary ---\n");
    if (imgPath) {
        unsigned int ocCnt = 0;
        const char **ocNames = objc_copyClassNamesForImage(imgPath, &ocCnt);
        fprintf(fp, "Total ObjC classes: %u\n", ocCnt);
        unsigned int printed = 0;
        for (unsigned int i = 0; i < ocCnt && printed < 250; i++) {
            if (!ocNames[i] || isNoiseString(ocNames[i])) continue;
            fprintf(fp, "  %s\n", ocNames[i]);
            printed++;
        }
        if (ocNames) free(ocNames);
    }

    // 3. Сканируем __cstring: C++ RTTI имена классов + ключевые игровые строки
    int rttiCount = 0, kwCount = 0;
    if (cstringPtr && cstringSize > 0 && cstringSize < 64 * 1024 * 1024) {
        fprintf(fp, "\n--- C++ RTTI Class Names (filtered, max 1200) ---\n");
        uint64_t off = 0;
        while (off < cstringSize) {
            const char *s = (const char *)(cstringPtr + off);
            uint64_t rem = cstringSize - off;
            size_t len = strnlen(s, (size_t)rem);
            if (len > 0 && looksLikeCppRTTI(s, len) && !isNoiseString(s)) {
                rttiCount++;
                if (rttiCount <= 1200) fprintf(fp, "  [0x%llx] %s\n", (unsigned long long)off, s);
            }
            off += len + 1;
        }

        fprintf(fp, "\n--- Gameplay / Engine / AntiCheat Strings (max 1500) ---\n");
        off = 0;
        while (off < cstringSize) {
            const char *s = (const char *)(cstringPtr + off);
            uint64_t rem = cstringSize - off;
            size_t len = strnlen(s, (size_t)rem);
            if (len >= 4 && len <= 120 && !looksLikeCppRTTI(s, len) && !isNoiseString(s) && isGameplayKeyword(s)) {
                BOOL printable = YES;
                for (size_t k = 0; k < len; k++) {
                    unsigned char ch = (unsigned char)s[k];
                    if (ch < 32 || ch > 126) { printable = NO; break; }
                }
                if (printable) {
                    kwCount++;
                    if (kwCount <= 1500) fprintf(fp, "  [0x%llx] %s\n", (unsigned long long)off, s);
                }
            }
            off += len + 1;
        }
    }

    // 4. Структура файлов внутри MilkChoco.app (чтобы увидеть ресурсы, конфиги, скрипты)
    fprintf(fp, "\n--- Bundle Files (top 2 levels, max 400) ---\n");
    if (bundlePath && bundlePath[0]) {
        @autoreleasepool {
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *root = [NSString stringWithUTF8String:bundlePath];
            NSArray<NSString *> *top = [fm contentsOfDirectoryAtPath:root error:nil];
            int fcnt = 0;
            for (NSString *item in top) {
                if (fcnt >= 400) break;
                NSString *full = [root stringByAppendingPathComponent:item];
                BOOL isDir = NO;
                [fm fileExistsAtPath:full isDirectory:&isDir];
                if (isDir) {
                    fprintf(fp, "  [DIR] %s/\n", item.UTF8String);
                    fcnt++;
                    if ([item isEqualToString:@"Frameworks"] || [item hasPrefix:@"_CodeSignature"]) continue;
                    NSArray<NSString *> *sub = [fm contentsOfDirectoryAtPath:full error:nil];
                    int sc = 0;
                    for (NSString *si in sub) {
                        if (sc >= 35 || fcnt >= 400) break;
                        fprintf(fp, "        %s/%s\n", item.UTF8String, si.UTF8String);
                        sc++; fcnt++;
                    }
                    if ((int)sub.count > sc) {
                        fprintf(fp, "        ... (%lu total in %s)\n", (unsigned long)sub.count, item.UTF8String);
                    }
                } else {
                    NSDictionary *attr = [fm attributesOfItemAtPath:full error:nil];
                    unsigned long long fsz = [attr[NSFileSize] unsignedLongLongValue];
                    fprintf(fp, "  [FILE] %s (%llu bytes)\n", item.UTF8String, fsz);
                    fcnt++;
                }
            }
        }
    }

    fprintf(fp, "\n=== SUMMARY: RTTI=%d  GAMEPLAY_STRINGS=%d ===\n", rttiCount, kwCount);
    fclose(fp);
    if (outRTTI) *outRTTI = rttiCount;
    if (outStrings) *outStrings = kwCount;
    return 0;
}

// ================= FLOATING UI =================
@interface MCScanPassView : UIView
@end
@implementation MCScanPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

@interface MCScannerUI : NSObject
@property (nonatomic, strong) MCScanPassView *overlay;
@property (nonatomic, strong) UIButton *scanBtn;
@property (nonatomic, strong) UILabel *statusLbl;
@property (nonatomic, weak) UIWindow *win;
@property (nonatomic, assign) BOOL busy;
@end

@implementation MCScannerUI
+ (instancetype)shared {
    static MCScannerUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [MCScannerUI new]; });
    return s;
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.win = win;
    self.overlay = [[MCScanPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    CGFloat w = win.bounds.size.width;
    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.scanBtn.frame = CGRectMake(w - 120, 56, 104, 34);
    [self.scanBtn setTitle:@"SCAN C++" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.scanBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.58 blue:0.92 alpha:0.95];
    self.scanBtn.layer.cornerRadius = 17;
    [self.scanBtn addTarget:self action:@selector(onTapScan) forControlEvents:UIControlEventTouchUpInside];
    [self.overlay addSubview:self.scanBtn];

    self.statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 270, 96, 254, 22)];
    self.statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.86];
    self.statusLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.statusLbl.font = [UIFont monospacedSystemFontOfSize:10.0 weight:UIFontWeightMedium];
    self.statusLbl.textAlignment = NSTextAlignmentCenter;
    self.statusLbl.layer.cornerRadius = 6;
    self.statusLbl.clipsToBounds = YES;
    self.statusLbl.text = @"SCAN C++ v3 готов (жми в лобби)";
    [self.overlay addSubview:self.statusLbl];
}

- (UIViewController *)topVC {
    UIViewController *vc = self.win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)onTapScan {
    if (self.busy) return;
    self.busy = YES;
    self.statusLbl.text = @"Сканирую Mach-O MilkChoco...";
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mc_scan.txt"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int nRtti = 0, nStr = 0;
        int rc = scanMainMachOToFile(outPath.UTF8String, bundlePath.UTF8String, &nRtti, &nStr);

        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (rc == 0) {
                self.statusLbl.text = [NSString stringWithFormat:@"Готово: RTTI=%d Стр=%d", nRtti, nStr];
                NSURL *url = [NSURL fileURLWithPath:outPath];
                UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
                UIViewController *vc = [self topVC];
                if (avc.popoverPresentationController) {
                    avc.popoverPresentationController.sourceView = self.scanBtn;
                    avc.popoverPresentationController.sourceRect = self.scanBtn.bounds;
                }
                if (vc) [vc presentViewController:avc animated:YES completion:nil];
            } else {
                self.statusLbl.text = [NSString stringWithFormat:@"Ошибка скана: %d", rc];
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
static void initMCScanner(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = mcActiveWindow();
            if (w) { [[MCScannerUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
