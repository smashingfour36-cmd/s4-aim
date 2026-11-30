#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

@interface S4OverlayView : UIView
@end

@implementation S4OverlayView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit;
}
@end

@interface S4OverlayManager : NSObject
@property (nonatomic, strong) S4OverlayView *overlayView;
@property (nonatomic, strong) CAShapeLayer *strikerLayer;
@property (nonatomic, strong) CAShapeLayer *targetLayer;
@property (nonatomic, strong) CAShapeLayer *dotsLayer;
@property (nonatomic, strong) CAShapeLayer *arenaLayer;

@property (nonatomic, strong) UIButton *toggleBtn;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UIView *tlHandle;
@property (nonatomic, strong) UIView *brHandle;
@property (nonatomic, strong) UIView *targetPin;
@property (nonatomic, strong) UILabel *infoLabel;

@property (nonatomic, assign) CGRect arenaRect;
@property (nonatomic, assign) CGFloat heroRadius;
@property (nonatomic, assign) CGFloat maxDistance;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL editingArena;
@property (nonatomic, assign) BOOL targetEnabled;

@property (nonatomic, weak) UITouch *activeTouch;
@property (nonatomic, assign) CGPoint touchStart;
@end

static IMP gOrigSendEvent = NULL;

@implementation S4OverlayManager

+ (instancetype)shared {
    static S4OverlayManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [S4OverlayManager new]; });
    return inst;
}

- (instancetype)init {
    if (self = [super init]) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *savedRect = [ud stringForKey:@"s4_arena_rect"];
        CGRect screen = [UIScreen mainScreen].bounds;
        if (savedRect.length > 0) {
            _arenaRect = CGRectFromString(savedRect);
        } else {
            _arenaRect = CGRectMake(screen.size.width * 0.08,
                                    screen.size.height * 0.16,
                                    screen.size.width * 0.84,
                                    screen.size.height * 0.64);
        }
        _heroRadius = [ud floatForKey:@"s4_radius"] ?: 22.0;
        _maxDistance = [ud floatForKey:@"s4_maxdist"] ?: 680.0;
        _enabled = YES;
        _editingArena = NO;
        _targetEnabled = NO;
    }
    return self;
}

- (void)saveSettings {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:NSStringFromCGRect(self.arenaRect) forKey:@"s4_arena_rect"];
    [ud setFloat:(float)self.heroRadius forKey:@"s4_radius"];
    [ud setFloat:(float)self.maxDistance forKey:@"s4_maxdist"];
    [ud synchronize];
}

- (void)attachToWindow:(UIWindow *)window {
    if (self.overlayView || !window) return;

    self.overlayView = [[S4OverlayView alloc] initWithFrame:window.bounds];
    self.overlayView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.overlayView.backgroundColor = [UIColor clearColor];
    [window addSubview:self.overlayView];

    self.arenaLayer = [CAShapeLayer layer];
    self.arenaLayer.fillColor = [UIColor clearColor].CGColor;
    self.arenaLayer.strokeColor = [UIColor colorWithRed:0.2 green:0.85 blue:1.0 alpha:0.65].CGColor;
    self.arenaLayer.lineWidth = 2.0;
    self.arenaLayer.lineDashPattern = @[@6, @4];
    self.arenaLayer.hidden = YES;
    [self.overlayView.layer addSublayer:self.arenaLayer];

    self.strikerLayer = [CAShapeLayer layer];
    self.strikerLayer.fillColor = [UIColor clearColor].CGColor;
    self.strikerLayer.strokeColor = [UIColor colorWithRed:0.15 green:0.95 blue:0.35 alpha:0.9].CGColor;
    self.strikerLayer.lineWidth = 2.8;
    self.strikerLayer.lineCap = kCALineCapRound;
    self.strikerLayer.lineJoin = kCALineJoinRound;
    [self.overlayView.layer addSublayer:self.strikerLayer];

    self.targetLayer = [CAShapeLayer layer];
    self.targetLayer.fillColor = [UIColor clearColor].CGColor;
    self.targetLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.45 blue:0.1 alpha:0.95].CGColor;
    self.targetLayer.lineWidth = 2.8;
    self.targetLayer.lineDashPattern = @[@8, @5];
    self.targetLayer.lineCap = kCALineCapRound;
    self.targetLayer.lineJoin = kCALineJoinRound;
    [self.overlayView.layer addSublayer:self.targetLayer];

    self.dotsLayer = [CAShapeLayer layer];
    self.dotsLayer.fillColor = [UIColor colorWithRed:1.0 green:0.9 blue:0.2 alpha:0.9].CGColor;
    self.dotsLayer.strokeColor = [UIColor blackColor].CGColor;
    self.dotsLayer.lineWidth = 1.5;
    [self.overlayView.layer addSublayer:self.dotsLayer];

    [self buildControls];
    [self updateArenaVisuals];
}

