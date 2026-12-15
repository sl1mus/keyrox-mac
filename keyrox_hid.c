#include "keyrox_hid.h"
#include "keyrox_transport_internal.h"
#include "keyrox_keys.h"
#include "keyrox_reset.h"
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <CoreFoundation/CoreFoundation.h>

static CFMutableDictionaryRef create_matching_dict(uint32_t vid, uint32_t pid, uint32_t usage_page, uint32_t usage) {
    CFMutableDictionaryRef dict = CFDictionaryCreateMutable(kCFAllocatorDefault, 0,
                                                           &kCFTypeDictionaryKeyCallBacks,
                                                           &kCFTypeDictionaryValueCallBacks);
    if (!dict) return NULL;

    CFNumberRef cf_vid = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &vid);
    CFNumberRef cf_pid = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &pid);
    CFNumberRef cf_page = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage_page);
    CFNumberRef cf_usage = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);

    if (!cf_vid || !cf_pid || !cf_page || !cf_usage) {
        if (cf_vid) CFRelease(cf_vid);
        if (cf_pid) CFRelease(cf_pid);
        if (cf_page) CFRelease(cf_page);
        if (cf_usage) CFRelease(cf_usage);
        CFRelease(dict);
        return NULL;
    }
    CFDictionarySetValue(dict, CFSTR(kIOHIDVendorIDKey), cf_vid);
    CFDictionarySetValue(dict, CFSTR(kIOHIDProductIDKey), cf_pid);
    CFDictionarySetValue(dict, CFSTR(kIOHIDPrimaryUsagePageKey), cf_page);
    CFDictionarySetValue(dict, CFSTR(kIOHIDPrimaryUsageKey), cf_usage);

    CFRelease(cf_vid);
    CFRelease(cf_pid);
    CFRelease(cf_page);
    CFRelease(cf_usage);

    return dict;
}

/* Prove that this HID service descends from the selected USB registry entry.
 * The initial service is borrowed; each parent returned by IOKit is retained. */
static bool hid_belongs_to_usb(IOHIDDeviceRef device, uint64_t usb_id) {
    if (!device || !usb_id) return false;
    io_registry_entry_t entry = IOHIDDeviceGetService(device);
    bool owned = false;
    for (unsigned depth = 0; entry && depth < 32; ++depth) {
        uint64_t id = 0;
        if (IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS && id == usb_id) {
            if (owned) IOObjectRelease(entry);
            return true;
        }
        io_registry_entry_t parent = IO_OBJECT_NULL;
        kern_return_t rc = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent);
        if (owned) IOObjectRelease(entry);
        entry = rc == KERN_SUCCESS ? parent : IO_OBJECT_NULL;
        owned = entry != IO_OBJECT_NULL;
    }
    if (owned) IOObjectRelease(entry);
    return false;
}

keyrox_device_t *keyrox_open_with_status(int *open_status) {
    if (open_status) *open_status = KR_TARGET_UNKNOWN;
    uint64_t usb_id = 0;
    int target = keyrox_usb_target_status(&usb_id);
    if (!keyrox_target_matches(target, usb_id, usb_id)) {
        if (open_status && target != KR_TARGET_OK) *open_status = target;
        fprintf(stderr, "[-] No unique verified Keyrox USB target (status=%d)\n", target);
        return NULL;
    }
    IOHIDManagerRef manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!manager) {
        fprintf(stderr, "[-] Failed to create IOHIDManager\n");
        return NULL;
    }

    static const uint32_t s_supported_pids[] = { KEYROX_PID_V2, KEYROX_PID_V1 };
    CFMutableArrayRef matches = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    if (!matches) {
        CFRelease(manager);
        return NULL;
    }
    for (size_t i = 0; i < sizeof(s_supported_pids) / sizeof(s_supported_pids[0]); ++i) {
        CFMutableDictionaryRef dict = create_matching_dict(KEYROX_VID, s_supported_pids[i], KEYROX_USAGE_PAGE, KEYROX_USAGE);
        if (!dict) {
            CFRelease(matches);
            CFRelease(manager);
            return NULL;
        }
        CFArrayAppendValue(matches, dict);
        CFRelease(dict);
    }
    IOHIDManagerSetDeviceMatchingMultiple(manager, matches);
    CFRelease(matches);

    IOReturn ret = IOHIDManagerOpen(manager, kIOHIDOptionsTypeNone);
    if (ret != kIOReturnSuccess) {
        fprintf(stderr, "[-] Failed to open IOHIDManager (ret=0x%08x)\n", ret);
        CFRelease(manager);
        return NULL;
    }

    CFSetRef dev_set = IOHIDManagerCopyDevices(manager);
    if (!dev_set) {
        IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
        CFRelease(manager);
        return NULL;
    }

    CFIndex count = CFSetGetCount(dev_set);
    IOHIDDeviceRef dev_ref = NULL;
    if (count == 1) {
        const void *value = NULL;
        CFSetGetValues(dev_set, &value);
        dev_ref = (IOHIDDeviceRef)value;
    }
    if (!dev_ref || !hid_belongs_to_usb(dev_ref, usb_id)) {
        if (open_status && count != 1) *open_status = keyrox_target_count(count > 1 ? 2 : 0, true);
        fprintf(stderr, "[-] HID target ambiguous or not associated with selected USB device\n");
        CFRelease(dev_set);
        IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
        CFRelease(manager);
        return NULL;
    }
    CFRetain(dev_ref);
    CFRelease(dev_set);

    keyrox_device_t *kdev = malloc(sizeof(keyrox_device_t));
    if (!kdev) {
        CFRelease(dev_ref);
        IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
        CFRelease(manager);
        return NULL;
    }

    kdev->manager = manager;
    kdev->device = dev_ref;
    kdev->usb_registry_id = usb_id;
    if (open_status) *open_status = KR_TARGET_OK;
    return kdev;
}

