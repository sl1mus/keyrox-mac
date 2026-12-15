#import "../gui/src/KeyroxLifecycle.h"
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

static void wait_sem(dispatch_semaphore_t sem) {
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC))) abort();
}
static void wait_main(BOOL (^condition)(void)) {
    NSTimeInterval end = NSProcessInfo.processInfo.systemUptime + 5;
    while (!condition() && NSProcessInfo.processInfo.systemUptime < end)
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
    assert(condition());
}
typedef struct { atomic_int hidFinished, serviceFinished, closeCount, queuedRan; } Counters;
int main(void) {
    @autoreleasepool {
        for (int cycle=0; cycle<100; ++cycle) @autoreleasepool {
            KRLifecycle *life=[KRLifecycle new];
            dispatch_semaphore_t hidStarted=dispatch_semaphore_create(0);
            dispatch_semaphore_t serviceStarted=dispatch_semaphore_create(0);
            dispatch_semaphore_t hidRelease=dispatch_semaphore_create(0);
            dispatch_semaphore_t serviceRelease=dispatch_semaphore_create(0);
            dispatch_semaphore_t hidClosed=dispatch_semaphore_create(0);
            Counters counters={0}; Counters *c=&counters;
            __block BOOL done=NO;
            int *device=malloc(sizeof(*device)); assert(device); *device=42;
            assert([life submitHID:^{
                dispatch_semaphore_signal(hidStarted);
                wait_sem(hidRelease);
                assert(*device==42);
                atomic_store(&c->hidFinished,1);
                assert(![life submitHID:^{ abort(); }]);
            }]);
            assert([life submitService:^{
                dispatch_semaphore_signal(serviceStarted);
                wait_sem(serviceRelease);
                atomic_store(&c->serviceFinished,1);
            }]);
            wait_sem(hidStarted); wait_sem(serviceStarted);
            for(int j=0;j<20;j++) {
                assert([life submitHID:^{ atomic_fetch_add(&c->queuedRan,1); }]);
                assert([life submitService:^{ atomic_fetch_add(&c->queuedRan,1); }]);
            }
            assert([life beginShutdownWithHIDCleanup:^{
                assert(atomic_load(&c->hidFinished)==1);
                assert(atomic_fetch_add(&c->closeCount,1)==0);
                free(device);
                dispatch_semaphore_signal(hidClosed);
            } completion:^{
                assert([NSThread isMainThread]);
                assert(atomic_load(&c->serviceFinished)==1);
                assert(atomic_load(&c->closeCount)==1);
                assert(atomic_load(&c->queuedRan)==0);
                assert(!done); done=YES;
            }]);
            assert(life.isClosing);
            assert(![life submitHID:^{ abort(); }]);
            assert(![life submitService:^{ abort(); }]);
            assert(![life beginShutdownWithHIDCleanup:^{ abort(); } completion:^{ abort(); }]);
            __block BOOL mainResponsive=NO;
            dispatch_async(dispatch_get_main_queue(), ^{ mainResponsive=YES; });
            wait_main(^BOOL{ return mainResponsive; });
            assert(!done && atomic_load(&c->closeCount)==0);
            dispatch_semaphore_signal(hidRelease);
            wait_sem(hidClosed);
            assert(!done);
            dispatch_semaphore_signal(serviceRelease);
            wait_main(^BOOL{ return done; });
        }
        KRLifecycle *idle=[KRLifecycle new];
        __block BOOL done=NO;
        assert([idle beginShutdownWithHIDCleanup:^{} completion:^{done=YES;}]);
        wait_main(^BOOL{ return done; });
        puts("PASS: lifecycle 100 active shutdown cycles; 4000 queued operations skipped; close once; service drains; main responsive; idle shutdown");
    }
    return 0;
}
