#include "M785NativeHID.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>

// 未知型や変換失敗を、欠落値や既定値へ読み替えない。
static int64_t integer(CFTypeRef value) {
    int64_t result = INT64_MIN;
    if (value && CFGetTypeID(value) == CFNumberGetTypeID()) {
        if (!CFNumberGetValue(value, kCFNumberSInt64Type, &result)) return INT64_MIN;
    }
    return result;
}
static int64_t property(IOHIDServiceClientRef service, CFStringRef key) {
    CFTypeRef value = IOHIDServiceClientCopyProperty(service, key);
    int64_t result = integer(value);
    if (value) CFRelease(value);
    return result;
}
int m785_pointer_parse_index(CFTypeRef value, int64_t *index) {
    int64_t raw = integer(value);
    if (!index || raw < -65536 || raw > 20 * 65536) return 3;
    *index = raw; return 0;
}
int m785_pointer_parse_mode(CFTypeRef client, CFTypeRef registry, int *mode) {
    CFTypeRef selected = client ? client : registry;
    // Boolはこのmodeだけで許し、存在する未知型をRegistryへfallbackしない。
    int64_t raw = selected && CFGetTypeID(selected) == CFBooleanGetTypeID()
        ? (CFBooleanGetValue((CFBooleanRef)selected) ? 1 : 0) : integer(selected);
    if (!mode || (raw != 0 && raw != 1)) return 3;
    *mode = (int)raw; return 0;
}

// RegistryとserviceのID/製品/Mouse Usageを両方確認し、再接続先を推測しない。
static int validate(IOHIDServiceClientRef service, uint64_t id, int64_t *index, int *linear) {
    if ((uint64_t)integer(IOHIDServiceClientGetRegistryID(service)) != id) return 2;
    io_service_t entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id));
    if (!entry) return 2;
    int result = 3;
    if (property(service, CFSTR("VendorID")) != 0x32c2 || property(service, CFSTR("ProductID")) != 0x12 ||
        property(service, CFSTR("PrimaryUsagePage")) != 1 || property(service, CFSTR("PrimaryUsage")) != 2) goto done;
    CFTypeRef type = IOHIDServiceClientCopyProperty(service, CFSTR("HIDPointerAccelerationType"));
    int known = type && CFGetTypeID(type) == CFStringGetTypeID() && CFEqual(type, CFSTR("HIDMouseAcceleration"));
    if (type) CFRelease(type);
    if (!known) goto done;
    *index = property(service, CFSTR("HIDMouseAcceleration"));
    // SimpleClientで取得できない場合は、同じserviceの明示されたOS設定を参照する。
    CFTypeRef clientMode = IOHIDServiceClientCopyProperty(service, CFSTR("HIDUseLinearScalingMouseAcceleration"));
    CFTypeRef props = clientMode ? NULL : IORegistryEntryCreateCFProperty(entry, CFSTR("HIDEventServiceProperties"), kCFAllocatorDefault, 0);
    CFTypeRef registryMode = props && CFGetTypeID(props) == CFDictionaryGetTypeID()
        ? CFDictionaryGetValue((CFDictionaryRef)props, CFSTR("HIDUseLinearScalingMouseAcceleration")) : NULL;
    int modeResult = m785_pointer_parse_mode(clientMode, registryMode, linear);
    if (clientMode) CFRelease(clientMode);
    if (props) CFRelease(props);
    if (*index < -65536 || *index > 20 * 65536 || modeResult) goto done;
    result = 0;
done:
    IOObjectRelease(entry);
    return result;
}

// client/array/serviceの参照を所有し、デバイスopenや入力購読は行わない。
static int operation(uint64_t id, int writing, int64_t expected, int64_t desired, int64_t *index, int *linear) {
    if (!id || !index || !linear) return 3;
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault);
    if (!client) return 2;
    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (!services) { CFRelease(client); return 2; }
    int result = 1;
    int unknownID = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(services); i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        int64_t candidateID = integer(IOHIDServiceClientGetRegistryID(service));
        if (candidateID <= 0) { unknownID = 1; continue; }
        if ((uint64_t)candidateID != id) continue;
        result = validate(service, id, index, linear);
        if (result || !writing) break;
        if (*linear || desired <= 0 || desired > 20 * 65536) { result = 3; break; }
        if (*index != expected) { result = 4; break; }
        CFNumberRef value = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &desired);
        // setterの直前にも同じ所有条件を再照合する。
        result = validate(service, id, index, linear);
        if (!result && (*linear || *index != expected)) result = 4;
        if (!result) {
            Boolean written = IOHIDServiceClientSetProperty(service, CFSTR("HIDMouseAcceleration"), value);
            result = validate(service, id, index, linear);
            if (!result && (!written || *linear || *index != desired)) result = 5;
        }
        CFRelease(value);
        break;
    }
    // 列挙中のID読取が曖昧なら、確実な切断として復旧情報を破棄させない。
    if (result == 1 && unknownID) result = 2;
    CFRelease(services);
    CFRelease(client);
    return result;
}
int m785_pointer_read(uint64_t id, int64_t *index, int *linear) {
    return operation(id, 0, 0, 0, index, linear);
}
int m785_pointer_compare_set(uint64_t id, int64_t expected, int64_t desired) {
    int64_t actual = 0; int linear = 0;
    return operation(id, 1, expected, desired, &actual, &linear);
}
