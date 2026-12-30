// The menu bar item, the shortcut, the event queue and the test script.
#import "encore_shared.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#include <dlfcn.h>

BOOL ECTesting;

// --- Events

@interface ECEvent : NSObject
@property int32_t kind;
@property uint64_t number;
@property(copy) NSString *text;
@end
@implementation ECEvent
@end

static NSMutableArray<ECEvent *> *ECQueue;
static ECEvent *ECCurrent;

void ECEmit(int32_t kind, uint64_t number, NSString *text) {
    ECEvent *event = [ECEvent new];
    event.kind = kind;
    event.number = number;
    event.text = text ?: @"";
    [ECQueue addObject:event];
    // Wakes the loop below when this comes from a timer.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

int32_t ec_next_event(void) {
    for (;;) {
        @autoreleasepool {
            if (ECQueue.count > 0) {
                ECCurrent = ECQueue.firstObject;
                [ECQueue removeObjectAtIndex:0];
                return ECCurrent.kind;
            }
            // One at a time, so that a search is answered before the key after it is read.
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
        }
    }
}

uint64_t ec_event_number(void) { return ECCurrent.number; }
size_t ec_event_text(uint8_t *out, size_t out_len) {
    @autoreleasepool { return ECCopy([ECCurrent.text dataUsingEncoding:NSUTF8StringEncoding], out, out_len); }
}

NSString *ECString(const uint8_t *text, size_t length) {
    return [[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding] ?: @"";
}

size_t ECCopy(NSData *data, uint8_t *out, size_t out_len) {
    if (data.length <= out_len && data.length > 0) memcpy(out, data.bytes, data.length);
    return data.length;
}

NSData *ECFields(NSArray<NSString *> *fields) {
    return [[[fields componentsJoinedByString:@"\0"] stringByAppendingString:@"\0"] dataUsingEncoding:NSUTF8StringEncoding];
}

// --- The menu

@interface ECTarget : NSObject <NSApplicationDelegate, NSMenuItemValidation>
@end
@implementation ECTarget
- (void)openTray:(id)sender {
    (void)sender;
    // After the menu has closed, or it would take the keyboard back from the tray.
    dispatch_async(dispatch_get_main_queue(), ^{ ECToggleTray(); });
}
- (void)allowPaste:(id)sender {
    (void)sender;
    if (!CGPreflightPostEventAccess()) CGRequestPostEventAccess();
}
- (void)allowRead:(id)sender {
    (void)sender;
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"]];
}
- (void)toggleLogin:(id)sender {
    (void)sender;
    SMAppService *service = SMAppService.mainAppService;
    NSError *error = nil;
    const BOOL ok = service.status == SMAppServiceStatusEnabled ? [service unregisterAndReturnError:&error] : [service registerAndReturnError:&error];
    if (!ok) NSLog(@"encore: open at login: %@", error.localizedDescription);
    if (!ok || service.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
}
- (void)clearHistory:(id)sender {
    (void)sender;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Forget everything you copied?";
    alert.informativeText = @"The history is deleted from this Mac. What is on the clipboard now stays there.";
    [alert addButtonWithTitle:@"Forget everything"].hasDestructiveAction = YES;
    [alert addButtonWithTitle:@"Cancel"];
    [NSApp activate];
    if ([alert runModal] == NSAlertFirstButtonReturn) ECEmit(EC_EVENT_FORGET_ALL, 0, nil);
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(toggleLogin:)) item.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(allowPaste:)) item.state = CGPreflightPostEventAccess() ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(allowRead:)) item.hidden = ECMayRead();
    return YES;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    (void)app;
    ECEmit(EC_EVENT_QUIT, 0, nil);
    return NSTerminateCancel;
}
@end

static void ECAddMenu(ECTarget *target, BOOL shortcut) {
    static NSStatusItem *status;
    status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"list.clipboard" accessibilityDescription:@"Encore"];
    icon.template = YES;
    status.button.image = icon;
    NSMenu *menu = [NSMenu new];
    NSMenuItem *open = [menu addItemWithTitle:@"Open Encore" action:@selector(openTray:) keyEquivalent:shortcut ? @"v" : @""];
    open.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    open.target = target;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Allow reading the clipboard…" action:@selector(allowRead:) keyEquivalent:@""].target = target;
    [menu addItemWithTitle:@"Paste for me" action:@selector(allowPaste:) keyEquivalent:@""].target = target;
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) {
        [menu addItemWithTitle:@"Open at login" action:@selector(toggleLogin:) keyEquivalent:@""].target = target;
    }
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Forget everything…" action:@selector(clearHistory:) keyEquivalent:@""].target = target;
    [menu addItemWithTitle:@"Quit Encore" action:@selector(terminate:) keyEquivalent:@""].target = NSApp;
    status.menu = menu;
}

