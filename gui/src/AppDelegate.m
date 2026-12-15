#import "KeyroxValidation.h"
#import "AppDelegate.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/stat.h>
#include "keyrox_reset.h"
#include "keyrox_service.h"
#include "keyrox_keys.h"

@interface TitleBarDragView : NSView
@end

@implementation TitleBarDragView
- (void)mouseDown:(NSEvent *)event {
    if (event.clickCount == 2) {
        [self.window zoom:nil];
    } else {
        [self.window performWindowDragWithEvent:event];
    }
}
- (BOOL)mouseDownCanMoveWindow {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
@end

@interface AppDelegate () {
    keyrox_device_t *_dev;
    dispatch_queue_t _hidQueue;
    dispatch_queue_t _serviceQueue;
    NSTimer *_pollTimer;
    BOOL _lastConnected;
    NSTimeInterval _lastWakeReset;
}
@end

@implementation AppDelegate

- (void)setupMainMenu {
    NSMenu *mainMenu = [[NSMenu alloc] init];

    // 1. Application Menu (Keyrox)
    NSMenuItem *appMenuItem = [[NSMenuItem alloc] init];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"Keyrox"];
    
    // About
    NSMenuItem *aboutItem = [[NSMenuItem alloc] initWithTitle:@"О программе Keyrox"
                                                       action:@selector(showAboutPanel:)
                                                keyEquivalent:@""];
    [aboutItem setTarget:self];
    [appMenu addItem:aboutItem];

    // Check for Updates
    NSMenuItem *updateItem = [[NSMenuItem alloc] initWithTitle:@"Проверить обновления..."
                                                        action:@selector(checkForUpdates:)
                                                 keyEquivalent:@""];
    [updateItem setTarget:self];
    [appMenu addItem:updateItem];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Preferences / Settings (Cmd+,)
    NSMenuItem *prefsItem = [[NSMenuItem alloc] initWithTitle:@"Настройки..."
                                                       action:@selector(openSettingsTab:)
                                                keyEquivalent:@","];
    [prefsItem setTarget:self];
    [appMenu addItem:prefsItem];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Services
    NSMenuItem *servicesItem = [[NSMenuItem alloc] initWithTitle:@"Службы"
                                                          action:nil
                                                   keyEquivalent:@""];
    NSMenu *servicesMenu = [[NSMenu alloc] initWithTitle:@"Службы"];
    [servicesItem setSubmenu:servicesMenu];
    [NSApp setServicesMenu:servicesMenu];
    [appMenu addItem:servicesItem];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Hide / Show
    [appMenu addItemWithTitle:@"Скрыть Keyrox" action:@selector(hide:) keyEquivalent:@"h"];
    NSMenuItem *hideOthers = [[NSMenuItem alloc] initWithTitle:@"Скрыть остальные"
                                                        action:@selector(hideOtherApplications:)
                                                 keyEquivalent:@"h"];
    [hideOthers setKeyEquivalentModifierMask:NSEventModifierFlagCommand | NSEventModifierFlagOption];
    [appMenu addItem:hideOthers];
    [appMenu addItemWithTitle:@"Показать все" action:@selector(unhideAllApplications:) keyEquivalent:@""];

    [appMenu addItem:[NSMenuItem separatorItem]];

    // Quit
    [appMenu addItemWithTitle:@"Завершить Keyrox" action:@selector(terminate:) keyEquivalent:@"q"];

    [appMenuItem setSubmenu:appMenu];
    [mainMenu addItem:appMenuItem];

    // 2. Device Menu (Устройство)
    NSMenuItem *deviceMenuItem = [[NSMenuItem alloc] init];
    NSMenu *deviceMenu = [[NSMenu alloc] initWithTitle:@"Устройство"];

    NSMenuItem *readSettingsItem = [[NSMenuItem alloc] initWithTitle:@"Считать настройки с клавиатуры"
                                                              action:@selector(menuReadSettings:)
                                                       keyEquivalent:@"r"];
    [readSettingsItem setTarget:self];
    [deviceMenu addItem:readSettingsItem];

    NSMenuItem *saveProfileItem = [[NSMenuItem alloc] initWithTitle:@"Сохранить локальный профиль"
                                                             action:@selector(menuSaveProfile:)
                                                      keyEquivalent:@"s"];
    [saveProfileItem setTarget:self];
    [deviceMenu addItem:saveProfileItem];

    [deviceMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *reviveItem = [[NSMenuItem alloc] initWithTitle:@"⚡ Перезапуск шины USB (Revive)"
                                                        action:@selector(menuReviveUSB:)
                                                 keyEquivalent:@"R"];
    [reviveItem setTarget:self];
    [deviceMenu addItem:reviveItem];

    [deviceMenuItem setSubmenu:deviceMenu];
    [mainMenu addItem:deviceMenuItem];

    // 3. Window Menu (Окно)
    NSMenuItem *windowMenuItem = [[NSMenuItem alloc] init];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Окно"];
    [windowMenu addItemWithTitle:@"Свернуть" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:@"Развернуть" action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:@"Закрыть окно" action:@selector(performClose:) keyEquivalent:@"w"];
    [windowMenu addItemWithTitle:@"Все окна — на передний план" action:@selector(arrangeInFront:) keyEquivalent:@""];

    [windowMenuItem setSubmenu:windowMenu];
    [mainMenu addItem:windowMenuItem];
    [NSApp setWindowsMenu:windowMenu];

    // 4. Help Menu (Справка)
    NSMenuItem *helpMenuItem = [[NSMenuItem alloc] init];
    NSMenu *helpMenu = [[NSMenu alloc] initWithTitle:@"Справка"];

    NSMenuItem *githubItem = [[NSMenuItem alloc] initWithTitle:@"Репозиторий проекта на GitHub..."
                                                        action:@selector(openGitHubPage:)
                                                 keyEquivalent:@""];
    [githubItem setTarget:self];
    [helpMenu addItem:githubItem];

    NSMenuItem *issueItem = [[NSMenuItem alloc] initWithTitle:@"Сообщить об ошибке (GitHub Issues)..."
                                                       action:@selector(openGitHubIssues:)
                                                keyEquivalent:@""];
    [issueItem setTarget:self];
    [helpMenu addItem:issueItem];

    [helpMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *checkUpdatesHelpItem = [[NSMenuItem alloc] initWithTitle:@"Проверить обновления..."
                                                                  action:@selector(checkForUpdates:)
                                                           keyEquivalent:@""];
    [checkUpdatesHelpItem setTarget:self];
    [helpMenu addItem:checkUpdatesHelpItem];

    [helpMenuItem setSubmenu:helpMenu];
    [mainMenu addItem:helpMenuItem];
    [NSApp setHelpMenu:helpMenu];

    [NSApp setMainMenu:mainMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    _hidQueue = dispatch_queue_create("org.redsquare.keyrox.hid", DISPATCH_QUEUE_SERIAL);
    _serviceQueue = dispatch_queue_create("org.redsquare.keyrox.service", DISPATCH_QUEUE_SERIAL);
    _lastConnected = NO;

    [self setupMainMenu];

    // Window Setup (1080x810 borderless, resizable with custom drag area)
    NSRect frame = NSMakeRect(0, 0, 1080, 810);
    NSUInteger styleMask = NSWindowStyleMaskTitled | 
                           NSWindowStyleMaskClosable | 
                           NSWindowStyleMaskMiniaturizable | 
                           NSWindowStyleMaskResizable |
                           NSWindowStyleMaskFullSizeContentView;

    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:styleMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];

    self.window.minSize = NSMakeSize(1000, 750);

    self.window.title = @"Red Square Keyrox TKL";
    self.window.titlebarAppearsTransparent = YES;
    self.window.titleVisibility = NSWindowTitleHidden;
    self.window.movableByWindowBackground = YES;
    self.window.backgroundColor = [NSColor colorWithCalibratedRed:0.08 green:0.08 blue:0.09 alpha:1.0];
    [self.window setSharingType:NSWindowSharingReadOnly];
    [self.window center];

    // Hide default traffic light buttons to match original DirectUI design
    [[self.window standardWindowButton:NSWindowCloseButton] setHidden:YES];
    [[self.window standardWindowButton:NSWindowMiniaturizeButton] setHidden:YES];
    [[self.window standardWindowButton:NSWindowZoomButton] setHidden:YES];

    // WKWebView Configuration
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    WKUserContentController *userContent = [[WKUserContentController alloc] init];
    [userContent addScriptMessageHandler:self name:@"keyrox"];
    config.userContentController = userContent;
    [config.preferences setValue:@YES forKey:@"developerExtrasEnabled"];

    self.webView = [[WKWebView alloc] initWithFrame:self.window.contentView.bounds configuration:config];
    self.webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.webView.navigationDelegate = self;
    [self.webView setValue:@NO forKey:@"drawsBackground"];

    [self.window.contentView addSubview:self.webView];

    // Add native titlebar drag overlay (leaving right 112px for minimize, maximize and close buttons)
    NSRect dragFrame = NSMakeRect(0, self.window.contentView.bounds.size.height - 34, self.window.contentView.bounds.size.width - 112, 34);
    TitleBarDragView *dragView = [[TitleBarDragView alloc] initWithFrame:dragFrame];
    dragView.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [self.window.contentView addSubview:dragView positioned:NSWindowAbove relativeTo:self.webView];

    // Load UI HTML
    NSURL *uiURL = [[NSBundle mainBundle] URLForResource:@"index" withExtension:@"html" subdirectory:@"ui"];
    if (uiURL) {
        [self.webView loadFileURL:uiURL allowingReadAccessToURL:[[NSBundle mainBundle] resourceURL]];
    } else {
        // Fallback to current working directory for development
        NSString *cwd = [[NSFileManager defaultManager] currentDirectoryPath];
        NSString *localPath = [cwd stringByAppendingPathComponent:@"gui/ui/index.html"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:localPath]) {
            localPath = [cwd stringByAppendingPathComponent:@"ui/index.html"];
        }
        NSURL *localURL = [NSURL fileURLWithPath:localPath];
        [self.webView loadFileURL:localURL allowingReadAccessToURL:[localURL URLByDeletingLastPathComponent]];
    }

    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];

    // Initial status query on startup (no periodic 2.5s polling to avoid USB packet collisions)
    [self checkDeviceStatus];
    [self setupWakeWatchdog];
    [self checkWatchdogStatus];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [_pollTimer invalidate];
    if (_dev) {
        keyrox_close(_dev);
        _dev = NULL;
    }
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    NSLog(@"[Keyrox] Web view loaded successfully.");
    NSString *snapName = [[[NSProcessInfo processInfo] environment] objectForKey:@"KEYROX_AUTO_SNAPSHOT"];
    if (snapName) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self captureSnapshot:snapName];
        });
    }

    if ([[[NSProcessInfo processInfo] environment] objectForKey:@"KEYROX_AUTO_SNAPSHOT_ALL"]) {
        NSArray *tabs = @[@"led", @"remap", @"custom", @"settings"];
        for (NSUInteger i = 0; i < tabs.count; i++) {
            NSString *tab = tabs[i];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((1.0 + i * 0.8) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                NSString *js = [NSString stringWithFormat:@"document.querySelector('.tab-btn[data-tab=\"%@\"]').click();", tab];
                [self.webView evaluateJavaScript:js completionHandler:nil];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self captureSnapshot:[NSString stringWithFormat:@"keyrox_tab_%@_v2_2.png", tab]];
                });
            });
        }
    }
}