- (UIButton *)makeBtn:(NSString *)title frame:(CGRect)f action:(SEL)sel color:(UIColor *)bg {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 6;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildControls {
    CGFloat w = self.overlayView.bounds.size.width;

    self.toggleBtn = [self makeBtn:@"AIM" frame:CGRectMake(w - 56, 56, 44, 28)
                            action:@selector(togglePanel)
                             color:[UIColor colorWithRed:0.1 green:0.65 blue:0.25 alpha:0.85]];
    self.toggleBtn.layer.cornerRadius = 14;
    [self.toggleBtn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panToggle:)]];
    [self.overlayView addSubview:self.toggleBtn];

    self.panelView = [[UIView alloc] initWithFrame:CGRectMake(w - 224, 90, 212, 166)];
    self.panelView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.88];
    self.panelView.layer.cornerRadius = 12;
    self.panelView.hidden = YES;
    [self.overlayView addSubview:self.panelView];

    self.infoLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 8, 192, 18)];
    self.infoLabel.textColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    self.infoLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.infoLabel.textAlignment = NSTextAlignmentCenter;
    [self.panelView addSubview:self.infoLabel];

    UIColor *blue = [UIColor colorWithRed:0.18 green:0.48 blue:0.85 alpha:1.0];
    UIColor *gray = [UIColor colorWithWhite:0.26 alpha:1.0];

    [self.panelView addSubview:[self makeBtn:@"Вкл/Выкл" frame:CGRectMake(10, 32, 92, 26) action:@selector(toggleEnabled) color:blue]];
    [self.panelView addSubview:[self makeBtn:@"Арена" frame:CGRectMake(110, 32, 92, 26) action:@selector(toggleArenaEdit) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Маркер цели" frame:CGRectMake(10, 64, 192, 26) action:@selector(toggleTarget) color:[UIColor colorWithRed:0.82 green:0.28 blue:0.15 alpha:1.0]]];

    [self.panelView addSubview:[self makeBtn:@"Тяж" frame:CGRectMake(10, 96, 60, 26) action:@selector(presetHeavy) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Сред" frame:CGRectMake(76, 96, 60, 26) action:@selector(presetMed) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Лёгк" frame:CGRectMake(142, 96, 60, 26) action:@selector(presetLight) color:gray]];

    [self.panelView addSubview:[self makeBtn:@"Д-" frame:CGRectMake(10, 128, 44, 26) action:@selector(distMinus) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Д+" frame:CGRectMake(58, 128, 44, 26) action:@selector(distPlus) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Р-" frame:CGRectMake(110, 128, 44, 26) action:@selector(radMinus) color:gray]];
    [self.panelView addSubview:[self makeBtn:@"Р+" frame:CGRectMake(158, 128, 44, 26) action:@selector(radPlus) color:gray]];

    self.tlHandle = [self makeHandleColor:[UIColor cyanColor] action:@selector(panTL:)];
    self.brHandle = [self makeHandleColor:[UIColor cyanColor] action:@selector(panBR:)];
    self.tlHandle.hidden = YES;
    self.brHandle.hidden = YES;
    [self.overlayView addSubview:self.tlHandle];
    [self.overlayView addSubview:self.brHandle];

    CGFloat d = self.heroRadius * 2.0;
    self.targetPin = [[UIView alloc] initWithFrame:CGRectMake(w * 0.5 - self.heroRadius, 240, d, d)];
    self.targetPin.backgroundColor = [UIColor colorWithRed:1.0 green:0.25 blue:0.1 alpha:0.22];
    self.targetPin.layer.borderColor = [UIColor colorWithRed:1.0 green:0.35 blue:0.15 alpha:0.95].CGColor;
    self.targetPin.layer.borderWidth = 2.0;
    self.targetPin.layer.cornerRadius = self.heroRadius;
    self.targetPin.hidden = YES;
    [self.targetPin addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panTarget:)]];
    [self.overlayView addSubview:self.targetPin];

    [self refreshInfo];
}

