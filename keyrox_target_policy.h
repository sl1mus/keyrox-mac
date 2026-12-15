#ifndef KEYROX_TARGET_POLICY_H
#define KEYROX_TARGET_POLICY_H
#include <stdbool.h>
#include <stdint.h>
/* Distinguish no device, multiple devices and enumeration failure. */
enum { KR_TARGET_OK = 0, KR_TARGET_ABSENT = 2, KR_TARGET_AMBIGUOUS = 3, KR_TARGET_UNKNOWN = 4 };
static inline int keyrox_target_count(unsigned count, bool enumeration_valid) {
    if (!enumeration_valid) return KR_TARGET_UNKNOWN;
    return count == 0 ? KR_TARGET_ABSENT : count == 1 ? KR_TARGET_OK : KR_TARGET_AMBIGUOUS;
}
static inline bool keyrox_target_matches(int status, uint64_t expected, uint64_t actual) {
    return status == KR_TARGET_OK && expected != 0 && expected == actual;
}
#endif