static OSStatus ECHotKey(EventHandlerCallRef next, EventRef event, void *data) {
    (void)next, (void)event, (void)data;
    ECToggleTray();
    return noErr;
}

static BOOL ECTakeShortcut(void) {
    const EventTypeSpec spec = {kEventClassKeyboard, kEventHotKeyPressed};
    const EventHotKeyID identifier = {.signature = 'ECht', .id = 1};
    static EventHotKeyRef reference;
    return InstallEventHandler(GetApplicationEventTarget(), ECHotKey, 1, &spec, NULL, NULL) == noErr &&
           RegisterEventHotKey(kVK_ANSI_V, cmdKey | shiftKey, identifier, GetApplicationEventTarget(), kEventHotKeyExclusive, &reference) == noErr;
}

// --- Pasting

void ec_paste(void) {
    @autoreleasepool {
        ECHideTray();
        if (ECTesting) {
            fprintf(stderr, "paste: %s\n", [ECBoard() stringForType:NSPasteboardTypeString].UTF8String ?: [ECBoard().types componentsJoinedByString:@" "].UTF8String);
            return;
        }
        if (!CGPreflightPostEventAccess()) {
            ECToast(@"Copied. Press ⌘V to paste.");
            return;
        }
        // The app in front needs a moment to have the keyboard again.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
            for (int down = 1; down >= 0; down--) {
                CGEventRef key = CGEventCreateKeyboardEvent(source, kVK_ANSI_V, down);
                CGEventSetFlags(key, kCGEventFlagMaskCommand);
                CGEventPost(kCGSessionEventTap, key);
                CFRelease(key);
            }
            CFRelease(source);
        });
    }
}

// --- The test script: acts on our own window and clipboard, never on the system's.

static NSMutableArray<NSString *> *ECScript;

static NSWindow *ECBackdrop;

// Colours and a page of text for the glass to blur, behind everything the user has open.
static void ECShowBackdrop(BOOL dark) {
    const NSRect tray = ECTrayWindow().frame;
    ECBackdrop = [[NSWindow alloc] initWithContentRect:NSMakeRect(NSMinX(tray) - 20, NSMinY(tray) - 20, tray.size.width + 40, 760)
                                             styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    ECBackdrop.releasedWhenClosed = NO;
    const NSSize size = ECBackdrop.frame.size;
    NSImage *picture = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSColor *(^rgb)(uint32_t, CGFloat) = ^(uint32_t value, CGFloat alpha) {
            return [NSColor colorWithSRGBRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0 blue:(value & 255) / 255.0 alpha:alpha];
        };
        [rgb(dark ? 0x101014 : 0x8A78C4, 1) setFill];
        NSRectFill(rect);
        if (dark) return YES;
        const struct { CGFloat x, y; uint32_t color; } glows[] = {{0.04, 0.06, 0x2F5FC4}, {0.96, 0, 0x3E9DB4}, {0.94, 0.9, 0xD9708F}, {0.08, 0.94, 0xF6C9A0}};
        for (int i = 0; i < 4; i++) {
            const NSPoint at = NSMakePoint(glows[i].x * size.width, glows[i].y * size.height);
            [[[NSGradient alloc] initWithStartingColor:rgb(glows[i].color, 1) endingColor:rgb(glows[i].color, 0)]
                drawFromCenter:at radius:0 toCenter:at radius:size.width * 0.5 options:0];
        }
        NSShadow *shadow = [NSShadow new];
        shadow.shadowColor = rgb(0x141032, 0.35);
        shadow.shadowBlurRadius = 50;
        [NSGraphicsContext saveGraphicsState];
        [shadow set];
        [NSColor.whiteColor setFill];
        const NSRect page = NSMakeRect(size.width / 2 - 340, 290, 680, 430);
        [[NSBezierPath bezierPathWithRoundedRect:page xRadius:14 yRadius:14] fill];
        [NSGraphicsContext restoreGraphicsState];
        [@"Weekend plan" drawAtPoint:NSMakePoint(NSMinX(page) + 34, NSMaxY(page) - 84) withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:28 weight:NSFontWeightBold], NSForegroundColorAttributeName : rgb(0x1D1B2A, 1)}];
        [@"Leave on Friday after work. Things to remember:" drawAtPoint:NSMakePoint(NSMinX(page) + 34, NSMaxY(page) - 118) withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:17], NSForegroundColorAttributeName : rgb(0x1D1B2A, 1)}];
        return YES;
    }];
    ECBackdrop.contentView = [NSImageView imageViewWithImage:picture];
    for (NSWindow *window in @[ ECBackdrop, ECTrayWindow() ]) {
        window.ignoresMouseEvents = YES;
        window.level = NSPopUpMenuWindowLevel;
        [window orderFrontRegardless];
    }
}

