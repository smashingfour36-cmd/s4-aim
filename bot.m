#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

@interface S4FakeTouch : UITouch
@property (nonatomic, assign) CGPoint s4Location;
@property (nonatomic, assign) CGPoint s4PrevLocation;
@property (nonatomic, assign) UITouchPhase s4Phase;
@property (nonatomic, assign) NSTimeInterval s4Timestamp;
@property (nonatomic, weak) UIWindow *s4Window;
@property (nonatomic, weak) UIView *s4View;
@end

@implementation S4FakeTouch
- (CGPoint)locationInView:(UIView *)view {
    if (!view || !self.s4Window) return self.s4Location;
    return [view convertPoint:self.s4Location fromView:self.s4Window];
}
- (CGPoint)previousLocationInView:(UIView *)view {
    if (!view || !self.s4Window) return self.s4PrevLocation;
    return [view convertPoint:self.s4PrevLocation fromView:self.s4Window];
}
- (UITouchPhase)phase { return self.s4Phase; }
- (NSTimeInterval)timestamp { return self.s4Timestamp; }
- (NSUInteger)tapCount { return 1; }
- (UIWindow *)window { return self.s4Window; }
- (UIView *)view { return self.s4View; }
- (UITouchType)type { return UITouchTypeDirect; }
- (CGFloat)majorRadius { return 16.0; }
- (CGFloat)majorRadiusTolerance { return 5.0; }
- (CGFloat)force { return 0.0; }
- (CGFloat)maximumPossibleForce { return 0.0; }
@end

@interface S4FakeEvent : UIEvent
@property (nonatomic, strong) NSSet<UITouch *> *s4Touches;
@property (nonatomic, assign) NSTimeInterval s4Timestamp;
@end

@implementation S4FakeEvent
- (UIEventType)type { return UIEventTypeTouches; }
- (UIEventSubtype)subtype { return UIEventSubtypeNone; }
- (NSTimeInterval)timestamp { return self.s4Timestamp; }
- (NSSet<UITouch *> *)allTouches { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForWindow:(UIWindow *)window { return self.s4Touches; }
- (NSSet<UITouch *> *)touchesForView:(UIView *)view { return self.s4Touches; }
- (NSArray<UITouch *> *)coalescedTouchesForTouch:(UITouch *)touch { return touch ? @[touch] : @[]; }
- (NSArray<UITouch *> *)predictedTouchesForTouch:(UITouch *)touch { return @[]; }
@end

@interface S4PassthroughView : UIView
@end

@implementation S4PassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit;
}
@end

@interface S4TestManager : NSObject
@property (nonatomic, strong) S4PassthroughView *overlay;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIImageView *previewImg;
@property (nonatomic, weak) UIWindow *gameWindow;
@property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL swiping;
@end

static IMP gOrigSendEvent = NULL;
static IMP gOrigSetFramebufferOnly = NULL;

@implementation S4TestManager

+ (instancetype)shared {
    static S4TestManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [S4TestManager new]; });
    return inst;
}

- (UIButton *)btn:(NSString *)title frame:(CGRect)f sel:(SEL)sel color:(UIColor *)c {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    b.backgroundColor = c;
    b.layer.cornerRadius = 7;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)attachToWindow:(UIWindow *)window {
    if (self.overlay || !window) return;
    self.gameWindow = window;

    self.overlay = [[S4PassthroughView alloc] initWithFrame:window.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:self.overlay];

    CGFloat w = window.bounds.size.width;
    UIButton *toggle = [self btn:@"BOT" frame:CGRectMake(w - 58, 56, 46, 28)
                             sel:@selector(togglePanel)
                           color:[UIColor colorWithRed:0.15 green:0.65 blue:0.25 alpha:0.9]];
    toggle.layer.cornerRadius = 14;
    [self.overlay addSubview:toggle];

    self.panel = [[UIView alloc] initWithFrame:CGRectMake(w - 196, 90, 184, 285)];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.9];
    self.panel.layer.cornerRadius = 12;
    self.panel.hidden = YES;
    [self.overlay addSubview:self.panel];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 8, 168, 34)];
    self.statusLabel.textColor = [UIColor whiteColor];
    self.statusLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.text = @"Тапни по игре,\nпотом жми тесты";
    [self.panel addSubview:self.statusLabel];

    [self.panel addSubview:[self btn:@"1. Скрин" frame:CGRectMake(8, 46, 80, 30)
                                 sel:@selector(testScreenshot)
                               color:[UIColor colorWithRed:0.18 green:0.5 blue:0.88 alpha:1.0]]];

    [self.panel addSubview:[self btn:@"2. Свайп" frame:CGRectMake(96, 46, 80, 30)
                                 sel:@selector(testAutoSwipe)
                               color:[UIColor colorWithRed:0.85 green:0.35 blue:0.15 alpha:1.0]]];

    self.previewImg = [[UIImageView alloc] initWithFrame:CGRectMake(37, 84, 110, 192)];
    self.previewImg.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    self.previewImg.contentMode = UIViewContentModeScaleAspectFit;
    self.previewImg.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:1.0].CGColor;
    self.previewImg.layer.borderWidth = 1.0;
    [self.panel addSubview:self.previewImg];
}

