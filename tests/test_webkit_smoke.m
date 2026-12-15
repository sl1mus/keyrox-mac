/* Real WebKit with bundled UI and a mock native message handler.
 * No HID, launchctl, network fetch or hardware mutation. */
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import "../gui/src/KeyroxBridgePolicy.h"
#include <stdio.h>
#include <string.h>

@interface KRSmoke : NSObject <WKNavigationDelegate, WKScriptMessageHandler>
@property(nonatomic,strong) NSURL *expected;
@property(nonatomic,strong) NSMutableSet<NSString *> *actions;
@property(nonatomic) BOOL loaded;
@property(nonatomic) BOOL failed;
@property(nonatomic) NSUInteger rejected;
@property(nonatomic) NSUInteger rejectedMessages;
@end
@implementation KRSmoke
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    BOOL allowed = KRTrustedDocument(self.expected, action.request.URL, action.targetFrame.isMainFrame);
    if (!allowed) ++self.rejected;
    handler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.loaded = YES;
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    self.failed = YES;
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (!self.loaded) self.failed = YES;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!KRTrustedDocument(self.expected, message.frameInfo.request.URL, message.frameInfo.isMainFrame) ||
        !KRTrustedDocument(self.expected, message.webView.URL, YES)) {
        ++self.rejectedMessages;
        return;
    }
    id action = [message.body isKindOfClass:NSDictionary.class] ? message.body[@"action"] : nil;
    if ([action isKindOfClass:NSString.class]) [self.actions addObject:action];
}
@end

static BOOL waitFor(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + timeout;
    while (!condition() && NSProcessInfo.processInfo.systemUptime < deadline)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    return condition();
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSString *path = [[[NSFileManager defaultManager] stringWithFileSystemRepresentation:argv[1]
                                         length:strlen(argv[1])] stringByStandardizingPath];
        if (!path.isAbsolutePath) path = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:path];
        KRSmoke *probe = [KRSmoke new];
        probe.expected = [NSURL fileURLWithPath:path.stringByResolvingSymlinksInPath];
        probe.actions = [NSMutableSet set];
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
        [config.userContentController addScriptMessageHandler:probe name:@"keyrox"];
        WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0,0,1000,700) configuration:config];
        view.navigationDelegate = probe;
        [view loadFileURL:probe.expected allowingReadAccessToURL:probe.expected.URLByDeletingLastPathComponent];
        NSSet *expectedActions = [NSSet setWithArray:@[@"loadProfilesFromFile",@"getStatus",@"getWatchdogStatus"]];
        if (!waitFor(^BOOL{ return probe.failed || (probe.loaded && [expectedActions isSubsetOfSet:probe.actions]); }, 20) ||
            probe.failed || probe.rejectedMessages || ![expectedActions isSubsetOfSet:probe.actions]) {
            fprintf(stderr, "FAIL: bundled UI did not initialize (loaded=%d, failed=%d, actions=%lu, rejected=%lu)\n",
                    probe.loaded, probe.failed, (unsigned long)probe.actions.count, (unsigned long)probe.rejectedMessages);
            return 1;
        }
        __block BOOL done = NO, correct = NO;
        NSString *literal = @"\"<&> ' literal\\n text";
        [view callAsyncJavaScript:@"window.onToastMessage(payload); return document.getElementById('toast-notification').textContent;"
                        arguments:@{@"payload":@{@"message":literal}}
                          inFrame:nil inContentWorld:WKContentWorld.pageWorld
                completionHandler:^(id result, NSError *error) {
                    correct = !error && [result isEqual:literal]; done = YES;
                }];
        if (!waitFor(^BOOL{ return done; }, 5) || !correct) {
            fprintf(stderr, "FAIL: structured native callback\n"); return 1;
        }
        done = NO; correct = NO;
        [view callAsyncJavaScript:@"const canvas = document.getElementById('keyboard-canvas'); const keys = [...canvas.querySelectorAll('.keycap')]; const r = canvas.getBoundingClientRect(); return keys.length === 87 && new Set(keys.map(k => k.id)).size === 87 && keys.every(k => { const b = k.getBoundingClientRect(); return b.width > 0 && b.height > 0 && b.left >= r.left - 1 && b.right <= r.right + 1 && b.top >= r.top - 1 && b.bottom <= r.bottom + 1; }) && !getComputedStyle(canvas).backgroundImage.includes('url(') && !getComputedStyle(document.body).fontFamily.includes('OpenSans');"
                        arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld
                completionHandler:^(id result, NSError *error) {
                    correct = !error && [result respondsToSelector:@selector(boolValue)] && [result boolValue]; done = YES;
                }];
        if (!waitFor(^BOOL{ return done; }, 5) || !correct) {
            fprintf(stderr, "FAIL: rendered keyboard layout or removed asset dependency\n"); return 1;
        }
        puts("PASS: 87 unique visible keycaps within canvas; no legacy font or background dependency");
        NSUInteger before = probe.rejected;
        // A different local resource must not become a privileged main document.
        NSURL *other = [probe.expected.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"keys.js"];
        [view loadFileURL:other allowingReadAccessToURL:probe.expected.URLByDeletingLastPathComponent];
        if (!waitFor(^BOOL{ return probe.rejected > before; }, 5)) {
            fprintf(stderr, "FAIL: navigation boundary\n"); return 1;
        }
        [config.userContentController removeScriptMessageHandlerForName:@"keyrox"];
        puts("PASS: real WebKit bundled UI startup, native bridge callbacks, structured literal and blocked alternate document");
        return 0;
    }
}