- (UIView *)makeHandleColor:(UIColor *)c action:(SEL)sel {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 28, 28)];
    v.backgroundColor = [c colorWithAlphaComponent:0.5];
    v.layer.borderColor = c.CGColor;
    v.layer.borderWidth = 2.0;
    v.layer.cornerRadius = 14;
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:sel]];
    return v;
}

- (void)refreshInfo {
    self.infoLabel.text = [NSString stringWithFormat:@"Дист: %.0f  Радиус: %.0f", self.maxDistance, self.heroRadius];
    CGPoint c = self.targetPin.center;
    CGFloat d = self.heroRadius * 2.0;
    self.targetPin.bounds = CGRectMake(0, 0, d, d);
    self.targetPin.center = c;
    self.targetPin.layer.cornerRadius = self.heroRadius;
}

- (void)updateArenaVisuals {
    self.arenaLayer.path = [UIBezierPath bezierPathWithRect:self.arenaRect].CGPath;
    self.tlHandle.center = CGPointMake(CGRectGetMinX(self.arenaRect), CGRectGetMinY(self.arenaRect));
    self.brHandle.center = CGPointMake(CGRectGetMaxX(self.arenaRect), CGRectGetMaxY(self.arenaRect));
}

#pragma mark - Actions

- (void)togglePanel { self.panelView.hidden = !self.panelView.hidden; }

- (void)toggleEnabled {
    self.enabled = !self.enabled;
    self.toggleBtn.backgroundColor = self.enabled
        ? [UIColor colorWithRed:0.1 green:0.65 blue:0.25 alpha:0.85]
        : [UIColor colorWithWhite:0.35 alpha:0.85];
    if (!self.enabled) [self clearTrajectory];
}

- (void)toggleArenaEdit {
    self.editingArena = !self.editingArena;
    self.arenaLayer.hidden = !self.editingArena;
    self.tlHandle.hidden = !self.editingArena;
    self.brHandle.hidden = !self.editingArena;
    if (!self.editingArena) [self saveSettings];
}

- (void)toggleTarget {
    self.targetEnabled = !self.targetEnabled;
    self.targetPin.hidden = !self.targetEnabled;
}

- (void)presetHeavy { self.maxDistance = 480; [self refreshInfo]; [self saveSettings]; }
- (void)presetMed   { self.maxDistance = 700; [self refreshInfo]; [self saveSettings]; }
- (void)presetLight { self.maxDistance = 980; [self refreshInfo]; [self saveSettings]; }

- (void)distMinus { self.maxDistance = fmax(200, self.maxDistance - 40); [self refreshInfo]; [self saveSettings]; }
- (void)distPlus  { self.maxDistance = fmin(1800, self.maxDistance + 40); [self refreshInfo]; [self saveSettings]; }
- (void)radMinus  { self.heroRadius = fmax(12, self.heroRadius - 2); [self refreshInfo]; [self saveSettings]; }
- (void)radPlus   { self.heroRadius = fmin(42, self.heroRadius + 2); [self refreshInfo]; [self saveSettings]; }

#pragma mark - Gestures

- (void)panToggle:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.overlayView];
    self.toggleBtn.center = p;
}

- (void)panTarget:(UIPanGestureRecognizer *)g {
    self.targetPin.center = [g locationInView:self.overlayView];
}

- (void)panTL:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.overlayView];
    CGFloat maxX = CGRectGetMaxX(self.arenaRect) - 60;
    CGFloat maxY = CGRectGetMaxY(self.arenaRect) - 60;
    CGFloat nx = fmin(p.x, maxX), ny = fmin(p.y, maxY);
    self.arenaRect = CGRectMake(nx, ny, CGRectGetMaxX(self.arenaRect) - nx, CGRectGetMaxY(self.arenaRect) - ny);
    [self updateArenaVisuals];
}

