#ifndef KEYROX_RECOVERY_H
#define KEYROX_RECOVERY_H
#include <stdbool.h>

enum { KEYROX_RECOVERY_BUSY = -5 };
typedef struct {
    int (*acquire)(void);
    void (*release)(int);
    int (*probe)(void);
    int (*reset)(void);
    int (*wait_for_hid)(void);
    int (*reenumerate)(void);
} keyrox_recovery_ops;

/* This is the production decision path. The probe/reset/wait sequence must
 * be indivisible across cooperating processes. A busy transport is not
 * evidence of a failed device. */
static inline int keyrox_run_recovery(const keyrox_recovery_ops *ops, bool automatic) {
    int token = ops->acquire();
    if (token < 0) return KEYROX_RECOVERY_BUSY;
    int result = 0;
    if (automatic && ops->probe() == 0) goto done;
    result = ops->reset();
    if (result == -1) goto done;
    if (result == 0 && ops->wait_for_hid() == 0) goto done;
    result = ops->reenumerate();
    if (result == 0) result = ops->wait_for_hid();
done:
    ops->release(token);
    return result;
}
#endif
