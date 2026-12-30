// The strip of glass with the cards. Cards are layers, made when they come into view, and moving
// the selection never waits for an animation.
#import "encore_shared.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat ECMargin = 20, ECTall = 330, ECHeader = 66, ECSide = 24;
static const CGFloat ECCardWide = 204, ECCardTall = 220, ECGap = 14, ECPreview = 152, ECCardTop = 80, ECLift = 8;
static const CFTimeInterval ECMove = 0.12;

static NSColor *ECRGB(uint32_t rgb, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:alpha];
}
static NSColor *ECInk(void) { return ECRGB(0x17152B, 1); }
static NSColor *ECSoft(void) { return ECRGB(0x403C5C, 1); }
static NSColor *ECBlue(void) { return ECRGB(0x0A58D0, 1); }

static BOOL ECStill(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

// Glass: the desktop blurred, a wash of white and a bright edge.
static NSView *ECGlass(NSRect frame, CGFloat radius) {
    NSVisualEffectView *glass = [[NSVisualEffectView alloc] initWithFrame:frame];
    glass.material = NSVisualEffectMaterialHUDWindow;
    glass.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    glass.state = NSVisualEffectStateActive;
    NSImage *mask = [NSImage imageWithSize:NSMakeSize(radius * 2 + 1, radius * 2 + 1) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    mask.resizingMode = NSImageResizingModeStretch;
    glass.maskImage = mask;
    NSView *wash = [[NSView alloc] initWithFrame:glass.bounds];
    wash.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    wash.wantsLayer = YES;
    wash.layer.backgroundColor = ECRGB(0xFFFFFF, 0.25).CGColor;
    wash.layer.cornerRadius = radius;
    wash.layer.borderWidth = 1;
    wash.layer.borderColor = ECRGB(0xFFFFFF, 0.75).CGColor;
    [glass addSubview:wash];
    return glass;
}

static NSPanel *ECFloating(Class class, NSRect frame) {
    NSPanel *panel = [[class alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = ECTesting ? NSNormalWindowLevel : NSPopUpMenuWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    return panel;
}

static NSScreen *ECScreen(void) {
    for (NSScreen *screen in NSScreen.screens) {
        if (NSMouseInRect(NSEvent.mouseLocation, screen.frame, NO)) return screen;
    }
    return NSScreen.screens.firstObject;
}

// --- A card

@interface ECCard : NSObject
@property uint64_t clip;
@property(copy) NSString *kind, *body, *app, *age;
@end
@implementation ECCard
- (NSArray<NSString *> *)paths { return [self.body componentsSeparatedByString:@"\n"]; }
- (NSString *)spoken {
    NSString *what = [self.kind isEqual:@"image"] ? @"Image" : [self.kind isEqual:@"file"] ? self.paths.firstObject.lastPathComponent : self.body;
    return [NSString stringWithFormat:@"%@, %@, %@", what, self.app, self.age];
}
@end

static uint32_t ECHex(NSString *text) {
    NSString *digits = [text substringFromIndex:1];
    if (digits.length == 3) {
        const unichar r = [digits characterAtIndex:0], g = [digits characterAtIndex:1], b = [digits characterAtIndex:2];
        digits = [NSString stringWithFormat:@"%C%C%C%C%C%C", r, r, g, g, b, b];
    }
    unsigned value = 0;
    [[NSScanner scannerWithString:digits] scanHexInt:&value];
    return value;
}

static void ECWrite(NSString *text, NSRect box, NSFont *font, NSColor *color, NSLineBreakMode mode, CGFloat line, NSTextAlignment alignment) {
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.lineBreakMode = mode;
    paragraph.alignment = alignment;
    if (line > 0) paragraph.minimumLineHeight = paragraph.maximumLineHeight = line;
    [text drawWithRect:box options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
            attributes:@{NSFontAttributeName : font, NSForegroundColorAttributeName : color, NSParagraphStyleAttributeName : paragraph} context:nil];
}

// Everything on a card but its picture, which arrives later.
static NSImage *ECFace(ECCard *card) {
    return [NSImage imageWithSize:NSMakeSize(ECCardWide, ECCardTall) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        (void)rect;
        const NSRect preview = NSMakeRect(0, 0, ECCardWide, ECPreview), words = NSInsetRect(preview, 16, 16);
        if ([card.kind isEqual:@"color"]) {
            [ECRGB(ECHex(card.body), 1) setFill];
            NSRectFill(preview);
        } else if ([card.kind isEqual:@"code"]) {
            [ECRGB(0x1B1930, 1) setFill];
            NSRectFill(preview);
            ECWrite(card.body, words, [NSFont monospacedSystemFontOfSize:15 weight:NSFontWeightRegular], ECRGB(0xF1EFFF, 1), NSLineBreakByWordWrapping, 21, NSTextAlignmentLeft);
        } else if ([card.kind isEqual:@"link"]) {
            ECWrite(card.body, words, [NSFont systemFontOfSize:16], ECRGB(0x0A4FBB, 1), NSLineBreakByCharWrapping, 22, NSTextAlignmentLeft);
        } else if ([card.kind isEqual:@"text"]) {
            ECWrite(card.body, words, [NSFont systemFontOfSize:17], ECInk(), NSLineBreakByWordWrapping, 24, NSTextAlignmentLeft);
        } else if ([card.kind isEqual:@"file"]) {
            NSString *name = card.paths.count > 1 ? [NSString stringWithFormat:@"%lu files", card.paths.count] : card.paths.firstObject.lastPathComponent;
            ECWrite(name, NSMakeRect(16, 112, ECCardWide - 32, 20), [NSFont systemFontOfSize:15], ECInk(), NSLineBreakByTruncatingMiddle, 0, NSTextAlignmentCenter);
        }
        ECWrite(card.app.length ? card.app : @"Unknown app", NSMakeRect(16, 168, ECCardWide - 32, 18), [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold], ECInk(), NSLineBreakByTruncatingTail, 0, NSTextAlignmentLeft);
        ECWrite(card.age, NSMakeRect(16, 187, ECCardWide - 32, 17), [NSFont systemFontOfSize:13], ECSoft(), NSLineBreakByTruncatingTail, 0, NSTextAlignmentLeft);
        return YES;
    }];
}

static id ECThumbnail(NSString *path) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) return nil;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways : @YES, (id)kCGImageSourceCreateThumbnailWithTransform : @YES, (id)kCGImageSourceThumbnailMaxPixelSize : @800};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    return CFBridgingRelease(image);
}