- (void)panBR:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.overlayView];
    CGFloat minX = CGRectGetMinX(self.arenaRect) + 60;
    CGFloat minY = CGRectGetMinY(self.arenaRect) + 60;
    self.arenaRect = CGRectMake(self.arenaRect.origin.x, self.arenaRect.origin.y,
                                fmax(p.x, minX) - self.arenaRect.origin.x,
                                fmax(p.y, minY) - self.arenaRect.origin.y);
    [self updateArenaVisuals];
}

#pragma mark - Touch Interception & Physics

- (void)handleEvent:(UIEvent *)event inWindow:(UIWindow *)window {
    if (!self.enabled || self.editingArena || !self.overlayView) return;
    for (UITouch *t in [event touchesForWindow:window]) {
        if (t.phase == UITouchPhaseBegan) {
            if ([t.view isDescendantOfView:self.overlayView]) continue;
            self.activeTouch = t;
            self.touchStart = [t locationInView:self.overlayView];
        } else if (t == self.activeTouch) {
            if (t.phase == UITouchPhaseMoved) {
                [self drawTrajectoryFrom:self.touchStart to:[t locationInView:self.overlayView]];
            } else if (t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled) {
                [self clearTrajectory];
                self.activeTouch = nil;
            }
        }
    }
}

- (void)clearTrajectory {
    self.strikerLayer.path = NULL;
    self.targetLayer.path = NULL;
    self.dotsLayer.path = NULL;
}

- (CGPoint)traceWallBouncesFrom:(CGPoint)start dir:(CGPoint)dir dist:(CGFloat)rem
                         bounds:(CGRect)b maxBounces:(int)maxB path:(UIBezierPath *)path {
    CGPoint p = start;
    CGPoint d = dir;
    CGFloat minX = CGRectGetMinX(b), maxX = CGRectGetMaxX(b);
    CGFloat minY = CGRectGetMinY(b), maxY = CGRectGetMaxY(b);

    [path moveToPoint:p];
    for (int i = 0; i < maxB && rem > 1.0; i++) {
        CGFloat tx = (d.x > 1e-5) ? (maxX - p.x) / d.x : ((d.x < -1e-5) ? (minX - p.x) / d.x : 1e9);
        CGFloat ty = (d.y > 1e-5) ? (maxY - p.y) / d.y : ((d.y < -1e-5) ? (minY - p.y) / d.y : 1e9);
        CGFloat tWall = fmax(0.0, fmin(tx, ty));

        if (tWall >= rem) {
            p.x += d.x * rem;
            p.y += d.y * rem;
            [path addLineToPoint:p];
            break;
        }
        p.x += d.x * tWall;
        p.y += d.y * tWall;
        [path addLineToPoint:p];
        rem -= tWall;

        if (fabs(tx - ty) < 0.5) { d.x = -d.x; d.y = -d.y; }
        else if (tx < ty)        { d.x = -d.x; }
        else                     { d.y = -d.y; }
    }
    return p;
}