- (void)captureSnapshot:(NSString *)filename {
    WKSnapshotConfiguration *snapConfig = [[WKSnapshotConfiguration alloc] init];
    [self.webView takeSnapshotWithConfiguration:snapConfig completionHandler:^(NSImage *snapshot, NSError *error) {
        if (snapshot) {
            CGImageRef cgImage = [snapshot CGImageForProposedRect:NULL context:nil hints:nil];
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cgImage];
            NSData *pngData = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *customDir = [[[NSProcessInfo processInfo] environment] objectForKey:@"KEYROX_SNAPSHOT_DIR"];
            NSString *targetDir = customDir;
            if (!targetDir || ![[NSFileManager defaultManager] fileExistsAtPath:targetDir]) {
                NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDesktopDirectory, NSUserDomainMask, YES);
                targetDir = paths.firstObject ?: NSTemporaryDirectory();
            }
            NSString *path = [targetDir stringByAppendingPathComponent:filename];
            [pngData writeToFile:path atomically:YES];
            NSLog(@"[Keyrox] Successfully saved UI snapshot to %@", path);
        } else {
            NSLog(@"[Keyrox] Snapshot failed: %@", error);
        }
    }];
}

#pragma mark - Device Helpers

- (keyrox_device_t *)ensureDevice {
    if (!_dev) {
        _dev = keyrox_open();
    }
    return _dev;
}

