#ifndef KEYROX_RECOVERY_H
#define KEYROX_RECOVERY_H
#include <stdbool.h>

enum { KEYROX_RECOVERY_BUSY = -5, KEYROX_RECOVERY_TARGET_CHANGED = -6 };
typedef struct {
    int (*acquire)(void);
    void (*release)(int);
    int (*prepare)(void *);
    int (*probe)(void *);
    int (*reset)(void *);
    int (*wait_for_hid)(void *);
    int (*reenumerate)(void *);
} keyrox_recovery_ops;

/* Pin target under the transport lock. Never fall back to another device. */
static inline int keyrox_run_recovery(const keyrox_recovery_ops *ops, bool automatic, void *ctx) {
    int token = ops->acquire();
    if (token < 0) return KEYROX_RECOVERY_BUSY;
    int result = ops->prepare(ctx);
    if (result != 0) goto done;
    if (automatic) {
        result = ops->probe(ctx);
        if (result == 0 || result == KEYROX_RECOVERY_TARGET_CHANGED) goto done;
    }
    result = ops->reset(ctx);
    if (result == -1 || result == KEYROX_RECOVERY_TARGET_CHANGED) goto done;
    if (result == 0) {
        result = ops->wait_for_hid(ctx);
        if (result == 0 || result == KEYROX_RECOVERY_TARGET_CHANGED) goto done;
    }
    result = ops->reenumerate(ctx);
    if (result == 0) result = ops->wait_for_hid(ctx);
done:
    ops->release(token);
    return result;
}
#endif
