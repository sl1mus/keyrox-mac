/* Exercise the actual high-level implementation with an instrumented transport.
 * No USB calls, preference writes, or hardware are needed by these cases. */
#define KEYROX_TEST_TRANSPORT 1
#include "../keyrox_hid.c"
#include <assert.h>

static int held, acquired, released, calls, fail_at, deny_lock, corrupt_readback;
static uint8_t active_effect, parameters[9];
static int fail_preference, matrix_writes;
static keyrox_packet_t last_matrix;
static uint64_t lock_total, unlock_total, transport_total;
static keyrox_device_t fake_device;
static CFMutableDictionaryRef preferences;
static int save_backlight_data(CFStringRef key, CFDataRef data) {
    assert(held && preferences);
    if (fail_preference) return -1;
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
    acquired = released = calls = fail_at = deny_lock = corrupt_readback = 0;
    fail_preference = matrix_writes = 0;
}
static void reset_mock(void) {
    reset_counts();
    if (preferences) CFDictionaryRemoveAllValues(preferences);
    active_effect = 0;
    const uint8_t initial[9] = {127, 255, 0x32, 1, 2, 3, 4, 5, 6};
    memcpy(parameters, initial, sizeof(parameters));
}
static int lock_transport(void) {
    assert(!held);
    if (deny_lock) return -1;
    held = 1; ++acquired; ++lock_total; return 42;
}
static void unlock_transport(int fd) {
    assert(fd == 42 && held);
    held = 0; ++released; ++unlock_total;
}
static int send_packet_unlocked(keyrox_device_t *dev, const keyrox_packet_t *pkt) {
    assert(held && dev == &fake_device);
    ++transport_total;
    if (++calls == fail_at) return -1;
    if (pkt->cmd == KEYROX_CMD_EFFECT) active_effect = pkt->data[0];
    else if (pkt->cmd == KEYROX_CMD_CUSTOM_LED) {
        assert(pkt->len == sizeof(parameters));
        memcpy(parameters, pkt->data, sizeof(parameters));
    } else if (pkt->cmd == KEYROX_CMD_REMAP && pkt->len == KEYROX_MATRIX_FRAME_LENGTH) {
        last_matrix = *pkt;
        ++matrix_writes;
    }
    return 0;
}
static int read_packet_unlocked(keyrox_device_t *dev, uint8_t cmd, uint8_t subcmd,
                                uint32_t offset, void *out_buf, uint16_t req_len) {
    (void)subcmd; (void)offset;
    assert(held && dev == &fake_device);
    ++transport_total;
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
/* Deterministic stateful stress, not real USB or real flock concurrency. */
static uint32_t rng = 0x4b525831u;
static uint32_t next_random(void) {
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return rng;
}
static void stress(void) {
    static const uint8_t levels[] = {0,32,64,96,127};
    uint64_t lock_start = lock_total, unlock_start = unlock_total, transport_start = transport_total;
    unsigned successful=0, injected=0, denied=0, cycles=0;
    reset_mock();
    for (unsigned i=0;i<20000;i++) {
        unsigned op=next_random()%4, value=next_random()%5;
        uint8_t before[sizeof(parameters)];
        memcpy(before,parameters,sizeof(before));
        reset_counts();
        unsigned scenario=next_random()%5;
        if (scenario==0) { fail_at=(int)(next_random()%4)+1; ++injected; }
        else if (scenario==1) { deny_lock=1; ++denied; }
        int rc;
        if(op==0) rc=keyrox_set_brightness(&fake_device,(uint8_t)value);
        else if(op==1) rc=keyrox_set_speed(&fake_device,(uint8_t)value);
        else if(op==2) rc=keyrox_set_direction(&fake_device,(keyrox_direction_t)(value%4));
        else rc=keyrox_set_brightness(&fake_device,(uint8_t)value);
        if(deny_lock) { assert(rc!=0 && calls==0 && acquired==0 && released==0); }
        else {
            balanced();
            if(fail_at) assert(rc!=0 && calls==fail_at);
            else { assert(rc==0 && calls==4); ++successful; }
        }
        /* The mock applies a write only if its transport call succeeded.
         * Even a failed readback after that write cannot corrupt unrelated fields. */
        uint8_t expected[sizeof(parameters)];
        memcpy(expected,before,sizeof(expected));
        if(!deny_lock && (!fail_at || fail_at==4)) {
            expected[MODE_FLAGS]=255;
            if(op==1) expected[MODE_SPEED]=(before[MODE_SPEED]&0xf0)|value;
            else if(op==2) {
                static const uint8_t dirs[]={0x10,0x00,0x20,0x30};
                expected[MODE_SPEED]=(before[MODE_SPEED]&0x0f)|dirs[value%4];
            } else expected[MODE_BRIGHTNESS]=levels[value];
        }
        assert(memcmp(expected,parameters,sizeof(expected))==0);
        if((i%10)==0) {
            reset_counts();
            parameters[MODE_BRIGHTNESS]=127;
            assert(keyrox_sync_display_brightness(&fake_device,true)==0 && parameters[0]==32);
            balanced();
            reset_counts();
            assert(keyrox_sync_display_brightness(&fake_device,false)==0 && parameters[0]==127);
            balanced();
            assert(CFDictionaryGetCount(preferences)==0);
            ++cycles;
        }
    }
    reset_mock();
    keyrox_color_t colors[KEYROX_TKL_KEY_COUNT];
    for(unsigned i=0;i<1000;i++) {
        for(size_t j=0;j<KEYROX_TKL_KEY_COUNT;j++) colors[j]=(keyrox_color_t){
            (uint8_t)next_random(),(uint8_t)next_random(),(uint8_t)next_random(),127};
        reset_counts();
        assert(keyrox_stream_matrix(&fake_device,colors,KEYROX_TKL_KEY_COUNT)==0 && matrix_writes==1);
        balanced();
        keyrox_packet_t original=last_matrix;
        reset_counts();
        assert(keyrox_sync_display_brightness(&fake_device,true)==0 && matrix_writes==1);
        balanced();
        for(size_t j=0;j<KEYROX_TKL_KEY_COUNT;j++) assert(last_matrix.data[4*KEYROX_LED_POSITIONS[j]+3]==32);
        reset_counts();
        assert(keyrox_sync_display_brightness(&fake_device,false)==0 && matrix_writes==1);
        balanced();
        assert(memcmp(&original,&last_matrix,sizeof(original))==0);
        assert(CFDictionaryGetCount(preferences)==1);
    }
    reset_mock(); fail_preference=1;
    assert(keyrox_sync_display_brightness(&fake_device,true)!=0 && parameters[0]==127 && calls==2);
    balanced();
    assert(CFDictionaryGetCount(preferences)==0);
    assert(lock_total-lock_start==unlock_total-unlock_start);
    printf("PASS: HID stress operations=20000 success=%u injected=%u denied=%u sleep_cycles=%u matrix_cycles=1000 locks=%llu unlocks=%llu transport_calls=%llu\\n",
        successful,injected,denied,cycles,(unsigned long long)(lock_total-lock_start),
        (unsigned long long)(unlock_total-unlock_start),(unsigned long long)(transport_total-transport_start));
}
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
    stress();
    CFRelease(preferences);
    return 0;
}