- (void)checkDeviceStatus {
    dispatch_async(_hidQueue, ^{
        keyrox_device_t *dev = [self ensureDevice];
        if (!dev) {
            if (self->_lastConnected) {
                self->_lastConnected = NO;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self sendJSEvent:@"onDeviceStatus" data:@{@"connected": @NO}];
                });
            }
            return;
        }

        keyrox_mode_t mode = 0;
        uint8_t bright = 0, speed = 0, profile = 0;
        char fw[32] = {0};

        int ret = keyrox_get_status(dev, &mode, &bright, &speed, &profile, fw, sizeof(fw));
        if (ret == 0) {
            self->_lastConnected = YES;
            NSDictionary *status = @{
                @"connected": @YES,
                @"mode": @((int)mode),
                @"modeName": [NSString stringWithUTF8String:keyrox_mode_to_string(mode)],
                @"brightness": @(bright),
                @"speed": @(speed),
                @"profile": profile == KEYROX_NO_PRESET ? [NSNull null] : @(profile),
                @"fw": [NSString stringWithUTF8String:fw] ?: @""
            };
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendJSEvent:@"onDeviceStatus" data:status];
            });
        } else {
            // Read failed, device might have disconnected
            keyrox_close(dev);
            self->_dev = NULL;
            self->_lastConnected = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendJSEvent:@"onDeviceStatus" data:@{@"connected": @NO}];
            });
        }
    });
}

