#ifndef KEYROX_LIFECYCLE_H
#define KEYROX_LIFECYCLE_H
#import <Foundation/Foundation.h>

@interface KRLifecycle : NSObject
@property(nonatomic, readonly, getter=isClosing) BOOL closing;
- (BOOL)submitHID:(dispatch_block_t)work;
- (BOOL)submitService:(dispatch_block_t)work;
- (BOOL)beginShutdownWithHIDCleanup:(dispatch_block_t)cleanup completion:(dispatch_block_t)completion;
@end

@implementation KRLifecycle {
    dispatch_queue_t _hid;
    dispatch_queue_t _service;
    dispatch_group_t _group;
    BOOL _closing;
}
- (instancetype)init {
    if ((self = [super init])) {
        _hid = dispatch_queue_create("org.redsquare.keyrox.hid", DISPATCH_QUEUE_SERIAL);
        _service = dispatch_queue_create("org.redsquare.keyrox.service", DISPATCH_QUEUE_SERIAL);
        _group = dispatch_group_create();
    }
    return self;
}
- (BOOL)isClosing {
    @synchronized(self) { return _closing; }
}
- (BOOL)submit:(dispatch_block_t)work queue:(dispatch_queue_t)queue {
    if (!work) return NO;
    @synchronized(self) {
        if (_closing) return NO;
        dispatch_group_async(_group, queue, ^{
            @autoreleasepool {
                // Admitted work finishes; queued work is skipped after shutdown.
                if (!self.isClosing) work();
            }
        });
        return YES;
    }
}
- (BOOL)submitHID:(dispatch_block_t)work { return [self submit:work queue:_hid]; }
- (BOOL)submitService:(dispatch_block_t)work { return [self submit:work queue:_service]; }
- (BOOL)beginShutdownWithHIDCleanup:(dispatch_block_t)cleanup completion:(dispatch_block_t)completion {
    if (!cleanup || !completion) return NO;
    @synchronized(self) {
        if (_closing) return NO;
        _closing = YES;
        // Only the owning serial queue may dispose of the device.
        dispatch_group_async(_group, _hid, ^{ @autoreleasepool { cleanup(); } });
        dispatch_group_notify(_group, dispatch_get_main_queue(), completion);
        return YES;
    }
}
@end
#endif
