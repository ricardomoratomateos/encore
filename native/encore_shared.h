#import <AppKit/AppKit.h>
#include "encore_mac.h"

// Queues an event for ec_next_event.
void ECEmit(int32_t event, uint64_t number, NSString *text);
NSString *ECString(const uint8_t *text, size_t length);
size_t ECCopy(NSData *data, uint8_t *out, size_t out_len);
NSData *ECFields(NSArray<NSString *> *fields);
extern BOOL ECTesting;

// encore_clipboard.m
NSPasteboard *ECBoard(void);
void ECWatchClipboard(void);
// The app the test script says it copies from.
extern NSString *ECPretendApp;
BOOL ECMayRead(void);

// encore_tray.m
void ECToggleTray(void);
void ECHideTray(void);
void ECToast(NSString *message);
// For the test script.
NSWindow *ECTrayWindow(void);
void ECTrayCommand(SEL command);
void ECTrayType(NSString *text);
void ECTrayClick(CGFloat x, CGFloat y, NSInteger clicks);
