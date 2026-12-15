#ifndef KEYROX_RESET_H
#define KEYROX_RESET_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

bool keyrox_usb_is_present(void);

/* Reset, fall back to USB re-enumeration, and wait for HID under the common
 * transport lock. -4: no HID response; -5: transport unavailable/busy. */
int keyrox_revive(void);
/* Automatic recovery: recheck HID under the same lock and skip reset if healthy. */
int keyrox_revive_if_unhealthy(void);

#ifdef __cplusplus
}
#endif

#endif /* KEYROX_RESET_H */