keyrox_device_t *keyrox_open(void) { return keyrox_open_with_status(NULL); }

void keyrox_close(keyrox_device_t *dev) {
    if (!dev) return;
    if (dev->device) {
        IOHIDDeviceClose(dev->device, kIOHIDOptionsTypeNone);
        CFRelease(dev->device);
        dev->device = NULL;
    }
    if (dev->manager) {
        IOHIDManagerClose(dev->manager, kIOHIDOptionsTypeNone);
        CFRelease(dev->manager);
        dev->manager = NULL;
    }
    free(dev);
}

/* Keep SetReport/GetReport pairs indivisible across GUI, CLI and watchdog. */
#ifdef KEYROX_TEST_TRANSPORT
static int lock_transport(void);
static void unlock_transport(int fd);
static int send_packet_unlocked(keyrox_device_t *dev, const keyrox_packet_t *pkt);
#else
static int lock_transport(void) {
    char path[128];
    snprintf(path, sizeof(path), "/tmp/keyrox-hid-%u.lock", (unsigned)getuid());
    int fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return -1;
    struct stat info;
    if (fstat(fd, &info) != 0 || info.st_uid != getuid() || !S_ISREG(info.st_mode)) {
        close(fd);
        return -1;
    }
    for (int attempt = 0; attempt < 100; ++attempt) {
        if (flock(fd, LOCK_EX | LOCK_NB) == 0) return fd;
        usleep(10000);
    }
    close(fd);
    return -1;
}

static int send_packet_unlocked(keyrox_device_t *dev, const keyrox_packet_t *pkt) {
    if (!dev || !dev->device || !pkt) return -1;
    uint64_t current = 0;
    int target = keyrox_usb_target_status(&current);
    if (!keyrox_target_matches(target, dev->usb_registry_id, current)) {
        fprintf(stderr, "[-] HID write refused: USB target changed or is not unique\n");
        return -1;
    }
    IOReturn ret = IOHIDDeviceSetReport(dev->device,
                                        kIOHIDReportTypeFeature,
                                        0,
                                        (const uint8_t *)pkt,
                                        KEYROX_REPORT_SIZE);
    if (ret != kIOReturnSuccess) {
        fprintf(stderr, "[-] IOHIDDeviceSetReport error: 0x%08x\n", ret);
        return -1;
    }
    usleep(30000); /* 30 ms delay for GK8911M MCU command pacing */
    return 0;
}

static void unlock_transport(int fd) { close(fd); }
#endif

int keyrox_send_packet(keyrox_device_t *dev, const keyrox_packet_t *pkt) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = send_packet_unlocked(dev, pkt);
    unlock_transport(fd);
    return result;
}

#ifdef KEYROX_TEST_TRANSPORT
static int read_packet_unlocked(keyrox_device_t *dev, uint8_t cmd, uint8_t subcmd, uint32_t offset, void *out_buf, uint16_t req_len);
#else
static int read_packet_unlocked(keyrox_device_t *dev, uint8_t cmd, uint8_t subcmd, uint32_t offset, void *out_buf, uint16_t req_len) {
    if (!dev || !dev->device || req_len > KEYROX_PAYLOAD_MAX) return -1;

    keyrox_packet_t req;
    keyrox_packet_init(&req, cmd | KEYROX_CMD_READ_FLAG, subcmd, offset, NULL, req_len);
    if (send_packet_unlocked(dev, &req) != 0) {
        return -1;
    }

    usleep(25000); /* 25 ms delay for MCU processing */

    uint8_t resp_buf[KEYROX_REPORT_SIZE];
    memset(resp_buf, 0, sizeof(resp_buf));
    CFIndex in_len = sizeof(resp_buf);

    IOReturn ret = IOHIDDeviceGetReport(dev->device,
                                        kIOHIDReportTypeFeature,
                                        0,
                                        resp_buf,
                                        &in_len);
    if (ret != kIOReturnSuccess) {
        fprintf(stderr, "[-] IOHIDDeviceGetReport error: 0x%08x\n", ret);
        return -1;
    }

    const size_t header_size = offsetof(keyrox_packet_t, data);
    if (in_len < (CFIndex)(header_size + req_len)) {
        fprintf(stderr, "[-] Short response received: %ld bytes\n", (long)in_len);
        return -1;
    }

    uint8_t resp_cmd = resp_buf[6];
    if (resp_cmd != (cmd | KEYROX_CMD_READ_FLAG)) {
        fprintf(stderr, "[-] Response opcode mismatch: got 0x%02x, expected 0x%02x\n",
                resp_cmd, (uint8_t)(cmd | KEYROX_CMD_READ_FLAG));
        return -1;
    }

    if (out_buf && req_len > 0) {
        memcpy(out_buf, &resp_buf[header_size], req_len);
    }

    return 0;
}