- (void)sendJSEvent:(NSString *)eventName data:(NSDictionary *)data {
    NSError *err = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:data options:0 error:&err];
    if (!jsonData) return;
    NSString *jsonStr = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.%@ && window.%@(%@);", eventName, eventName, jsonStr];
    [self.webView evaluateJavaScript:js completionHandler:nil];
}

#pragma mark - Script Message Handler

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"keyrox"]) return;
    if (![message.body isKindOfClass:[NSDictionary class]]) return;

    NSDictionary *dict = (NSDictionary *)message.body;
    NSString *action = dict[@"action"];
    if (![action isKindOfClass:[NSString class]]) return;

    if ([action isEqualToString:@"closeWindow"]) {
        [NSApp terminate:nil];
        return;
    }
    if ([action isEqualToString:@"minimizeWindow"]) {
        [self.window miniaturize:nil];
        return;
    }
    if ([action isEqualToString:@"maximizeWindow"] || [action isEqualToString:@"zoomWindow"]) {
        [self.window zoom:nil];
        return;
    }
    if ([action isEqualToString:@"openUrl"]) {
        NSString *urlStr = dict[@"url"];
        if (urlStr) {
            [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:urlStr]];
        }
        return;
    }
    if ([action isEqualToString:@"showAbout"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showAboutPanel:nil];
        });
        return;
    }
    if ([action isEqualToString:@"checkForUpdates"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self checkForUpdates:nil];
        });
        return;
    }
    if ([action isEqualToString:@"reviveDevice"]) {
        [self reviveDeviceOnWake:NO];
        return;
    }
    if ([action isEqualToString:@"getWatchdogStatus"]) {
        [self checkWatchdogStatus];
        return;
    }
    if ([action isEqualToString:@"installWatchdog"]) {
        [self installWatchdogDaemon];
        return;
    }
    if ([action isEqualToString:@"uninstallWatchdog"]) {
        [self uninstallWatchdogDaemon];
        return;
    }
    if ([action isEqualToString:@"takeSnapshot"]) {
        NSString *name = dict[@"name"] ?: @"keyrox_tab_snapshot.png";
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self captureSnapshot:name];
        });
        return;
    }
    if ([action isEqualToString:@"saveProfileToFile"]) {
        NSDictionary *data = dict[@"data"];
        BOOL ok = NO;
        if ([data isKindOfClass:[NSDictionary class]] && [NSJSONSerialization isValidJSONObject:data]) {
            NSString *appSupport = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
            NSString *dir = [appSupport stringByAppendingPathComponent:@"Keyrox"];
            NSString *filePath = [dir stringByAppendingPathComponent:@"profiles.json"];
            NSData *jsonData = [NSJSONSerialization dataWithJSONObject:data options:NSJSONWritingPrettyPrinted error:nil];
            ok = jsonData && jsonData.length <= 1024 * 1024 &&
                 [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil] &&
                 [jsonData writeToFile:filePath options:NSDataWritingAtomic error:nil];
        }
        [self sendJSEvent:@"onProfileSaved" data:@{@"saved": @(ok)}];
        return;
    }
    if ([action isEqualToString:@"loadProfilesFromFile"]) {
        NSString *appSupport = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
        NSString *filePath = [[appSupport stringByAppendingPathComponent:@"Keyrox"] stringByAppendingPathComponent:@"profiles.json"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:filePath]) {
            NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:nil];
            NSData *jsonData = attributes && [attributes fileSize] <= 1024 * 1024 ? [NSData dataWithContentsOfFile:filePath] : nil;
            id profilesData = jsonData && jsonData.length <= 1024 * 1024 ?
                [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil] : nil;
            if ([profilesData isKindOfClass:[NSDictionary class]]) {
                [self sendJSEvent:@"onProfilesLoaded" data:profilesData];
            } else [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Локальный файл профилей не прочитан; исходный файл сохранён"}];
        }
        return;
    }
    if ([action isEqualToString:@"exportProfilesToFile"]) {
        NSDictionary *data = dict[@"data"];
        if (![data isKindOfClass:[NSDictionary class]] || ![NSJSONSerialization isValidJSONObject:data]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSSavePanel *savePanel = [NSSavePanel savePanel];
            savePanel.title = @"Экспорт настроек Keyrox";
            savePanel.nameFieldStringValue = @"keyrox_profiles_backup.json";
            savePanel.allowedContentTypes = @[UTTypeJSON];
            [savePanel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
                if (result == NSModalResponseOK) {
                    NSURL *url = savePanel.URL;
                    if (url) {
                        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:data options:NSJSONWritingPrettyPrinted error:nil];
                        BOOL ok = jsonData && [jsonData writeToURL:url options:NSDataWritingAtomic error:nil];
                        [self sendJSEvent:@"onToastMessage" data:@{@"message": ok ? @"Локальные профили экспортированы" : @"Ошибка экспорта профилей"}];
                    }
                }
            }];
        });
        return;
    }
    if ([action isEqualToString:@"importProfilesFromFile"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSOpenPanel *openPanel = [NSOpenPanel openPanel];
            openPanel.title = @"Импорт настроек Keyrox";
            openPanel.allowedContentTypes = @[UTTypeJSON];
            openPanel.allowsMultipleSelection = NO;
            openPanel.canChooseDirectories = NO;
            openPanel.canChooseFiles = YES;
            [openPanel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
                if (result == NSModalResponseOK) {
                    NSURL *url = openPanel.URL;
                    if (url) {
                        NSNumber *fileSize = nil;
                        [url getResourceValue:&fileSize forKey:NSURLFileSizeKey error:nil];
                        NSData *jsonData = fileSize && fileSize.unsignedLongLongValue <= 1024 * 1024 ? [NSData dataWithContentsOfURL:url] : nil;
                        if (jsonData && jsonData.length <= 1024 * 1024) {
                            NSDictionary *profilesData = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
                            if ([profilesData isKindOfClass:[NSDictionary class]]) {
                                [self sendJSEvent:@"onProfilesLoaded" data:profilesData];
                            } else [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Некорректный файл профилей"}];
                        } else [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Не удалось прочитать файл профилей (лимит 1 МБ)"}];
                    }
                }
            }];
        });
        return;
    }
    if ([action isEqualToString:@"revealProfilesInFinder"]) {
        NSString *appSupport = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
        NSString *dir = [appSupport stringByAppendingPathComponent:@"Keyrox"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *filePath = [dir stringByAppendingPathComponent:@"profiles.json"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:filePath]) {
            [@"{}" writeToFile:filePath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        [[NSWorkspace sharedWorkspace] selectFile:filePath inFileViewerRootedAtPath:@""];
        return;
    }

    // All hardware actions dispatched to HID queue
    dispatch_async(_hidQueue, ^{
        keyrox_device_t *dev = [self ensureDevice];
        if (!dev) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendJSEvent:@"onDeviceStatus" data:@{@"connected": @NO}];
                if (dict[@"requestId"]) [self sendJSEvent:@"onHardwareResult" data:@{@"requestId": dict[@"requestId"], @"accepted": @NO}];
            });
            return;
        }

        int result = -1;
        if ([action isEqualToString:@"getStatus"]) {
            [self checkDeviceStatus];
            result = 0;
        }
        else if ([action isEqualToString:@"setMode"]) {
            int modeVal, dirVal;
            if (KRReadInteger(dict[@"mode"], 0, KEYROX_MODE_COUNT - 1, &modeVal) &&
                KROptionalInteger(dict, @"dir", 0, 3, 0, &dirVal))
                result = keyrox_set_mode(dev, (keyrox_mode_t)modeVal, (keyrox_direction_t)dirVal);
        }
        else if ([action isEqualToString:@"setDirection"]) {
            int direction;
            if (KRReadInteger(dict[@"dir"], 0, 3, &direction)) result = keyrox_set_direction(dev, (keyrox_direction_t)direction);
        }
        else if ([action isEqualToString:@"setBrightness"]) {
            int val;
            if (KRReadInteger(dict[@"value"], 0, 4, &val)) result = keyrox_set_brightness(dev, (uint8_t)val);
        }
        else if ([action isEqualToString:@"setSpeed"]) {
            int val;
            if (KRReadInteger(dict[@"value"], 0, 4, &val)) result = keyrox_set_speed(dev, (uint8_t)val);
        }
        else if ([action isEqualToString:@"applyLightingProfile"]) {
            int mode, bright, speed, dir, r, g, b, br, bg, bb;
            if (KRReadInteger(dict[@"mode"], 0, KEYROX_MODE_COUNT - 1, &mode) &&
                KRReadInteger(dict[@"brightness"], 0, 4, &bright) &&
                KRReadInteger(dict[@"speed"], 0, 4, &speed) &&
                KRReadInteger(dict[@"dir"], 0, 3, &dir) &&
                KRReadInteger(dict[@"r"], 0, 255, &r) && KRReadInteger(dict[@"g"], 0, 255, &g) &&
                KRReadInteger(dict[@"b"], 0, 255, &b) && KRReadInteger(dict[@"bg_r"], 0, 255, &br) &&
                KRReadInteger(dict[@"bg_g"], 0, 255, &bg) && KRReadInteger(dict[@"bg_b"], 0, 255, &bb)) {
                keyrox_rgb_t fg = {(uint8_t)r, (uint8_t)g, (uint8_t)b};
                keyrox_rgb_t back = {(uint8_t)br, (uint8_t)bg, (uint8_t)bb};
                result = keyrox_apply_lighting(dev, (keyrox_mode_t)mode, (uint8_t)bright, (uint8_t)speed, (keyrox_direction_t)dir, fg, back);
            }
        }
        else if ([action isEqualToString:@"setColor"]) {
            int r, g, b, mode, bg_r, bg_g, bg_b;
            if (KRReadInteger(dict[@"r"], 0, 255, &r) &&
                KRReadInteger(dict[@"g"], 0, 255, &g) &&
                KRReadInteger(dict[@"b"], 0, 255, &b) &&
                KROptionalInteger(dict, @"mode", -1, KEYROX_MODE_COUNT - 1, -1, &mode) &&
                KROptionalInteger(dict, @"bg_r", 0, 255, 0, &bg_r) &&
                KROptionalInteger(dict, @"bg_g", 0, 255, 0, &bg_g) &&
                KROptionalInteger(dict, @"bg_b", 0, 255, 0, &bg_b)) {
                if (mode >= 0)
                    result = keyrox_set_mode_colors(dev, (keyrox_mode_t)mode, (uint8_t)r, (uint8_t)g, (uint8_t)b, (uint8_t)bg_r, (uint8_t)bg_g, (uint8_t)bg_b);
                else result = keyrox_set_color(dev, (uint8_t)r, (uint8_t)g, (uint8_t)b);
            }
            if (result == 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Цвет применён"}];
                });
            }
        }
        else if ([action isEqualToString:@"setMatrix"]) {
            NSArray *matrix = dict[@"colors"];
            result = -1;
            if ([matrix isKindOfClass:[NSArray class]] && matrix.count == KEYROX_TKL_KEY_COUNT) {
                keyrox_color_t colors[KEYROX_TKL_KEY_COUNT];
                BOOL valid = YES;
                for (NSUInteger i = 0; i < matrix.count; i++) {
                    NSDictionary *color = matrix[i];
                    int r, g, b;
                    if (![color isKindOfClass:[NSDictionary class]] ||
                        !KRReadInteger(color[@"r"], 0, 255, &r) ||
                        !KRReadInteger(color[@"g"], 0, 255, &g) ||
                        !KRReadInteger(color[@"b"], 0, 255, &b)) { valid = NO; break; }
                    colors[i] = (keyrox_color_t){(uint8_t)r, (uint8_t)g, (uint8_t)b, 255};
                }
                if (valid) result = keyrox_stream_matrix(dev, colors, KEYROX_TKL_KEY_COUNT);
            }
        }
        else if ([action isEqualToString:@"setKeyRemap"]) {
            int keyIdx, targetCode;
            if (KRReadInteger(dict[@"keyIndex"], 0, KEYROX_TKL_KEY_COUNT - 1, &keyIdx) &&
                KRReadInteger(dict[@"targetCode"], 0, UINT16_MAX, &targetCode))
                result = keyrox_set_key_remap(dev, (uint8_t)keyIdx, (uint16_t)targetCode);
        }
        else if ([action isEqualToString:@"resetRemap"]) {
            result = keyrox_reset_remap(dev);
        }
        else if ([action isEqualToString:@"resetMacro"]) {
            result = keyrox_reset_macro(dev);
        }
        else if ([action isEqualToString:@"resetLed"]) {
            result = keyrox_set_mode(dev, KEYROX_MODE_WAVE, KEYROX_DIR_LEFT);
            if (result == 0) result = keyrox_set_brightness(dev, 4);
            if (result == 0) result = keyrox_set_speed(dev, 2);
            if (result == 0) result = keyrox_save_settings(dev);
        }
        else if ([action isEqualToString:@"resetLedCustom"] || [action isEqualToString:@"restoreDefaultModes"]) {
            result = keyrox_restore_default_modes(dev);
        }
        else if ([action isEqualToString:@"saveSettings"]) {
            result = keyrox_save_settings(dev);
            if (result == 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Команда сохранения во Flash отправлена"}];
                });
            }
        }
        else if ([action isEqualToString:@"turnOff"]) {
            result = keyrox_set_brightness(dev, 0);
        }
        else if ([action isEqualToString:@"turnOn"]) {
            result = keyrox_set_mode(dev, KEYROX_MODE_WAVE, KEYROX_DIR_LEFT);
            if (result == 0) result = keyrox_set_brightness(dev, 4);
        }
        else if ([action isEqualToString:@"restoreDefaults"]) {
            result = keyrox_restore_default_modes(dev);
            if (result == 0) result = keyrox_reset_remap(dev);
            if (result == 0) result = keyrox_reset_macro(dev);
            if (result == 0) result = keyrox_save_settings(dev);
        }

        if (dict[@"requestId"]) {
            BOOL accepted = result == 0;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendJSEvent:@"onHardwareResult" data:@{@"requestId": dict[@"requestId"], @"accepted": @(accepted)}];
            });
        } else if (result != 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sendJSEvent:@"onToastMessage" data:@{@"message": @"Клавиатура не подтвердила изменение; возможны частичные изменения"}];
            });
        }
        if (![action isEqualToString:@"getStatus"]) [self checkDeviceStatus];
    });
}

