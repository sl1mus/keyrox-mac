#ifndef KEYROX_VALIDATION_H
#define KEYROX_VALIDATION_H
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

/* Validate before narrowing to HID fields. Reject strings, booleans and fractions. */
static inline BOOL KRReadInteger(id value, int min, int max, int *out) {
    if (![value isKindOfClass:[NSNumber class]] ||
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double number = [value doubleValue];
    if (!(number >= min && number <= max)) return NO;
    int integer = (int)number;
    if ((double)integer != number) return NO;
    *out = integer;
    return YES;
}
static inline BOOL KROptionalInteger(NSDictionary *dict, NSString *key, int min, int max, int fallback, int *out) {
    id value = dict[key];
    if (!value) { *out = fallback; return YES; }
    return KRReadInteger(value, min, max, out);
}
#endif