#endif
int keyrox_read_packet(keyrox_device_t *dev, uint8_t cmd, uint8_t subcmd, uint32_t offset, void *out_buf, uint16_t req_len) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = read_packet_unlocked(dev, cmd, subcmd, offset, out_buf, req_len);
    unlock_transport(fd);
    return result;
}

/* Compound operations hold one lock across all request, modify and verify steps. */
static int keyrox_set_mode_unlocked(keyrox_device_t *dev, keyrox_mode_t mode, keyrox_direction_t dir);
static int keyrox_set_brightness_unlocked(keyrox_device_t *dev, uint8_t level);
static int keyrox_set_speed_unlocked(keyrox_device_t *dev, uint8_t speed);
static int keyrox_set_direction_unlocked(keyrox_device_t *dev, keyrox_direction_t dir);
static int keyrox_stream_matrix_unlocked(keyrox_device_t *dev, const keyrox_color_t *colors, size_t count);
static int keyrox_set_mode_colors_unlocked(keyrox_device_t *dev, keyrox_mode_t mode, uint8_t fg_r, uint8_t fg_g, uint8_t fg_b, uint8_t bg_r, uint8_t bg_g, uint8_t bg_b);
static int keyrox_set_color_unlocked(keyrox_device_t *dev, uint8_t r, uint8_t g, uint8_t b);
static int keyrox_restore_default_modes_unlocked(keyrox_device_t *dev);
static int keyrox_get_status_unlocked(keyrox_device_t *dev, keyrox_mode_t *out_mode, uint8_t *out_bright, uint8_t *out_speed, uint8_t *out_profile, char *fw_version, size_t fw_ver_len);

static int read_effect(keyrox_device_t *dev, uint8_t *effect) {
    if (read_packet_unlocked(dev, KEYROX_CMD_EFFECT, 0, 0, effect, 1) != 0) return -1;
    return keyrox_mode_from_wire(*effect) < 0 ? -1 : 0;
}

static int select_effect(keyrox_device_t *dev, uint8_t effect) {
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_EFFECT, 0, 0, &effect, 1);
    if (send_packet_unlocked(dev, &pkt) != 0) return -1;
    uint8_t active;
    return read_effect(dev, &active) == 0 && active == effect ? 0 : -1;
}

enum { MODE_BRIGHTNESS = 0, MODE_FLAGS = 1, MODE_SPEED = 2, MODE_COLORS = 3, MODE_PARAM_SIZE = 9 };

static int read_mode_params(keyrox_device_t *dev, uint8_t effect, uint8_t params[MODE_PARAM_SIZE]) {
    return read_packet_unlocked(dev, KEYROX_CMD_CUSTOM_LED, effect, 0, params, MODE_PARAM_SIZE);
}

static int write_mode_params(keyrox_device_t *dev, uint8_t effect, const uint8_t params[MODE_PARAM_SIZE]) {
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_CUSTOM_LED, effect, 0, params, MODE_PARAM_SIZE);
    if (send_packet_unlocked(dev, &pkt) != 0) return -1;

    uint8_t actual[MODE_PARAM_SIZE];
    if (read_mode_params(dev, effect, actual) != 0) return -1;
    return memcmp(actual, params, sizeof(actual)) == 0 ? 0 : -1;
}

static int keyrox_set_mode_unlocked(keyrox_device_t *dev, keyrox_mode_t mode, keyrox_direction_t dir) {
    (void)dir;
    if (mode == KEYROX_MODE_OFF) return keyrox_set_brightness_unlocked(dev, 0);

    int effect = keyrox_mode_to_wire(mode);
    if (effect < 0) return -1;
    return select_effect(dev, (uint8_t)effect);
}

static int keyrox_set_brightness_unlocked(keyrox_device_t *dev, uint8_t level) {
    static const uint8_t levels[] = {0, 32, 64, 96, 127};
    if (level > 4) return -1;
    uint8_t effect, params[MODE_PARAM_SIZE];
    if (read_effect(dev, &effect) != 0 || keyrox_mode_from_wire(effect) == KEYROX_MODE_CUSTOM ||
        read_mode_params(dev, effect, params) != 0) return -1;
    params[MODE_BRIGHTNESS] = levels[level];
    params[MODE_FLAGS] = 0xff;
    return write_mode_params(dev, effect, params);
}

static int keyrox_set_speed_unlocked(keyrox_device_t *dev, uint8_t speed) {
    if (speed > 4) return -1;
    uint8_t effect, params[MODE_PARAM_SIZE];
    if (read_effect(dev, &effect) != 0 || keyrox_mode_from_wire(effect) == KEYROX_MODE_CUSTOM ||
        read_mode_params(dev, effect, params) != 0) return -1;
    params[MODE_SPEED] = (params[MODE_SPEED] & 0xf0) | speed;
    params[MODE_FLAGS] = 0xff;
    return write_mode_params(dev, effect, params);
}