static NSCache<NSString *, id> *ECThumbnails;
static dispatch_queue_t ECLoader;

static CALayer *ECCardLayer(ECCard *card, CGFloat scale) {
    CALayer *layer = [CALayer layer];
    layer.bounds = CGRectMake(0, 0, ECCardWide, ECCardTall);
    layer.anchorPoint = CGPointZero;
    layer.shadowColor = ECRGB(0x141032, 1).CGColor;
    CGPathRef shape = CGPathCreateWithRoundedRect(layer.bounds, 20, 20, NULL);
    layer.shadowPath = shape;
    CGPathRelease(shape);

    CALayer *ring = [CALayer layer];
    ring.name = @"ring";
    ring.frame = CGRectInset(layer.bounds, -3, -3);
    ring.cornerRadius = 23;
    ring.borderWidth = 3.5;
    ring.borderColor = ECBlue().CGColor;

    CALayer *face = [CALayer layer];
    face.frame = layer.bounds;
    face.cornerRadius = 20;
    face.masksToBounds = YES;
    face.backgroundColor = ECRGB(0xFFFFFF, 0.86).CGColor;
    face.contentsScale = scale;
    face.contents = [ECFace(card) layerContentsForContentsScale:scale];

    const BOOL picture = [card.kind isEqual:@"image"], file = [card.kind isEqual:@"file"];
    if (picture || file) {
        CALayer *preview = [CALayer layer];
        preview.frame = picture ? CGRectMake(0, 0, ECCardWide, ECPreview) : CGRectMake((ECCardWide - 80) / 2, 22, 80, 80);
        preview.contentsGravity = picture ? kCAGravityResizeAspectFill : kCAGravityResizeAspect;
        preview.masksToBounds = YES;
        preview.contentsScale = scale;
        [face addSublayer:preview];
        NSString *path = card.paths.firstObject;
        id known = [ECThumbnails objectForKey:path];
        if (known) preview.contents = known;
        else {
            // File icons can come from a slow disk too, so nothing here waits for them.
            dispatch_async(ECLoader, ^{
                id image = picture ? ECThumbnail(path) : [[NSWorkspace.sharedWorkspace iconForFile:path] layerContentsForContentsScale:scale];
                if (!image) return;
                [ECThumbnails setObject:image forKey:path];
                dispatch_async(dispatch_get_main_queue(), ^{ preview.contents = image; });
            });
        }
    }
    [layer addSublayer:ring];
    [layer addSublayer:face];
    return layer;
}

