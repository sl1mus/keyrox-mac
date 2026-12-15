#define main keyrox_watchdog_main
#define keyrox_usb_target_status forbidden_parent_usb_lookup
#include "../daemon/keyrox-watchdog.m"
#undef keyrox_usb_target_status
#undef main
#include <stdlib.h>

int forbidden_parent_usb_lookup(uint64_t *id) {
    (void)id;
    fputs("FAIL: watchdog parent called the blocking USB registry lookup\n", stderr);
    exit(90);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) {
            if (strcmp(argv[1], "--probe") == 0) {
                const char *scenario = getenv("KEYROX_TEST_SCENARIO");
                if (scenario && strcmp(scenario, "hang") == 0) {
                    sleep(5);
                    return 1;
                }
                if (scenario && strcmp(scenario, "absent") == 0) return 2;
                if (scenario && strcmp(scenario, "ambiguous") == 0) return 3;
                if (scenario && strcmp(scenario, "unknown") == 0) return 4;
                if (scenario && strcmp(scenario, "failure") == 0) return 1;
            }
            return 0;
        }
        setenv("KEYROX_TEST_SCENARIO","hang",1);
        NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
        if (runWorker(@"--probe",0.15) != -1 || NSProcessInfo.processInfo.systemUptime-started>2) return 1;
        puts("PASS: stuck USB worker is terminated within its deadline");

        setenv("KEYROX_TEST_SCENARIO","absent",1);
        checkKeyboardHealth();
        if (gKeyboardConnected) return 2;
        setenv("KEYROX_TEST_SCENARIO","healthy",1);
        checkKeyboardHealth();
        if (!gKeyboardConnected) return 3;
        puts("PASS: absence and reconnection are recognized");
        for (int i = 0; i < 4; ++i) {
            setenv("KEYROX_TEST_SCENARIO","ambiguous",1);
            checkKeyboardHealth();
            if (gKeyboardConnected) return 14;
            setenv("KEYROX_TEST_SCENARIO","unknown",1);
            checkKeyboardHealth();
            if (gKeyboardConnected) return 15;
        }
        puts("PASS: ambiguous or unknown target never arms automatic recovery");

        setenv("KEYROX_TEST_SCENARIO","failure",1);
        checkKeyboardHealth();
        if (gKeyboardConnected) return 4;
        checkKeyboardHealth();
        if (gKeyboardConnected) return 5;
        checkKeyboardHealth();
        if (!gKeyboardConnected) return 6;
        puts("PASS: recovery starts after three HID failures");

        gBrightnessSynchronized = YES;
        displaySleepChanged(YES);
        syncDisplayBrightness();
        if (gBrightnessSynchronized) return 7;
        displaySleepChanged(NO);
        syncDisplayBrightness();
        if (gBrightnessSynchronized) return 8;
        usleep(1100000);
        syncDisplayBrightness();
        if (!gBrightnessSynchronized || gDisplayIsSleeping) return 9;
        puts("PASS: rapid screen transitions settle before brightness is applied");

        /* Exercise actual scheduling, not a separate simulation. The child blocks for
         * five seconds, but scheduling must return without waiting for it. */
        gWorkQueue = dispatch_queue_create("io.github.sl1mus.keyrox.watchdog.test", DISPATCH_QUEUE_SERIAL);
        setenv("KEYROX_TEST_SCENARIO", "hang", 1);
        started = NSProcessInfo.processInfo.systemUptime;
        requestHealthCheck();
        if (!gHealthPending || NSProcessInfo.processInfo.systemUptime - started > 0.5) return 10;
        for (int i = 0; i < 50; ++i) requestHealthCheck();
        if (!gHealthAgain) return 11;
        __block BOOL mainResponsive = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ mainResponsive = YES; });
        NSTimeInterval limit = NSProcessInfo.processInfo.systemUptime + 1;
        while (!mainResponsive && NSProcessInfo.processInfo.systemUptime < limit)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
        if (!mainResponsive) return 12;
        /* Stop scheduling further work while the first child completes. */
        gStopping = YES;
        limit = NSProcessInfo.processInfo.systemUptime + 6;
        while (gHealthPending && NSProcessInfo.processInfo.systemUptime < limit)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
        if (gHealthPending || gHealthAgain) return 13;
        puts("PASS: stalled worker does not block main queue; repeated requests coalesce");
        return 0;
    }
}