#pragma mark - Menu & App Actions

- (void)showAboutPanel:(id)sender {
    (void)sender;
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = NSTextAlignmentCenter;
    
    NSString *creditsText = @"Red Square Keyrox TKL Control for macOS\n\n"
                            @"Разработчик: keyrox-mac contributors\n"
                            @"Чистый реверс-инжиниринг USB HID протокола чипа ITE GK8911M.\n"
                            @"Открытый исходный код • MIT License (2026)\n\n"
                            @"GitHub: https://github.com/sl1mus/keyrox-mac";
    
    NSAttributedString *credits = [[NSAttributedString alloc] initWithString:creditsText
                                                                  attributes:@{
                                                                      NSFontAttributeName: [NSFont systemFontOfSize:11],
                                                                      NSParagraphStyleAttributeName: style,
                                                                      NSForegroundColorAttributeName: [NSColor labelColor]
                                                                  }];

    NSDictionary *options = @{
        NSAboutPanelOptionApplicationName: @"Red Square Keyrox TKL",
        NSAboutPanelOptionApplicationVersion: @"1.0.7",
        NSAboutPanelOptionVersion: @"v1.0.7 (macOS Universal)",
        @"Copyright": @"Copyright © 2026 keyrox-mac contributors. All rights reserved.",
        NSAboutPanelOptionCredits: credits
    };
    [NSApp orderFrontStandardAboutPanelWithOptions:options];
}