// --- The cards

@interface ECStrip : NSView
@property(nonatomic, copy) NSArray<ECCard *> *cards;
@property(nonatomic) NSInteger selected;
- (void)select:(NSInteger)index;
- (void)use;
- (void)clickAt:(NSPoint)point clicks:(NSInteger)clicks;
@end

@implementation ECStrip {
    CALayer *_track;
    NSMutableDictionary<NSNumber *, CALayer *> *_layers;
    CGFloat _scroll;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    _track = [CALayer layer];
    // Measured from the top, like the design.
    _track.geometryFlipped = YES;
    _track.anchorPoint = CGPointZero;
    [self.layer addSublayer:_track];
    _layers = [NSMutableDictionary dictionary];
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityListRole;
    self.accessibilityLabel = @"What you copied";
    return self;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }

- (CGFloat)leftOf:(NSInteger)index { return ECSide + index * (ECCardWide + ECGap); }
- (CGFloat)furthest { return MAX(0, [self leftOf:self.cards.count] - ECGap + ECSide - self.bounds.size.width); }

- (void)setCards:(NSArray<ECCard *> *)cards {
    _cards = [cards copy];
    for (CALayer *layer in _layers.allValues) [layer removeFromSuperlayer];
    [_layers removeAllObjects];
    _selected = MAX(0, MIN(_selected, (NSInteger)cards.count - 1));
    _scroll = MIN(_scroll, self.furthest);
    [self reveal];
    [self placeAnimated:NO];
}

// Scrolls just enough to see the selected card and the edge of the next one.
- (void)reveal {
    const CGFloat left = [self leftOf:_selected], peek = ECSide + 40;
    if (left - peek < _scroll) _scroll = left - peek;
    if (left + ECCardWide + peek > _scroll + self.bounds.size.width) _scroll = left + ECCardWide + peek - self.bounds.size.width;
    _scroll = MAX(0, MIN(_scroll, self.furthest));
}

- (void)placeAnimated:(BOOL)animated {
    const CGFloat step = ECCardWide + ECGap;
    // A few more on each side, for the time an animation takes.
    const NSInteger first = MAX(0, (NSInteger)floor((_scroll - ECSide) / step) - 4);
    const NSInteger last = MIN((NSInteger)self.cards.count - 1, (NSInteger)ceil((_scroll + self.bounds.size.width) / step) + 4);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSNumber *index in _layers.allKeys) {
        if (index.integerValue >= first && index.integerValue <= last) continue;
        [_layers[index] removeFromSuperlayer];
        [_layers removeObjectForKey:index];
    }
    for (NSInteger index = first; index <= last; index++) {
        if (_layers[@(index)]) continue;
        CALayer *layer = ECCardLayer(self.cards[index], self.window.backingScaleFactor ?: 2);
        layer.position = CGPointMake([self leftOf:index], ECCardTop - ECHeader);
        [_track addSublayer:layer];
        _layers[@(index)] = layer;
    }
    _track.bounds = CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.height);
    [CATransaction commit];

    [CATransaction begin];
    if (!animated || ECStill()) [CATransaction setDisableActions:YES];
    [CATransaction setAnimationDuration:ECMove];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    _track.position = CGPointMake(-_scroll, 0);
    for (NSNumber *index in _layers) {
        CALayer *layer = _layers[index];
        const BOOL on = index.integerValue == _selected;
        layer.position = CGPointMake([self leftOf:index.integerValue], ECCardTop - ECHeader - (on ? ECLift : 0));
        layer.shadowOpacity = on ? 0.34 : 0.18;
        layer.shadowRadius = on ? 20 : 11;
        layer.shadowOffset = CGSizeMake(0, on ? 14 : 7);
        layer.zPosition = on ? 1 : 0;
        for (CALayer *part in layer.sublayers) {
            if ([part.name isEqual:@"ring"]) part.opacity = on ? 1 : 0;
        }
    }
    [CATransaction commit];
}

