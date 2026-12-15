/* Exercise the actual high-level implementation with an instrumented transport.
 * No USB calls, preference writes, or hardware are needed by these cases. */
#define KEYROX_TEST_TRANSPORT 1
#include "../keyrox_hid.c"
#include <assert.h>

/* The transport mock never enumerates real USB devices. */
int keyrox_usb_target_status(uint64_t *id) { if (id) *id = 0; return KR_TARGET_UNKNOWN; }

static int held, acquired, released, calls, fail_at, deny_lock, corrupt_readback;
static uint8_t active_effect, parameters[9];
static keyrox_device_t fake_device;
static CFMutableDictionaryRef preferences;
static bool boot_available = true;
static char boot_variant = '1';
static int matrix_writes;
static int fail_preference_write;
static bool backlight_boot_id(char out[KR_BOOT_ID_LENGTH + 1]) {
    if (!boot_available) return false;
    memcpy(out, "12345678-1234-1234-1234-123456789abc", KR_BOOT_ID_LENGTH + 1);
    out[0] = boot_variant;
    return true;
}
static int save_backlight_data(CFStringRef key, CFDataRef data) {
    assert(held && preferences);
    if (fail_preference_write) return -1;
    if (data) CFDictionarySetValue(preferences, key, data);
    else CFDictionaryRemoveValue(preferences, key);
    return 0;
}
static CFDataRef copy_backlight_data(CFStringRef key) {
    assert(held && preferences);
    CFDataRef value = (CFDataRef)CFDictionaryGetValue(preferences, key);
    return value ? (CFDataRef)CFRetain(value) : NULL;
}
static void reset_counts(void) {
    assert(!held);
    acquired = released = calls = fail_at = deny_lock = corrupt_readback = matrix_writes = fail_preference_write = 0;
}
static void reset_mock(void) {
    reset_counts();
    if (preferences) CFDictionaryRemoveAllValues(preferences);
    fake_device.usb_registry_id = 123;
    boot_available = true; boot_variant = '1';
    active_effect = 0;
    const uint8_t initial[9] = {127, 255, 0x32, 1, 2, 3, 4, 5, 6};
    memcpy(parameters, initial, sizeof(parameters));
}
static int lock_transport(void) {
    assert(!held);
    if (deny_lock) return -1;
    held = 1; ++acquired; return 42;
}
static void unlock_transport(int fd) {
    assert(fd == 42 && held);
    held = 0; ++released;
}
static int send_packet_unlocked(keyrox_device_t *dev, const keyrox_packet_t *pkt) {
    assert(held && dev == &fake_device);
    if (++calls == fail_at) return -1;
    if (pkt->cmd == KEYROX_CMD_EFFECT) active_effect = pkt->data[0];
    else if (pkt->cmd == KEYROX_CMD_CUSTOM_LED) {
        assert(pkt->len == sizeof(parameters));
        memcpy(parameters, pkt->data, sizeof(parameters));
    } else if (pkt->cmd == KEYROX_CMD_REMAP && pkt->len == KEYROX_MATRIX_FRAME_LENGTH) ++matrix_writes;
    return 0;
}
static int read_packet_unlocked(keyrox_device_t *dev, uint8_t cmd, uint8_t subcmd,
                                uint32_t offset, void *out_buf, uint16_t req_len) {
    (void)subcmd; (void)offset;
    assert(held && dev == &fake_device);
    if (++calls == fail_at) return -1;
    if (cmd == KEYROX_CMD_EFFECT) {
        assert(req_len == 1); *(uint8_t *)out_buf = active_effect;
    } else {
        assert(cmd == KEYROX_CMD_CUSTOM_LED && req_len == sizeof(parameters));
        memcpy(out_buf, parameters, req_len);
        if (corrupt_readback && calls >= 4) ((uint8_t *)out_buf)[0] ^= 1;
    }
    return 0;
}
static void balanced(void) { assert(!held && acquired == 1 && released == 1); }
int main(void) {
    preferences = CFDictionaryCreateMutable(kCFAllocatorDefault, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    assert(preferences);
    fake_device.device = (IOHIDDeviceRef)&fake_device; /* Never dereferenced by mocked transport. */
    reset_mock();
    assert(keyrox_set_brightness(&fake_device, 2) == 0);
    assert(calls == 4 && parameters[0] == 64 && parameters[2] == 0x32);
    balanced();
    for (int step = 1; step <= 4; ++step) {
        reset_mock(); fail_at = step;
        assert(keyrox_set_brightness(&fake_device, 2) != 0 && calls == step);
        balanced();
    }
    reset_mock(); corrupt_readback = 1;
    assert(keyrox_set_brightness(&fake_device, 2) != 0);
    balanced();
    reset_mock(); deny_lock = 1;
    assert(keyrox_set_brightness(&fake_device, 2) != 0 && calls == 0 && !held);
    reset_mock();
    assert(keyrox_set_speed(&fake_device, 4) == 0 && parameters[2] == 0x34);
    balanced();
    reset_mock();
    assert(keyrox_set_direction(&fake_device, KEYROX_DIR_RIGHT) == 0 && parameters[2] == 0x02);
    balanced();
    reset_mock();
    assert(keyrox_set_mode(&fake_device, KEYROX_MODE_CONST, KEYROX_DIR_LEFT) == 0 && active_effect == 1);
    balanced();
    reset_mock();
    assert(keyrox_set_color(&fake_device, 9, 8, 7) == 0);
    assert(active_effect == 1 && parameters[0] == 127 && parameters[3] == 9);
    balanced();
    reset_mock();
    assert(keyrox_set_key_color(&fake_device, 0, 1, 2, 3) != 0);
    assert(keyrox_set_key_remap(&fake_device, KEYROX_TKL_KEY_COUNT, 0) != 0 && calls == 0);
    reset_mock();
    assert(keyrox_get_status(&fake_device, NULL, NULL, NULL, NULL, NULL, 0) == 0);
    balanced();
    puts("PASS: HID transaction ownership, failures, readback and input bounds");
    for (uint8_t effect = 0; effect < 4; ++effect) {
        reset_mock(); active_effect = effect;
        uint8_t profile = 0;
        assert(keyrox_get_status(&fake_device, NULL, NULL, NULL, &profile, NULL, 0) == 0);
        assert(profile == KEYROX_NO_PRESET && active_effect == effect);
        balanced();
    }
    reset_mock();
    assert(keyrox_set_profile(&fake_device, 2) != 0 && calls == 0 && acquired == 0);
    keyrox_rgb_t fg = {9,8,7}, bg = {6,5,4};
    assert(keyrox_apply_lighting(&fake_device, KEYROX_MODE_CUSTOM, 4, 2, KEYROX_DIR_LEFT, fg, bg) != 0 && calls == 0);
    assert(keyrox_apply_lighting(&fake_device, KEYROX_MODE_RAIN, 4, 2, KEYROX_DIR_LEFT, fg, bg) != 0 && calls == 0);
    assert(keyrox_apply_lighting(&fake_device, KEYROX_MODE_WAVE, 2, 4, KEYROX_DIR_RIGHT, fg, bg) == 0);
    assert(active_effect == 0 && parameters[0] == 64 && parameters[2] == 4);
    int total = calls;
    balanced();
    for (int step=1; step<=total; ++step) {
        reset_mock(); fail_at=step;
        assert(keyrox_apply_lighting(&fake_device, KEYROX_MODE_WAVE, 2, 4, KEYROX_DIR_RIGHT, fg, bg) != 0);
        assert(calls==step); balanced();
    }
    puts("PASS: effect/profile separation, no legacy profile writes, lighting transaction and failure propagation");
    reset_mock(); fail_at = 3;
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0);
    assert(parameters[0] == 127 && CFDictionaryGetCount(preferences) == 1);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0);
    assert(calls == 4 && parameters[0] == 32);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0 && calls == 2);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0);
    assert(parameters[0] == 127 && CFDictionaryGetCount(preferences) == 0);
    balanced();
    reset_mock(); corrupt_readback = 1;
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && parameters[0] == 32);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0 && calls == 2);
    balanced();
    reset_counts();
    parameters[0] = 96;
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0 && parameters[0] == 96);
    assert(CFDictionaryGetCount(preferences) == 0);
    balanced();
    reset_mock(); parameters[0] = 0;
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0 && parameters[0] == 0);
    assert(CFDictionaryGetCount(preferences) == 0);
    balanced();
    puts("PASS: dimming retry after failed write/readback, restore, user change and already-off state");
    /* Actual production functions with mock transport and preferences. */
    reset_mock();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0 && parameters[0] == 32);
    balanced();
    reset_counts(); fake_device.usb_registry_id = 456;
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0 && parameters[0] == 32 && calls == 1);
    balanced();
    reset_mock();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0);
    balanced();
    reset_counts(); boot_variant = '2';
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0 && parameters[0] == 32 && calls == 1);
    balanced();
    reset_mock(); boot_available = false;
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && calls == 0);
    balanced();
    reset_mock(); fake_device.usb_registry_id = 0;
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && calls == 0);
    balanced();
    reset_mock(); boot_variant = 'z';
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && calls == 0);
    balanced();
    reset_mock();
    uint8_t legacy[1 + MODE_PARAM_SIZE] = {0,127};
    CFDataRef raw = CFDataCreate(kCFAllocatorDefault, legacy, sizeof(legacy));
    CFDictionarySetValue(preferences, CFSTR("DisplaySleepState"), raw);
    CFDictionarySetValue(preferences, CFSTR("DisplaySleepStateV2"), raw);
    CFRelease(raw);
    parameters[0] = 32;
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0 && calls == 1 && parameters[0] == 32);
    balanced();
    keyrox_color_t colors[KEYROX_TKL_KEY_COUNT] = {{0}};
    colors[0] = (keyrox_color_t){1,2,3,127};
    reset_mock();
    assert(keyrox_stream_matrix(&fake_device, colors, KEYROX_TKL_KEY_COUNT) == 0 && matrix_writes == 1);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, true) == 0 && matrix_writes == 1);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, false) == 0 && matrix_writes == 1);
    balanced();
    reset_counts(); fake_device.usb_registry_id = 456;
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && matrix_writes == 0);
    balanced();
    reset_counts(); fake_device.usb_registry_id = 123; boot_variant = '2';
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && matrix_writes == 0);
    balanced();
    reset_counts(); boot_variant = '1'; fail_at = 1;
    assert(keyrox_stream_matrix(&fake_device, colors, KEYROX_TKL_KEY_COUNT) != 0 && matrix_writes == 0);
    balanced();
    reset_counts();
    assert(keyrox_sync_display_brightness(&fake_device, true) != 0 && matrix_writes == 0);
    balanced();
    reset_counts(); fail_preference_write = 1;
    assert(keyrox_stream_matrix(&fake_device, colors, KEYROX_TKL_KEY_COUNT) != 0 && calls == 0);
    balanced();
    CFRelease(preferences);
    puts("PASS: connection/boot-scoped brightness and matrix, legacy isolation, invalid identity and failed matrix invalidation");
    return 0;
}
