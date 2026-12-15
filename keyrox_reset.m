#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOUSBHost/IOUSBHost.h>
#include "keyrox_reset.h"
#include "keyrox_hid.h"
#include "keyrox_transport_internal.h"
#include "keyrox_recovery.h"
#include <stdio.h>
#include <unistd.h>

static int unique_keyrox_usb_service(io_service_t *out, uint64_t *registry_id) {
    *out = IO_OBJECT_NULL;
    *registry_id = 0;
    @autoreleasepool {
        CFMutableDictionaryRef match = [IOUSBHostDevice
            createMatchingDictionaryWithVendorID:@(KEYROX_VID)
            productID:nil
            bcdDevice:nil
            deviceClass:nil
            deviceSubclass:nil
            deviceProtocol:nil
            speed:nil
            productIDArray:@[@(KEYROX_PID_V2), @(KEYROX_PID_V1)]];
        if (!match) return KR_TARGET_UNKNOWN;
        io_iterator_t iter = IO_OBJECT_NULL;
        if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter) != KERN_SUCCESS || !iter)
            return KR_TARGET_UNKNOWN;
        io_service_t first = IOIteratorNext(iter);
        io_service_t second = first ? IOIteratorNext(iter) : IO_OBJECT_NULL;
        int status = keyrox_target_count(second ? 2 : first ? 1 : 0, IOIteratorIsValid(iter));
        IOObjectRelease(iter);
        if (second) IOObjectRelease(second);
        if (status != KR_TARGET_OK) {
            if (first) IOObjectRelease(first);
            return status;
        }
        if (IORegistryEntryGetRegistryEntryID(first, registry_id) != KERN_SUCCESS || !*registry_id) {
            IOObjectRelease(first);
            *registry_id = 0;
            return KR_TARGET_UNKNOWN;
        }
        *out = first;
        return KR_TARGET_OK;
    }
}

int keyrox_usb_target_status(uint64_t *registry_id) {
    uint64_t id = 0;
    io_service_t service;
    int status = unique_keyrox_usb_service(&service, &id);
    if (service) IOObjectRelease(service);
    if (registry_id) *registry_id = id;
    return status;
}

bool keyrox_usb_is_present(void) {
    return keyrox_usb_target_status(NULL) == KR_TARGET_OK;
}

typedef struct { uint64_t id; } recovery_context;
static int prepare_target(void *opaque) {
    recovery_context *ctx = opaque;
    int status = keyrox_usb_target_status(&ctx->id);
    if (status == KR_TARGET_OK) return 0;
    fprintf(stderr, "[-] Recovery refused: no unique verified USB target (status=%d)\n", status);
    return status == KR_TARGET_ABSENT ? -1 : KEYROX_RECOVERY_TARGET_CHANGED;
}
static int pinned_service(recovery_context *ctx, io_service_t *out) {
    uint64_t actual = 0;
    int status = unique_keyrox_usb_service(out, &actual);
    if (keyrox_target_matches(status, ctx->id, actual)) return 0;
    if (*out) { IOObjectRelease(*out); *out = IO_OBJECT_NULL; }
    fprintf(stderr, "[-] Recovery refused: USB target changed or is not unique\n");
    return status == KR_TARGET_ABSENT ? -1 : KEYROX_RECOVERY_TARGET_CHANGED;
}
static int probe_pinned(void *opaque) {
    recovery_context *ctx = opaque;
    return keyrox_probe_locked(ctx->id);
}

static int keyrox_usb_bus_reset_locked(void *opaque) {
    @autoreleasepool {
        io_service_t service;
        int target = pinned_service(opaque, &service);
        if (target != 0) return target;

        dispatch_queue_t queue = dispatch_queue_create("io.github.sl1mus.keyrox.usb-reset", DISPATCH_QUEUE_SERIAL);
        NSError *error = nil;
        IOUSBHostDevice *dev = [[IOUSBHostDevice alloc] initWithIOService:service
                                                                  options:IOUSBHostObjectInitOptionsNone
                                                                    queue:queue
                                                                    error:&error
                                                          interestHandler:nil];
        if (!dev) {
            fprintf(stderr, "[-] Could not create IOUSBHostDevice: %s (%s, code %ld)\n",
                    error ? error.localizedDescription.UTF8String : "unknown error",
                    error ? error.domain.UTF8String : "unknown domain", (long)error.code);
            IOObjectRelease(service);
            return -2;
        }

        BOOL ok = [dev resetWithError:&error];
        [dev destroy];
        IOObjectRelease(service);

        if (!ok) {
            fprintf(stderr, "[-] USB Bus Reset failed: %s (%s, code %ld)\n",
                    error ? error.localizedDescription.UTF8String : "unknown error",
                    error ? error.domain.UTF8String : "unknown domain", (long)error.code);
            return -3;
        }

        return 0;
    }
}

/* Compatibility USB API can re-enumerate a device when IOUSBHost reset fails. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static int keyrox_usb_reenumerate_locked(void *opaque) {
    io_service_t service;
    int target = pinned_service(opaque, &service);
    if (target != 0) return target;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOReturn result = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                                       kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (result != kIOReturnSuccess || !plugin) {
        fprintf(stderr, "[-] USB re-enumeration client failed: 0x%08x\n", result);
        return -2;
    }

    IOUSBDeviceInterface500 **device = NULL;
    HRESULT query = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID500),
                                             (LPVOID *)&device);
    IODestroyPlugInInterface(plugin);
    if (query || !device) {
        fprintf(stderr, "[-] USB re-enumeration interface failed: 0x%08x\n", (unsigned)query);
        return -2;
    }

    result = (*device)->USBDeviceOpen(device);
    if (result == kIOReturnSuccess) {
        result = (*device)->USBDeviceReEnumerate(device, 0);
        (*device)->USBDeviceClose(device);
    }
    (*device)->Release(device);
    if (result != kIOReturnSuccess) {
        fprintf(stderr, "[-] USB re-enumeration failed: 0x%08x\n", result);
        return -3;
    }
    fprintf(stderr, "[+] Keyrox USB re-enumeration requested\n");
    return 0;
}
#pragma clang diagnostic pop

static int wait_for_keyrox_hid(void *opaque) {
    for (int attempt = 0; attempt < 20; ++attempt) {
        usleep(150000);
        int status = probe_pinned(opaque);
        if (status == 0 || status == KEYROX_RECOVERY_TARGET_CHANGED) return status;
    }

    fprintf(stderr, "[-] USB reset completed, but the Keyrox HID interface did not respond\n");
    return -4;
}

static const keyrox_recovery_ops recovery_ops = {
    keyrox_transport_acquire, keyrox_transport_release, prepare_target, probe_pinned,
    keyrox_usb_bus_reset_locked, wait_for_keyrox_hid, keyrox_usb_reenumerate_locked
};

int keyrox_revive(void) {
    recovery_context ctx = {0};
    return keyrox_run_recovery(&recovery_ops, false, &ctx);
}

int keyrox_revive_if_unhealthy(void) {
    recovery_context ctx = {0};
    return keyrox_run_recovery(&recovery_ops, true, &ctx);
}