- (void)select:(NSInteger)index {
    if (self.cards.count == 0) return;
    _selected = MAX(0, MIN(index, (NSInteger)self.cards.count - 1));
    [self reveal];
    [self placeAnimated:YES];
    NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey : self.cards[_selected].spoken, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

- (void)use {
    if (self.cards.count > 0) ECEmit(EC_EVENT_USE, self.cards[_selected].clip, nil);
}

- (void)clickAt:(NSPoint)point clicks:(NSInteger)clicks {
    const CGFloat along = point.x + _scroll - ECSide, step = ECCardWide + ECGap;
    const NSInteger index = (NSInteger)floor(along / step);
    if (along < 0 || index >= (NSInteger)self.cards.count || along - index * step > ECCardWide) return;
    if (clicks < 2) [self select:index];
    else if (index == _selected) [self use];
}

- (void)mouseDown:(NSEvent *)event {
    [self clickAt:[self convertPoint:event.locationInWindow fromView:nil] clicks:event.clickCount];
}

- (void)scrollWheel:(NSEvent *)event {
    const CGFloat by = fabs(event.scrollingDeltaX) > fabs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY;
    _scroll = MAX(0, MIN(_scroll - by * (event.hasPreciseScrollingDeltas ? 1 : 24), self.furthest));
    [self placeAnimated:NO];
}
@end

// --- The tray

@interface ECPanel : NSPanel
@end
@implementation ECPanel
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface ECTray : NSObject <NSTextFieldDelegate, NSWindowDelegate>
@end

static ECTray *ECOnly;

@implementation ECTray {
@public
    ECPanel *_panel;
    ECStrip *_strip;
    NSTextField *_search, *_message, *_hint;
    NSButton *_paste;
    BOOL _open, _opening;
    CFTimeInterval _asked;
}

static NSTextField *ECLabel(NSRect frame, CGFloat size, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.frame = frame;
    label.font = [NSFont systemFontOfSize:size];
    label.textColor = color;
    return label;
}

// "← → to move, esc to close", with the keys drawn as keys.
static NSAttributedString *ECKeys(void) {
    NSMutableAttributedString *line = [NSMutableAttributedString new];
    NSDictionary *plain = @{NSFontAttributeName : [NSFont systemFontOfSize:14], NSForegroundColorAttributeName : ECRGB(0x2C2848, 1)};
    void (^key)(NSString *) = ^(NSString *name) {
        NSDictionary *style = @{NSFontAttributeName : [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold], NSForegroundColorAttributeName : ECInk()};
        const CGFloat wide = ceil([name sizeWithAttributes:style].width) + 14;
        NSTextAttachment *cap = [NSTextAttachment new];
        cap.image = [NSImage imageWithSize:NSMakeSize(wide, 22) flipped:NO drawingHandler:^BOOL(NSRect rect) {
            [ECRGB(0xFFFFFF, 0.75) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:6 yRadius:6] fill];
            [name drawAtPoint:NSMakePoint(7, 3) withAttributes:style];
            return YES;
        }];
        cap.bounds = NSMakeRect(0, -5, wide, 22);
        [line appendAttributedString:[NSAttributedString attributedStringWithAttachment:cap]];
    };
    void (^words)(NSString *) = ^(NSString *text) { [line appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:plain]]; };
    key(@"←"), words(@" "), key(@"→"), words(@"  to move,  "), key(@"esc"), words(@"  to close");
    return line;
}