static int keyrox_set_direction_unlocked(keyrox_device_t *dev, keyrox_direction_t dir) {
    static const uint8_t wave_directions[] = {0x10, 0x00, 0x20, 0x30};
    uint8_t effect, params[MODE_PARAM_SIZE];
    if ((unsigned)dir >= sizeof(wave_directions) || read_effect(dev, &effect) != 0) return -1;

    uint8_t direction;
    switch (keyrox_mode_from_wire(effect)) {
        case KEYROX_MODE_WAVE:
            direction = wave_directions[dir];
            break;
        case KEYROX_MODE_RAIN:
        case KEYROX_MODE_ROTATE:
            if (dir != KEYROX_DIR_TOP && dir != KEYROX_DIR_BOTTOM) return -1;
            direction = dir == KEYROX_DIR_TOP ? 0xa0 : 0xb0;
            break;
        default:
            return -1;
    }
    if (read_mode_params(dev, effect, params) != 0) return -1;
    params[MODE_SPEED] = (params[MODE_SPEED] & 0x0f) | direction;
    params[MODE_FLAGS] = 0xff;
    return write_mode_params(dev, effect, params);
}

int keyrox_set_key_remap(keyrox_device_t *dev, uint8_t key_index, uint16_t target_code) {
    if (!dev || key_index >= KEYROX_TKL_KEY_COUNT) return -1;
    uint8_t code_bytes[2] = { (uint8_t)(target_code & 0xFF), (uint8_t)((target_code >> 8) & 0xFF) };
    uint32_t offset = (uint32_t)(key_index * 2);
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_REMAP, 0, offset, code_bytes, 2);
    return keyrox_send_packet(dev, &pkt);
}

int keyrox_reset_remap(keyrox_device_t *dev) {
    if (!dev) return -1;
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_REMAP, 1, 0, NULL, 0);
    return keyrox_send_packet(dev, &pkt);
}

int keyrox_reset_macro(keyrox_device_t *dev) {
    if (!dev) return -1;
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_MACRO, 1, 0, NULL, 0);
    return keyrox_send_packet(dev, &pkt);
}

int keyrox_save_settings(keyrox_device_t *dev) {
    if (!dev) return -1;
    keyrox_packet_t pkt;
    keyrox_packet_init(&pkt, KEYROX_CMD_SAVE, 0, 0, NULL, 0);
    return keyrox_send_packet(dev, &pkt);
}

#ifdef KEYROX_TEST_TRANSPORT
static int save_backlight_data(CFStringRef key, CFDataRef data);
static CFDataRef copy_backlight_data(CFStringRef key);
#else
static const CFStringRef backlight_domain = CFSTR("io.github.sl1mus.keyrox.backlight");

static int save_backlight_data(CFStringRef key, CFDataRef data) {
    CFPreferencesSetAppValue(key, data, backlight_domain);
    return CFPreferencesAppSynchronize(backlight_domain) ? 0 : -1;
}

static CFDataRef copy_backlight_data(CFStringRef key) {
    CFPreferencesAppSynchronize(backlight_domain);
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, backlight_domain);
    if (value && CFGetTypeID(value) != CFDataGetTypeID()) {
        CFRelease(value);
        return NULL;
    }
    return (CFDataRef)value;
}

#endif

/* One bounded slot per record type. Scope to a boot session AND the USB
 * registry entry. Never use pre-v2 records, which lack device identity. */
enum { KR_BOOT_ID_LENGTH = 36, KR_SCOPE_LENGTH = 4 + 8 + KR_BOOT_ID_LENGTH };
#ifdef KEYROX_TEST_TRANSPORT
static bool backlight_boot_id(char out[KR_BOOT_ID_LENGTH + 1]);
#else
static bool backlight_boot_id(char out[KR_BOOT_ID_LENGTH + 1]) {
    size_t n = KR_BOOT_ID_LENGTH + 1;
    return sysctlbyname("kern.bootsessionuuid", out, &n, NULL, 0) == 0 &&
           n == KR_BOOT_ID_LENGTH + 1 && out[KR_BOOT_ID_LENGTH] == 0;
}
#endif
static bool make_backlight_scope(keyrox_device_t *dev, uint8_t scope[KR_SCOPE_LENGTH]) {
    char boot[KR_BOOT_ID_LENGTH + 1] = {0};
    if (!dev || !dev->usb_registry_id || !backlight_boot_id(boot)) return false;
    for (unsigned i = 0; i < KR_BOOT_ID_LENGTH; ++i) {
        char c = boot[i];
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (c != '-') return false;
        } else if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
                     (c >= 'A' && c <= 'F'))) return false;
    }
    memcpy(scope, "KRB2", 4);
    for (unsigned i = 0; i < 8; ++i)
        scope[4+i] = (uint8_t)(dev->usb_registry_id >> (8*i));
    memcpy(scope + 12, boot, KR_BOOT_ID_LENGTH);
    return true;
}
static CFDataRef copy_scoped_backlight(CFStringRef key, const uint8_t scope[KR_SCOPE_LENGTH]) {
    CFDataRef raw = copy_backlight_data(key);
    if (!raw) return NULL;
    CFDataRef result = NULL;
    CFIndex length = CFDataGetLength(raw);
    const UInt8 *bytes = CFDataGetBytePtr(raw);
    if (length > KR_SCOPE_LENGTH && length <= KR_SCOPE_LENGTH + 1 + sizeof(keyrox_packet_t) &&
        memcmp(bytes, scope, KR_SCOPE_LENGTH) == 0)
        result = CFDataCreate(kCFAllocatorDefault, bytes + KR_SCOPE_LENGTH, length - KR_SCOPE_LENGTH);
    CFRelease(raw);
    return result;
}
static int save_scoped_backlight(CFStringRef key, const uint8_t scope[KR_SCOPE_LENGTH], CFDataRef data) {
    if (!data) return save_backlight_data(key, NULL);
    CFIndex n = CFDataGetLength(data);
    if (n <= 0 || n > 1 + sizeof(keyrox_packet_t)) return -1;
    UInt8 buffer[KR_SCOPE_LENGTH + 1 + sizeof(keyrox_packet_t)];
    memcpy(buffer, scope, KR_SCOPE_LENGTH);
    memcpy(buffer + KR_SCOPE_LENGTH, CFDataGetBytePtr(data), n);
    CFDataRef wrapped = CFDataCreate(kCFAllocatorDefault, buffer, KR_SCOPE_LENGTH + n);
    if (!wrapped) return -1;
    int result = save_backlight_data(key, wrapped);
    CFRelease(wrapped);
    return result;
}