- (void)checkForUpdates:(id)sender {
    (void)sender;
    [self sendJSEvent:@"onToastMessage" data:@{@"message": @"🔍 Проверка обновлений на GitHub..."}];

    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/sl1mus/keyrox-mac/releases/latest"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"application/vnd.github.v3+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"Keyrox-macOS-App" forHTTPHeaderField:@"User-Agent"];
    [req setTimeoutInterval:6.0];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSHTTPURLResponse *httpResp = (NSHTTPURLResponse *)response;
            if (error || (httpResp && httpResp.statusCode == 404)) {
                NSAlert *alert = [[NSAlert alloc] init];
                alert.messageText = @"Проверка обновлений Keyrox";
                alert.informativeText = @"Установлена актуальная версия: v1.0.7 (macOS Universal ARM64/x86_64).\n\n"
                                         @"Репозиторий проекта: github.com/sl1mus/keyrox-mac\n"
                                         @"Вы можете открыть страницу релизов на GitHub для просмотра истории и новостей.";
                [alert addButtonWithTitle:@"Открыть GitHub Релизы"];
                [alert addButtonWithTitle:@"Закрыть"];
                if ([alert runModal] == NSAlertFirstButtonReturn) {
                    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://github.com/sl1mus/keyrox-mac/releases"]];
                }
                return;
            }

            if (httpResp && httpResp.statusCode == 200 && data) {
                NSError *jsonErr = nil;
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
                NSString *latestTag = json[@"tag_name"] ?: @"";
                NSString *htmlUrl = json[@"html_url"] ?: @"https://github.com/sl1mus/keyrox-mac/releases";
                NSString *releaseName = json[@"name"] ?: latestTag;

                NSString *currentVer = @"v1.0.7";
                if ([latestTag length] > 0 && ![latestTag isEqualToString:currentVer]) {
                    NSAlert *alert = [[NSAlert alloc] init];
                    alert.messageText = [NSString stringWithFormat:@"Доступно обновление: %@", latestTag];
                    alert.informativeText = [NSString stringWithFormat:@"Вышла новая версия Keyrox (%@).\nУстановленная версия: %@.\n\nХотите перейти на GitHub для загрузки?", releaseName, currentVer];
                    [alert addButtonWithTitle:@"Скачать обновление"];
                    [alert addButtonWithTitle:@"Позже"];
                    if ([alert runModal] == NSAlertFirstButtonReturn) {
                        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:htmlUrl]];
                    }
                } else {
                    NSAlert *alert = [[NSAlert alloc] init];
                    alert.messageText = @"У вас актуальная версия";
                    alert.informativeText = [NSString stringWithFormat:@"Keyrox %@ — установлена самая последняя версия приложения.", currentVer];
                    [alert addButtonWithTitle:@"Отлично"];
                    [alert runModal];
                }
            } else {
                NSAlert *alert = [[NSAlert alloc] init];
                alert.messageText = @"Keyrox Control v1.0.7";
                alert.informativeText = @"Не удалось связаться с сервером обновлений. Проверьте подключение к сети.";
                [alert addButtonWithTitle:@"ОК"];
                [alert runModal];
            }
        });
    }];
    [task resume];
}

