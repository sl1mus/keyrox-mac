#ifndef KEYROX_BOOT_SESSION_H
#define KEYROX_BOOT_SESSION_H
#include <stdbool.h>
#include <stddef.h>
#include <sys/sysctl.h>

enum { KR_BOOT_ID_LENGTH = 36 };

static inline bool keyrox_valid_boot_id(const char boot[KR_BOOT_ID_LENGTH + 1]) {
    if (!boot || boot[KR_BOOT_ID_LENGTH] != 0) return false;
    bool nonzero = false;
    for (unsigned i = 0; i < KR_BOOT_ID_LENGTH; ++i) {
        char c = boot[i];
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (c != '-') return false;
        } else {
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
                  (c >= 'A' && c <= 'F'))) return false;
            if (c != '0') nonzero = true;
        }
    }
    return nonzero;
}
/* Returns false rather than inventing an identity on an unsupported host. */
static inline bool keyrox_read_boot_id(char out[KR_BOOT_ID_LENGTH + 1]) {
    size_t n = KR_BOOT_ID_LENGTH + 1;
    return out && sysctlbyname("kern.bootsessionuuid", out, &n, NULL, 0) == 0 &&
           n == KR_BOOT_ID_LENGTH + 1 && keyrox_valid_boot_id(out);
}
#endif
