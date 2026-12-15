#ifndef KEYROX_TRANSPORT_INTERNAL_H
#define KEYROX_TRANSPORT_INTERNAL_H
/* Internal interface: caller owns the transport lock for the entire recovery.
 * Never call public locking HID operations while this lock is held. */
int keyrox_transport_acquire(void);
void keyrox_transport_release(int token);
#include <stdint.h>
int keyrox_probe_locked(uint64_t expected_usb_id);
#endif