- (void)openSettingsTab:(id)sender {
    (void)sender;
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.webView evaluateJavaScript:@"document.querySelector('.tab-btn[data-tab=\"settings\"]')?.click();" completionHandler:nil];
}

- (void)menuReadSettings:(id)sender {
    (void)sender;
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.webView evaluateJavaScript:@"document.getElementById('btn-load-current-profile')?.click();" completionHandler:nil];
}

- (void)menuSaveProfile:(id)sender {
    (void)sender;
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.webView evaluateJavaScript:@"document.getElementById('btn-save-current-profile')?.click();" completionHandler:nil];
}

- (void)menuReviveUSB:(id)sender {
    (void)sender;
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.webView evaluateJavaScript:@"document.getElementById('btn-status-revive')?.click();" completionHandler:nil];
}

- (void)openGitHubPage:(id)sender {
    (void)sender;
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://github.com/sl1mus/keyrox-mac"]];
}

- (void)openGitHubIssues:(id)sender {
    (void)sender;
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://github.com/sl1mus/keyrox-mac/issues"]];
}

#pragma mark - Automatic Wake Watchdog & Daemon Manager

- (void)setupWakeWatchdog {
    NSNotificationCenter *wsCenter = [[NSWorkspace sharedWorkspace] notificationCenter];

    [wsCenter addObserverForName:NSWorkspaceScreensDidWakeNotification
                          object:nil
                           queue:[NSOperationQueue mainQueue]
                      usingBlock:^(NSNotification *note) {
        (void)note;
        NSLog(@"[Keyrox Watchdog] Display woke up (NSWorkspaceScreensDidWakeNotification)!");
        [self reviveDeviceOnWake:YES];
    }];

    [wsCenter addObserverForName:NSWorkspaceDidWakeNotification
                          object:nil
                           queue:[NSOperationQueue mainQueue]
                      usingBlock:^(NSNotification *note) {
        (void)note;
        NSLog(@"[Keyrox Watchdog] System woke up (NSWorkspaceDidWakeNotification)!");
        [self reviveDeviceOnWake:YES];
    }];
}