static void ECStep(void) {
    if (ECScript.count == 0) return;
    NSString *line = ECScript.firstObject;
    [ECScript removeObjectAtIndex:0];
    const NSRange space = [line rangeOfString:@" "];
    NSString *verb = space.length ? [line substringToIndex:space.location] : line;
    NSString *rest = space.length ? [line substringFromIndex:NSMaxRange(space)] : @"";
    double delay = 0.05;
    if ([verb isEqual:@"from"]) ECPretendApp = rest;
    else if ([verb isEqual:@"wait"]) delay = rest.doubleValue / 1000;
    else if ([verb isEqual:@"copy"] || [verb isEqual:@"secret"]) {
        [ECBoard() clearContents];
        [ECBoard() setString:rest forType:NSPasteboardTypeString];
        if ([verb isEqual:@"secret"]) [ECBoard() setString:@"" forType:@"org.nspasteboard.ConcealedType"];
        delay = 0.6;
    } else if ([verb isEqual:@"picture"]) {
        [ECBoard() clearContents];
        [ECBoard() writeObjects:@[ [[NSImage alloc] initWithContentsOfFile:rest] ]];
        delay = 0.9;
    } else if ([verb isEqual:@"file"]) {
        [ECBoard() clearContents];
        [ECBoard() writeObjects:@[ [NSURL fileURLWithPath:rest] ]];
        delay = 0.6;
    } else if ([verb isEqual:@"open"]) ECToggleTray();
    else if ([verb isEqual:@"key"]) ECTrayCommand(NSSelectorFromString(rest));
    else if ([verb isEqual:@"type"]) ECTrayType(rest);
    else if ([verb isEqual:@"click"] || [verb isEqual:@"double"]) {
        NSArray<NSString *> *at = [rest componentsSeparatedByString:@" "];
        ECTrayClick(at[0].doubleValue, at[1].doubleValue, [verb isEqual:@"double"] ? 2 : 1);
    } else if ([verb isEqual:@"backdrop"]) ECShowBackdrop([rest isEqual:@"dark"]);
    else if ([verb isEqual:@"shot"]) {
        // Glass only exists once the window server has drawn it over something on screen, so with a
        // backdrop both windows come to the front for the picture. They take no clicks or keys.
        CGImageRef (*capture)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
        CGRect area = CGRectNull;
        if (ECBackdrop) {
            const NSRect frame = ECBackdrop.frame;
            area = CGRectMake(NSMinX(frame), NSMaxY(NSScreen.screens.firstObject.frame) - NSMaxY(frame), frame.size.width, frame.size.height);
        }
        CGImageRef image = capture ? capture(area, ECBackdrop ? 1 : 1 << 3, ECBackdrop ? 0 : (uint32_t)ECTrayWindow().windowNumber, 0) : NULL;
        NSBitmapImageRep *picture = image ? [[NSBitmapImageRep alloc] initWithCGImage:image] : nil;
        if (image) CGImageRelease(image);
        [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:rest atomically:YES];
    } else if ([verb isEqual:@"quit"]) ECEmit(EC_EVENT_QUIT, 0, nil);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ ECStep(); });
}

void ec_app_init(int32_t testing) {
    @autoreleasepool {
        ECTesting = testing != 0;
        ECQueue = [NSMutableArray array];
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        static ECTarget *target;
        target = [ECTarget new];
        NSApp.delegate = target;
        // Never seen, but it is what makes ⌘A, ⌘C and ⌘V work in the search field.
        NSMenu *bar = [NSMenu new], *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
        [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
        [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
        [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
        [edit addItemWithTitle:@"Select all" action:@selector(selectAll:) keyEquivalent:@"a"];
        [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""].submenu = edit;
        NSApp.mainMenu = bar;
        [NSApp finishLaunching];
        ECWatchClipboard();

        const char *script = getenv("ENCORE_DRIVE");
        if (ECTesting) {
            if (!script) {
                ECAddMenu(target, NO);
                return;
            }
            static id awake;
            awake = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep reason:@"test script"];
            NSString *text = [NSString stringWithContentsOfFile:@(script) encoding:NSUTF8StringEncoding error:nil];
            ECScript = [[text componentsSeparatedByString:@"\n"] mutableCopy];
            [ECScript removeObject:@""];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ ECStep(); });
            return;
        }
        const BOOL shortcut = ECTakeShortcut();
        ECAddMenu(target, shortcut);
        if (!shortcut) ECToast(@"⇧⌘V belongs to another app. Open Encore from the menu bar.");
    }
}