/* Called under the transport lock so the saved state matches the dimmed frame. */
static int sync_display_brightness_unlocked(keyrox_device_t *dev, bool sleeping) {
    uint8_t scope[KR_SCOPE_LENGTH];
    if (!make_backlight_scope(dev, scope)) return -1;
    const CFStringRef state_key = CFSTR("DisplaySleepStateV2");
    uint8_t effect;
    if (read_packet_unlocked(dev, KEYROX_CMD_EFFECT, 0, 0, &effect, 1) != 0 ||
        keyrox_mode_from_wire(effect) < 0) return -1;

    bool custom = keyrox_mode_from_wire(effect) == KEYROX_MODE_CUSTOM;
    size_t payload_size = custom ? sizeof(keyrox_packet_t) : MODE_PARAM_SIZE;
    uint8_t saved[1 + sizeof(keyrox_packet_t)] = {effect};
    keyrox_packet_t packet;
    CFDataRef state = copy_scoped_backlight(state_key, scope);
    bool have_saved = false;
    if (state) {
        have_saved = CFDataGetLength(state) == (CFIndex)(1 + payload_size) &&
                     CFDataGetBytePtr(state)[0] == effect;
        if (have_saved) memcpy(saved, CFDataGetBytePtr(state), 1 + payload_size);
        CFRelease(state);
        if (!have_saved && save_scoped_backlight(state_key, scope, NULL) != 0) return -1;
    }
    if (!sleeping && !have_saved) return 0;

    if (custom) {
        CFDataRef matrix = copy_scoped_backlight(CFSTR("LastMatrixFrameV2"), scope);
        if (!matrix || CFDataGetLength(matrix) != sizeof(packet)) {
            if (matrix) CFRelease(matrix);
            return sleeping ? -1 : save_scoped_backlight(state_key, scope, NULL);
        }
        memcpy(&packet, CFDataGetBytePtr(matrix), sizeof(packet));
        CFRelease(matrix);
        if (packet.cmd != KEYROX_CMD_REMAP || packet.len != KEYROX_MATRIX_FRAME_LENGTH ||
            packet.offset != 0 || packet.subcmd != 0) return -1;

        bool same_frame = have_saved && memcmp(&packet, saved + 1, sizeof(packet)) == 0;
        if (!sleeping && !same_frame) return save_scoped_backlight(state_key, scope, NULL);
        if (sleeping) {
            /* The saved frame is intent, not proof of a successful USB write.
             * Re-send the idempotent dimmed frame on retry; never overwrite a newer frame. */
            if (!same_frame) {
                memcpy(saved + 1, &packet, sizeof(packet));
                state = CFDataCreate(kCFAllocatorDefault, saved, 1 + payload_size);
                if (!state) return -1;
                int persisted = save_scoped_backlight(state_key, scope, state);
                CFRelease(state);
                if (persisted != 0) return -1;
            }
            for (size_t i = 3; i < KEYROX_MATRIX_FRAME_LENGTH; i += 4) {
                if (packet.data[i] > 32) packet.data[i] = 32;
            }
        }
    } else {
        uint8_t params[MODE_PARAM_SIZE];
        if (read_packet_unlocked(dev, KEYROX_CMD_CUSTOM_LED, effect, 0, params, sizeof(params)) != 0) return -1;
        if (sleeping) {
            if (params[MODE_BRIGHTNESS] <= 32) return 0;
            /* Preserve the original value across a failed write or failed verification. */
            if (!have_saved) {
                memcpy(saved + 1, params, sizeof(params));
                state = CFDataCreate(kCFAllocatorDefault, saved, 1 + payload_size);
                if (!state) return -1;
                int persisted = save_scoped_backlight(state_key, scope, state);
                CFRelease(state);
                if (persisted != 0) return -1;
            }
            params[MODE_BRIGHTNESS] = 32;
        } else {
            /* Keep changes made to the effect while the screen was asleep. */
            if (params[MODE_BRIGHTNESS] != 32) return save_scoped_backlight(state_key, scope, NULL);
            params[MODE_BRIGHTNESS] = saved[1 + MODE_BRIGHTNESS];
        }
        keyrox_packet_init(&packet, KEYROX_CMD_CUSTOM_LED, effect, 0, params, sizeof(params));
    }

    if (send_packet_unlocked(dev, &packet) != 0) return -1;
    if (!custom) {
        uint8_t actual[MODE_PARAM_SIZE];
        if (read_packet_unlocked(dev, KEYROX_CMD_CUSTOM_LED, effect, 0, actual, sizeof(actual)) != 0 ||
            memcmp(actual, packet.data, sizeof(actual)) != 0) return -1;
    }
    return sleeping ? 0 : save_scoped_backlight(state_key, scope, NULL);
}