- (void)reviveDeviceOnWake:(BOOL)automatic {
    dispatch_async(_hidQueue, ^{
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (automatic && self->_lastWakeReset > 0 && now - self->_lastWakeReset < 5) return;
        self->_lastWakeReset = now;
        keyrox_close(self->_dev);
        self->_dev = NULL;

        int result = automatic ? keyrox_revive_if_unhealthy() : keyrox_revive();
        [self checkDeviceStatus];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *message = result == 0 ? (automatic ? @"Клавиатура отвечает" : @"Клавиатура отвечает после USB-сброса") :
                @"Восстановление не подтверждено; устройство или транспорт недоступны";
            [self sendJSEvent:@"onToastMessage" data:@{@"message": message}];
        });
    });
}

- (void)checkWatchdogStatus {
    dispatch_async(_serviceQueue, ^{
        NSDictionary *status = keyrox_service_status();
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sendJSEvent:@"onWatchdogStatus" data:status];
        });
    });
}

- (void)installWatchdogDaemon {
    dispatch_async(_serviceQueue, ^{
        NSString *binary = [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"Contents/MacOS/keyrox-watchdog"];
        int result = keyrox_service_install(binary.fileSystemRepresentation);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sendJSEvent:@"onToastMessage" data:@{@"message": result == 0 ?
                @"Watchdog зарегистрирован; проверяем состояние службы" :
                @"Установка не подтверждена; проверьте состояние службы"}];
            [self checkWatchdogStatus];
        });
    });
}

- (void)uninstallWatchdogDaemon {
    dispatch_async(_serviceQueue, ^{
        int result = keyrox_service_uninstall();
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sendJSEvent:@"onToastMessage" data:@{@"message": result == 0 ?
                @"Watchdog удалён из автозагрузки" : @"Удаление не подтверждено; проверьте состояние службы"}];
            [self checkWatchdogStatus];
        });
    });
}

@end