- (void)build {
    ECThumbnails = [NSCache new];
    ECThumbnails.countLimit = 60;
    ECLoader = dispatch_queue_create("encore.thumbnails", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    const NSRect frame = NSMakeRect(0, 0, 1180, ECTall);
    _panel = (ECPanel *)ECFloating(ECPanel.class, frame);
    _panel.delegate = self;
    NSView *glass = ECGlass(frame, 30);
    _panel.contentView = glass;

    _strip = [[ECStrip alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, ECTall - ECHeader)];
    _strip.autoresizingMask = NSViewWidthSizable;
    [glass addSubview:_strip];

    const CGFloat middle = ECTall - ECHeader / 2;
    NSImageView *lens = [NSImageView imageViewWithImage:[[NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightMedium]]];
    lens.contentTintColor = ECInk();
    lens.frame = NSMakeRect(ECSide, middle - 11, 22, 22);
    [glass addSubview:lens];

    _search = [[NSTextField alloc] initWithFrame:NSMakeRect(ECSide + 32, middle - 13, 420, 26)];
    _search.bordered = NO;
    _search.drawsBackground = NO;
    _search.focusRingType = NSFocusRingTypeNone;
    _search.font = [NSFont systemFontOfSize:19];
    _search.textColor = ECInk();
    _search.cell.usesSingleLineMode = YES;
    _search.cell.scrollable = YES;
    _search.placeholderAttributedString = [[NSAttributedString alloc] initWithString:@"Search what you copied"
        attributes:@{NSFontAttributeName : _search.font, NSForegroundColorAttributeName : ECRGB(0x2C2848, 1)}];
    _search.accessibilityLabel = @"Search what you copied";
    _search.delegate = self;
    [glass addSubview:_search];

    _paste = [NSButton buttonWithTitle:@"" target:_strip action:@selector(use)];
    _paste.bordered = NO;
    _paste.wantsLayer = YES;
    _paste.layer.backgroundColor = ECBlue().CGColor;
    _paste.layer.cornerRadius = 20;
    _paste.attributedTitle = [[NSAttributedString alloc] initWithString:@"Paste ↵"
        attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold], NSForegroundColorAttributeName : NSColor.whiteColor}];
    _paste.accessibilityLabel = @"Paste";
    _paste.refusesFirstResponder = YES;
    _paste.frame = NSMakeRect(frame.size.width - 14 - 96, middle - 20, 96, 40);
    _paste.autoresizingMask = NSViewMinXMargin;
    [glass addSubview:_paste];

    _hint = ECLabel(NSMakeRect(NSMinX(_paste.frame) - 18 - 360, middle - 13, 360, 26), 14, ECRGB(0x2C2848, 1));
    _hint.autoresizingMask = NSViewMinXMargin;
    [glass addSubview:_hint];
    [self showKeys];

    _message = ECLabel(NSMakeRect(ECSide, ECTall - ECHeader - 48, 700, 24), 16, ECInk());
    [glass addSubview:_message];
}

- (void)showKeys {
    NSMutableAttributedString *keys = [ECKeys() mutableCopy];
    NSMutableParagraphStyle *right = [NSMutableParagraphStyle new];
    right.alignment = NSTextAlignmentRight;
    [keys addAttribute:NSParagraphStyleAttributeName value:right range:NSMakeRange(0, keys.length)];
    _hint.attributedStringValue = keys;
}

- (void)refuse:(NSString *)message {
    _hint.stringValue = message;
    _hint.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    _hint.alignment = NSTextAlignmentRight;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self showKeys]; });
}

- (void)toggle {
    if (_open) return [self hide];
    _opening = YES;
    _asked = CACurrentMediaTime();
    ECEmit(EC_EVENT_OPEN, 0, nil);
}

- (void)show:(NSArray<NSString *> *)fields {
    NSMutableArray<ECCard *> *cards = [NSMutableArray array];
    for (NSUInteger at = 1; at + 5 <= fields.count; at += 5) {
        ECCard *card = [ECCard new];
        card.clip = strtoull(fields[at].UTF8String, NULL, 10);
        card.kind = fields[at + 1];
        card.body = fields[at + 2];
        card.app = fields[at + 3];
        card.age = fields[at + 4];
        [cards addObject:card];
    }
    _message.stringValue = fields.firstObject ?: @"";
    _message.hidden = cards.count > 0;
    _paste.enabled = cards.count > 0;
    _paste.alphaValue = cards.count > 0 ? 1 : 0.4;
    if (_opening) {
        const NSRect screen = ECScreen().visibleFrame;
        [_panel setFrame:NSMakeRect(NSMinX(screen) + ECMargin, NSMinY(screen) + ECMargin, screen.size.width - 2 * ECMargin, ECTall) display:NO];
        _search.stringValue = @"";
        _strip.selected = 0;
    }
    _strip.cards = cards;
    if (_opening) [self appear];
    _opening = NO;
}