int keyrox_sync_display_brightness(keyrox_device_t *dev, bool sleeping) {
    if (!dev || !dev->device) return -1;
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = sync_display_brightness_unlocked(dev, sleeping);
    unlock_transport(fd);
    return result;
}

static int keyrox_stream_matrix_unlocked(keyrox_device_t *dev, const keyrox_color_t *colors, size_t count) {
    if (!dev || !colors || count != KEYROX_TKL_KEY_COUNT) return -1;
    uint8_t scope[KR_SCOPE_LENGTH];
    if (!make_backlight_scope(dev, scope)) return -1;
    /* An explicit matrix update supersedes any saved sleep snapshot. Invalidate
     * both records before USB writes: a failed update must not replay old data. */
    if (save_scoped_backlight(CFSTR("LastMatrixFrameV2"), scope, NULL) != 0 ||
        save_scoped_backlight(CFSTR("DisplaySleepStateV2"), scope, NULL) != 0) return -1;
    if (select_effect(dev, (uint8_t)keyrox_mode_to_wire(KEYROX_MODE_CUSTOM)) != 0) return -1;
    keyrox_packet_t pkt;
    keyrox_matrix_packet_init(&pkt, colors, count);
    int result = send_packet_unlocked(dev, &pkt);
    if (result == 0) {
        CFDataRef frame = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)&pkt, sizeof(pkt));
        if (frame) {
            result = save_scoped_backlight(CFSTR("LastMatrixFrameV2"), scope, frame);
            CFRelease(frame);
        } else result = -1;
    }
    return result;
}

static int keyrox_set_mode_colors_unlocked(keyrox_device_t *dev, keyrox_mode_t mode, uint8_t fg_r, uint8_t fg_g, uint8_t fg_b, uint8_t bg_r, uint8_t bg_g, uint8_t bg_b) {
    int effect = keyrox_mode_to_wire(mode);
    if (effect < 0 || mode == KEYROX_MODE_CUSTOM) return -1;
    uint8_t params[MODE_PARAM_SIZE];
    if (read_mode_params(dev, (uint8_t)effect, params) != 0) return -1;

    const uint8_t colors[] = {fg_r, fg_g, fg_b, bg_r, bg_g, bg_b};
    memcpy(&params[MODE_COLORS], colors, sizeof(colors));
    params[MODE_FLAGS] = 0xff;
    params[MODE_SPEED] &= 0x7f;
    if (select_effect(dev, (uint8_t)effect) != 0) return -1;
    return write_mode_params(dev, (uint8_t)effect, params);
}

int keyrox_set_mode_color(keyrox_device_t *dev, keyrox_mode_t mode, uint8_t r, uint8_t g, uint8_t b) {
    return keyrox_set_mode_colors(dev, mode, r, g, b, 0, 0, 0);
}

static int keyrox_set_color_unlocked(keyrox_device_t *dev, uint8_t r, uint8_t g, uint8_t b) {
    if (keyrox_set_mode_colors_unlocked(dev, KEYROX_MODE_CONST, r, g, b, 0, 0, 0) != 0) return -1;
    return keyrox_set_brightness_unlocked(dev, 4);
}

uint32_t keyrox_get_pid(keyrox_device_t *dev) {
    if (!dev || !dev->device) return 0;
    CFNumberRef num = (CFNumberRef)IOHIDDeviceGetProperty(dev->device, CFSTR(kIOHIDProductIDKey));
    if (!num) return 0;
    uint32_t pid = 0;
    CFNumberGetValue(num, kCFNumberIntType, &pid);
    return pid;
}

int keyrox_set_key_color(keyrox_device_t *dev, uint8_t key_index, uint8_t r, uint8_t g, uint8_t b) {
    (void)dev; (void)key_index; (void)r; (void)g; (void)b;
    /* GK8911M hardware does not support per-key USB streaming registers.
     * Custom per-key backlight zones are recorded on hardware via Fn + Pause.
     * Do NOT send CMD_05 with key offsets as it corrupts mode table in EEPROM.
     */
    return -1;
}