- (void)togglePanel {
    self.panel.hidden = !self.panel.hidden;
}

- (void)recordTouchEvent:(UIEvent *)event window:(UIWindow *)window {
    if (!self.overlay) return;
    for (UITouch *t in [event touchesForWindow:window]) {
        if (t.phase == UITouchPhaseBegan && t.view && ![t.view isDescendantOfView:self.overlay]) {
            self.gameWindow = window;
            self.gameView = t.view;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.statusLabel.text = [NSString stringWithFormat:@"View: %@\nГотов к тесту",
                                         NSStringFromClass([t.view class])];
            });
            break;
        }
    }
}

- (void)testScreenshot {
    UIWindow *w = self.gameWindow;
    if (!w) return;

    self.overlay.hidden = YES;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:w.bounds.size format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:NO];
    }];
    self.overlay.hidden = NO;

    self.previewImg.image = img;
    self.statusLabel.text = [NSString stringWithFormat:@"Скрин: %.0fx%.0f\nВидно арену?",
                             img.size.width, img.size.height];
}

- (void)testAutoSwipe {
    if (self.swiping || !self.gameWindow) return;
    UIView *targetView = self.gameView ?: self.gameWindow.rootViewController.view;
    if (!targetView) {
        self.statusLabel.text = @"Сначала тапни\nпо экрану игры";
        return;
    }

    self.swiping = YES;
    self.statusLabel.text = [NSString stringWithFormat:@"Свайп в %@\n...",
                             NSStringFromClass([targetView class])];

    CGRect b = self.gameWindow.bounds;
    CGPoint startPt = CGPointMake(b.size.width * 0.5, b.size.height * 0.48);
    CGPoint endPt   = CGPointMake(b.size.width * 0.5, b.size.height * 0.48 + 115.0);

    S4FakeTouch *touch = [S4FakeTouch new];
    touch.s4Window = self.gameWindow;
    touch.s4View = targetView;
    touch.s4Location = startPt;
    touch.s4PrevLocation = startPt;
    touch.s4Phase = UITouchPhaseBegan;
    touch.s4Timestamp = CACurrentMediaTime();

    NSSet<UITouch *> *tSet = [NSSet setWithObject:touch];
    S4FakeEvent *ev = [S4FakeEvent new];
    ev.s4Touches = tSet;
    ev.s4Timestamp = touch.s4Timestamp;

    @try {
        [targetView touchesBegan:tSet withEvent:ev];
    } @catch (NSException *ex) {
        self.statusLabel.text = [NSString stringWithFormat:@"Ошибка Began:\n%@", ex.reason];
        self.swiping = NO;
        return;
    }

    __block int step = 0;
    int totalSteps = 16;
    [NSTimer scheduledTimerWithTimeInterval:0.03 repeats:YES block:^(NSTimer *timer) {
        step++;
        CGFloat frac = (CGFloat)step / (CGFloat)totalSteps;
        touch.s4PrevLocation = touch.s4Location;
        touch.s4Location = CGPointMake(startPt.x + (endPt.x - startPt.x) * frac,
                                       startPt.y + (endPt.y - startPt.y) * frac);
        touch.s4Timestamp = CACurrentMediaTime();
        ev.s4Timestamp = touch.s4Timestamp;

        @try {
            if (step < totalSteps) {
                touch.s4Phase = UITouchPhaseMoved;
                [targetView touchesMoved:tSet withEvent:ev];
            } else {
                touch.s4Phase = UITouchPhaseEnded;
                [targetView touchesEnded:tSet withEvent:ev];
                [timer invalidate];
                self.swiping = NO;
                self.statusLabel.text = [NSString stringWithFormat:@"Свайп готов (%@)\nГерой пошёл?",
                                         NSStringFromClass([targetView class])];
            }
        } @catch (NSException *ex) {
            [timer invalidate];
            self.swiping = NO;
            self.statusLabel.text = [NSString stringWithFormat:@"Ошибка:\n%@", ex.reason];
        }
    }];
}

@end

static void swizzled_sendEvent(id self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) {
        [[S4TestManager shared] recordTouchEvent:event window:(UIWindow *)self];
    }
    ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, event);
}

static void swizzled_setFramebufferOnly(id self, SEL _cmd, BOOL flag) {
    ((void (*)(id, SEL, BOOL))gOrigSetFramebufferOnly)(self, _cmd, NO);
}

static UIWindow *getActiveWindow(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) if (w.isKeyWindow) return w;
            if (ws.windows.count > 0) return ws.windows.firstObject;
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

__attribute__((constructor))
static void initS4Test(void) {
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    if (m) gOrigSendEvent = method_setImplementation(m, (IMP)swizzled_sendEvent);

    Class metalCls = NSClassFromString(@"CAMetalLayer");
    if (metalCls) {
        Method fm = class_getInstanceMethod(metalCls, NSSelectorFromString(@"setFramebufferOnly:"));
        if (fm) gOrigSetFramebufferOnly = method_setImplementation(fm, (IMP)swizzled_setFramebufferOnly);
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIWindow *w = getActiveWindow();
            if (w) {
                [[S4TestManager shared] attachToWindow:w];
                [timer invalidate];
            }
        }];
    });
}