- (void)drawTrajectoryFrom:(CGPoint)start to:(CGPoint)current {
    CGFloat dx = start.x - current.x;
    CGFloat dy = start.y - current.y;
    CGFloat pull = hypot(dx, dy);
    if (pull < 14.0) { [self clearTrajectory]; return; }

    CGFloat r = self.heroRadius;
    CGRect bounds = CGRectInset(self.arenaRect, r, r);
    if (bounds.size.width <= 10 || bounds.size.height <= 10) return;

    CGPoint p = CGPointMake(fmin(fmax(start.x, CGRectGetMinX(bounds)), CGRectGetMaxX(bounds)),
                            fmin(fmax(start.y, CGRectGetMinY(bounds)), CGRectGetMaxY(bounds)));
    CGPoint d = CGPointMake(dx / pull, dy / pull);

    CGFloat power = fmin(pull / 110.0, 1.0);
    CGFloat rem = self.maxDistance * power * power;

    UIBezierPath *strikerPath = [UIBezierPath bezierPath];
    UIBezierPath *targetPath = [UIBezierPath bezierPath];
    UIBezierPath *dotsPath = [UIBezierPath bezierPath];
    [strikerPath moveToPoint:p];

    BOOL hitTarget = NO;
    CGFloat minX = CGRectGetMinX(bounds), maxX = CGRectGetMaxX(bounds);
    CGFloat minY = CGRectGetMinY(bounds), maxY = CGRectGetMaxY(bounds);
    CGPoint targetCenter = self.targetPin.center;
    CGFloat rSum = r * 2.0;

    for (int seg = 0; seg < 6 && rem > 1.0; seg++) {
        CGFloat tx = (d.x > 1e-5) ? (maxX - p.x) / d.x : ((d.x < -1e-5) ? (minX - p.x) / d.x : 1e9);
        CGFloat ty = (d.y > 1e-5) ? (maxY - p.y) / d.y : ((d.y < -1e-5) ? (minY - p.y) / d.y : 1e9);
        CGFloat tWall = fmax(0.0, fmin(tx, ty));

        if (self.targetEnabled && !hitTarget) {
            CGFloat fx = p.x - targetCenter.x;
            CGFloat fy = p.y - targetCenter.y;
            CGFloat b = fx * d.x + fy * d.y;
            CGFloat cc = fx * fx + fy * fy - rSum * rSum;
            CGFloat disc = b * b - cc;
            if (disc >= 0.0) {
                CGFloat tHit = -b - sqrt(disc);
                if (tHit > 0.5 && tHit < tWall && tHit <= rem) {
                    p.x += d.x * tHit;
                    p.y += d.y * tHit;
                    [strikerPath addLineToPoint:p];
                    rem -= tHit;
                    hitTarget = YES;

                    CGFloat nx = targetCenter.x - p.x;
                    CGFloat ny = targetCenter.y - p.y;
                    CGFloat nLen = hypot(nx, ny);
                    if (nLen > 1e-4) { nx /= nLen; ny /= nLen; }
                    CGFloat k = d.x * nx + d.y * ny;

                    if (k > 0.01) {
                        CGFloat targetDist = rem * (k * k);
                        CGPoint tEnd = [self traceWallBouncesFrom:targetCenter
                                                              dir:CGPointMake(nx, ny)
                                                             dist:targetDist
                                                           bounds:bounds
                                                       maxBounces:3
                                                             path:targetPath];
                        [dotsPath appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(tEnd.x - 5, tEnd.y - 5, 10, 10)]];

                        CGFloat sx = d.x - k * nx;
                        CGFloat sy = d.y - k * ny;
                        CGFloat sLen = hypot(sx, sy);
                        rem = rem * (1.0 - k * k);
                        if (sLen > 0.05 && rem > 3.0) {
                            d.x = sx / sLen;
                            d.y = sy / sLen;
                            continue;
                        } else {
                            rem = 0;
                            break;
                        }
                    }
                }
            }
        }

        if (tWall >= rem) {
            p.x += d.x * rem;
            p.y += d.y * rem;
            [strikerPath addLineToPoint:p];
            rem = 0;
            break;
        }

        p.x += d.x * tWall;
        p.y += d.y * tWall;
        [strikerPath addLineToPoint:p];
        rem -= tWall;

        if (fabs(tx - ty) < 0.5) { d.x = -d.x; d.y = -d.y; }
        else if (tx < ty)        { d.x = -d.x; }
        else                     { d.y = -d.y; }
    }

    [dotsPath appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x - 5, p.y - 5, 10, 10)]];

    self.strikerLayer.path = strikerPath.CGPath;
    self.targetLayer.path = targetPath.CGPath;
    self.dotsLayer.path = dotsPath.CGPath;
}

@end

static void swizzled_sendEvent(id self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) {
        [[S4OverlayManager shared] handleEvent:event inWindow:(UIWindow *)self];
    }
    ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, event);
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
static void initS4Helper(void) {
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    if (m) gOrigSendEvent = method_setImplementation(m, (IMP)swizzled_sendEvent);

    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIWindow *w = getActiveWindow();
            if (w) {
                [[S4OverlayManager shared] attachToWindow:w];
                [timer invalidate];
            }
        }];
    });
}