static int keyrox_restore_default_modes_unlocked(keyrox_device_t *dev) {
    if (!dev) return -1;

    /* Factory default mode parameters for all 18 GK8911M modes */
    static const uint8_t default_table[18][9] = {
        { 0x7f, 0x40, 0x34, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 0: Const (Cyan) */
        { 0x7f, 0xff, 0x34, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 }, /* 1: Wave (Rainbow) */
        { 0x7f, 0x40, 0x34, 0x00, 0x80, 0xff, 0x00, 0x00, 0x00 }, /* 2: Cross (Sky Blue) */
        { 0x7f, 0x40, 0x34, 0x00, 0xff, 0x80, 0x00, 0x00, 0x00 }, /* 3: Point (Mint) */
        { 0x7f, 0x40, 0x34, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 4: Custom (White) */
        { 0x7f, 0xff, 0x34, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00 }, /* 5: Stars (Yellow) */
        { 0x7f, 0xff, 0x34, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 6: Snow (White) */
        { 0x7f, 0xff, 0x34, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 7: Rain (Cyan) */
        { 0x7f, 0xff, 0x34, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 }, /* 8: Spectrum (Cycle) */
        { 0x7f, 0x40, 0x34, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 9: Breathe (Cyan) */
        { 0x7f, 0x40, 0x34, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00 }, /* 10: Line (Green) */
        { 0x7f, 0x40, 0x34, 0xff, 0x00, 0xff, 0x00, 0x00, 0x00 }, /* 11: Plumflower (Magenta) */
        { 0x7f, 0x40, 0x34, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 }, /* 12: Heartrate (Red) */
        { 0x7f, 0x40, 0x34, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00 }, /* 13: Shoot (Yellow) */
        { 0x7f, 0xff, 0x34, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 }, /* 14: Rotate (Dynamic) */
        { 0x7f, 0xff, 0x34, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 }, /* 15: Cone (Dynamic) */
        { 0x7f, 0x40, 0x34, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00 }, /* 16: Diffusion (Cyan) */
        { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 }  /* 17: Close (Off) */
    };

    for (uint8_t m = 0; m < 18; ++m) {
        int effect = keyrox_mode_to_wire((keyrox_mode_t)m);
        if (effect >= 0 && m != KEYROX_MODE_CUSTOM &&
            write_mode_params(dev, (uint8_t)effect, default_table[m]) != 0) return -1;
    }

    if (keyrox_set_mode_unlocked(dev, KEYROX_MODE_WAVE, KEYROX_DIR_LEFT) != 0 ||
        keyrox_set_brightness_unlocked(dev, 4) != 0 || keyrox_set_speed_unlocked(dev, 2) != 0) return -1;
    keyrox_packet_t save;
    keyrox_packet_init(&save, KEYROX_CMD_SAVE, 0, 0, NULL, 0);
    return send_packet_unlocked(dev, &save);
}

static int keyrox_get_status_unlocked(keyrox_device_t *dev, keyrox_mode_t *out_mode, uint8_t *out_bright, uint8_t *out_speed, uint8_t *out_profile, char *fw_version, size_t fw_ver_len) {
    if (!dev) return -1;

    uint8_t effect;
    if (read_effect(dev, &effect) != 0) return -1;
    keyrox_mode_t mode = (keyrox_mode_t)keyrox_mode_from_wire(effect);

    uint8_t params[MODE_PARAM_SIZE] = {0};
    if ((out_bright || out_speed) && mode != KEYROX_MODE_CUSTOM &&
        read_mode_params(dev, effect, params) != 0) return -1;

    if (out_mode) *out_mode = mode;
    if (out_profile) *out_profile = KEYROX_NO_PRESET;
    if (out_bright) {
        const uint8_t raw = params[MODE_BRIGHTNESS];
        if (mode == KEYROX_MODE_CUSTOM) *out_bright = 4;
        else if (raw == 0) *out_bright = 0;
        else if (raw < 48) *out_bright = 1;
        else if (raw < 80) *out_bright = 2;
        else if (raw < 112) *out_bright = 3;
        else *out_bright = 4;
    }
    if (out_speed) {
        const uint8_t raw = params[MODE_SPEED] & 0x0f;
        *out_speed = raw > 4 ? 4 : raw;
    }

    /* 4. Read Device Info (FW version) */
    if (fw_version && fw_ver_len > 0) {
        uint8_t dev_info[90] = {0};
        if (read_packet_unlocked(dev, KEYROX_CMD_DEV_INFO, 0, 0, dev_info, sizeof(dev_info)) == 0) {
            char found_str[64] = {0};
            for (size_t i = 0; i < sizeof(dev_info) - 8; ++i) {
                if (dev_info[i] == 'G' && dev_info[i+1] == 'K' && dev_info[i+2] == '8') {
                    size_t available = sizeof(dev_info) - i;
                    size_t copied = available < sizeof(found_str) - 1 ? available : sizeof(found_str) - 1;
                    memcpy(found_str, &dev_info[i], copied);
                    break;
                }
            }
            if (found_str[0]) {
                snprintf(fw_version, fw_ver_len, "%s", found_str);
            } else {
                fw_version[0] = 0;
            }
        } else {
            fw_version[0] = 0;
        }
    }

    return 0;
}

int keyrox_set_mode(keyrox_device_t *dev, keyrox_mode_t mode, keyrox_direction_t dir) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_mode_unlocked(dev, mode, dir);
    unlock_transport(fd);
    return result;
}

int keyrox_set_brightness(keyrox_device_t *dev, uint8_t level) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_brightness_unlocked(dev, level);
    unlock_transport(fd);
    return result;
}

int keyrox_set_speed(keyrox_device_t *dev, uint8_t speed) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_speed_unlocked(dev, speed);
    unlock_transport(fd);
    return result;
}

int keyrox_set_direction(keyrox_device_t *dev, keyrox_direction_t dir) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_direction_unlocked(dev, dir);
    unlock_transport(fd);
    return result;
}

int keyrox_set_profile(keyrox_device_t *dev, uint8_t profile) {
    /* No verified hardware profile opcode. Never alias it to an effect write. */
    (void)dev;
    (void)profile;
    return -1;
}

int keyrox_apply_lighting(keyrox_device_t *dev, keyrox_mode_t mode, uint8_t brightness,
                         uint8_t speed, keyrox_direction_t dir, keyrox_rgb_t fg, keyrox_rgb_t bg) {
    if (!dev || brightness > 4 || speed > 4 || (unsigned)dir > 3 ||
        mode == KEYROX_MODE_CUSTOM || keyrox_mode_to_wire(mode) < 0 ||
        ((mode == KEYROX_MODE_RAIN || mode == KEYROX_MODE_ROTATE) && dir < KEYROX_DIR_TOP)) return -1;
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_mode_unlocked(dev, mode, dir);
    /* Use the same supported colour modes as the existing GUI. */
    if (result == 0) switch (mode) {
        case KEYROX_MODE_CONST: case KEYROX_MODE_POINT: case KEYROX_MODE_STARS:
        case KEYROX_MODE_BREATHE: case KEYROX_MODE_PLUMFLOWER: case KEYROX_MODE_HEARTRATE:
        case KEYROX_MODE_SHOOT: case KEYROX_MODE_CIRCLE_DIFFUSION:
            result = keyrox_set_mode_colors_unlocked(dev, mode, fg.r, fg.g, fg.b, bg.r, bg.g, bg.b);
            break;
        default: break;
    }
    if (result == 0 && mode != KEYROX_MODE_CONST) result = keyrox_set_speed_unlocked(dev, speed);
    if (result == 0 && (mode == KEYROX_MODE_WAVE || mode == KEYROX_MODE_RAIN || mode == KEYROX_MODE_ROTATE))
        result = keyrox_set_direction_unlocked(dev, dir);
    if (result == 0) result = keyrox_set_brightness_unlocked(dev, brightness);
    unlock_transport(fd);
    return result;
}

int keyrox_stream_matrix(keyrox_device_t *dev, const keyrox_color_t *colors, size_t count) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_stream_matrix_unlocked(dev, colors, count);
    unlock_transport(fd);
    return result;
}