- (void)appear {
    _open = YES;
    if (ECTesting) {
        // Stays behind the user's windows and leaves their keyboard alone.
        [_panel orderBack:nil];
        [CATransaction flush];
        fprintf(stderr, "open: %lu cards in %.1f ms\n", _strip.cards.count, (CACurrentMediaTime() - _asked) * 1000);
        return;
    }
    const NSRect place = _panel.frame;
    _panel.alphaValue = 0;
    if (!ECStill()) [_panel setFrameOrigin:NSMakePoint(NSMinX(place), NSMinY(place) - 16)];
    [_panel makeKeyAndOrderFront:nil];
    [_panel makeFirstResponder:_search];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = ECMove;
        self->_panel.animator.alphaValue = 1;
        [self->_panel.animator setFrame:place display:YES];
    }];
}

- (void)hide {
    if (!_open) return;
    _open = NO;
    // At once: whatever comes next needs the keyboard in the other app.
    [_panel orderOut:nil];
}

- (void)windowDidResignKey:(NSNotification *)note { (void)note; [self hide]; }

- (void)controlTextDidChange:(NSNotification *)note {
    (void)note;
    _strip.selected = 0;
    ECEmit(EC_EVENT_SEARCH, 0, _search.stringValue);
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    (void)control, (void)view;
    if (command == @selector(moveLeft:)) [_strip select:_strip.selected - 1];
    else if (command == @selector(moveRight:)) [_strip select:_strip.selected + 1];
    else if (command == @selector(moveToLeftEndOfLine:)) [_strip select:0];
    else if (command == @selector(moveToRightEndOfLine:)) [_strip select:_strip.cards.count - 1];
    else if (command == @selector(insertNewline:)) [_strip use];
    else if (command == @selector(cancelOperation:)) [self hide];
    else if (command == @selector(deleteToBeginningOfLine:) && _search.stringValue.length == 0) {
        if (_strip.cards.count > 0) ECEmit(EC_EVENT_FORGET, _strip.cards[_strip.selected].clip, nil);
    } else return NO;
    return YES;
}
@end

static ECTray *ECTheTray(void) {
    if (!ECOnly) {
        ECOnly = [ECTray new];
        [ECOnly build];
    }
    return ECOnly;
}

void ECToggleTray(void) { [ECTheTray() toggle]; }
void ECHideTray(void) { [ECOnly hide]; }

void ec_show_cards(const uint8_t *text, size_t text_len) {
    @autoreleasepool {
        NSMutableArray<NSString *> *fields = [[ECString(text, text_len) componentsSeparatedByString:@"\0"] mutableCopy];
        [fields removeLastObject];
        [ECTheTray() show:fields];
    }
}

void ec_refuse(const uint8_t *text, size_t text_len) {
    @autoreleasepool { [ECTheTray() refuse:ECString(text, text_len)]; }
}

void ECToast(NSString *message) {
    static NSPanel *toast;
    [toast orderOut:nil];
    NSTextField *label = ECLabel(NSZeroRect, 15, ECInk());
    label.stringValue = message;
    [label sizeToFit];
    const NSSize size = NSMakeSize(ceil(label.frame.size.width) + 44, 46);
    const NSRect screen = ECScreen().visibleFrame;
    toast = ECFloating(NSPanel.class, NSMakeRect(NSMidX(screen) - size.width / 2, NSMinY(screen) + 40, size.width, size.height));
    toast.ignoresMouseEvents = YES;
    toast.contentView = ECGlass(NSMakeRect(0, 0, size.width, size.height), 23);
    [label setFrameOrigin:NSMakePoint(22, (size.height - label.frame.size.height) / 2)];
    [toast.contentView addSubview:label];
    [toast orderFrontRegardless];
    NSPanel *mine = toast;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [mine orderOut:nil]; });
}

// --- For the test script

NSWindow *ECTrayWindow(void) { return ECTheTray()->_panel; }
void ECTrayCommand(SEL command) { [ECTheTray() control:ECTheTray()->_search textView:[NSTextView new] doCommandBySelector:command]; }
void ECTrayType(NSString *text) {
    ECTheTray()->_search.stringValue = text;
    [ECTheTray() controlTextDidChange:[NSNotification notificationWithName:@"test" object:nil]];
}
void ECTrayClick(CGFloat x, CGFloat y, NSInteger clicks) {
    [ECTheTray()->_strip clickAt:NSMakePoint(x, ECTall - y) clicks:1];
    if (clicks > 1) [ECTheTray()->_strip clickAt:NSMakePoint(x, ECTall - y) clicks:2];
}