int keyrox_set_mode_colors(keyrox_device_t *dev, keyrox_mode_t mode, uint8_t fg_r, uint8_t fg_g, uint8_t fg_b, uint8_t bg_r, uint8_t bg_g, uint8_t bg_b) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_mode_colors_unlocked(dev, mode, fg_r, fg_g, fg_b, bg_r, bg_g, bg_b);
    unlock_transport(fd);
    return result;
}

int keyrox_set_color(keyrox_device_t *dev, uint8_t r, uint8_t g, uint8_t b) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_set_color_unlocked(dev, r, g, b);
    unlock_transport(fd);
    return result;
}

int keyrox_restore_default_modes(keyrox_device_t *dev) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_restore_default_modes_unlocked(dev);
    unlock_transport(fd);
    return result;
}

int keyrox_get_status(keyrox_device_t *dev, keyrox_mode_t *out_mode, uint8_t *out_bright, uint8_t *out_speed, uint8_t *out_profile, char *fw_version, size_t fw_ver_len) {
    int fd = lock_transport();
    if (fd < 0) return -1;
    int result = keyrox_get_status_unlocked(dev, out_mode, out_bright, out_speed, out_profile, fw_version, fw_ver_len);
    unlock_transport(fd);
    return result;
}

int keyrox_transport_acquire(void) { return lock_transport(); }
void keyrox_transport_release(int token) { unlock_transport(token); }

int keyrox_probe_locked(uint64_t expected_usb_id) {
    uint64_t current = 0;
    int target = keyrox_usb_target_status(&current);
    if (target == KR_TARGET_ABSENT) return -1;
    if (!keyrox_target_matches(target, expected_usb_id, current)) return -6;
    int open_status;
    keyrox_device_t *dev = keyrox_open_with_status(&open_status);
    if (!dev) return open_status == KR_TARGET_ABSENT ? -1 : -6;
    if (dev->usb_registry_id != expected_usb_id) {
        keyrox_close(dev);
        return -6;
    }
    int status = keyrox_get_status_unlocked(dev, NULL, NULL, NULL, NULL, NULL, 0);
    keyrox_close(dev);
    return status;
}
