#ifndef KEYROX_BRIDGE_POLICY_H
#define KEYROX_BRIDGE_POLICY_H
#import <Foundation/Foundation.h>

static inline BOOL KRTrustedDocument(NSURL *expected, NSURL *candidate, BOOL mainFrame) {
    if (!mainFrame || !expected.isFileURL || !candidate.isFileURL ||
        candidate.query || candidate.fragment || candidate.host.length) return NO;
    return [expected.absoluteString isEqualToString:candidate.absoluteString];
}
static inline NSURL *KRProjectURL(id value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSArray *allowed = @[@"https://github.com/sl1mus/keyrox-mac",
                         @"https://github.com/sl1mus/keyrox-mac/issues",
                         @"https://github.com/sl1mus/keyrox-mac/releases"];
    return [allowed containsObject:value] ? [NSURL URLWithString:value] : nil;
}
static inline BOOL KRValidSnapshotName(id name) {
    if (![name isKindOfClass:[NSString class]] || [name length] > 100) return NO;
    NSRange range = [name rangeOfString:@"^[A-Za-z0-9][A-Za-z0-9_-]*\\.png$"
                               options:NSRegularExpressionSearch];
    return range.location == 0 && range.length == [name length];
}
/* Compare stable numeric versions, not arbitrary unequal strings. */
static inline NSArray<NSNumber *> *KRVersionParts(id raw) {
    if (![raw isKindOfClass:[NSString class]] || [raw length] > 32) return nil;
    NSString *s = raw;
    if ([s hasPrefix:@"v"]) s = [s substringFromIndex:1];
    NSRange match = [s rangeOfString:@"^[0-9]{1,6}\\.[0-9]{1,6}\\.[0-9]{1,6}$" options:NSRegularExpressionSearch];
    if (match.location != 0 || match.length != s.length) return nil;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in [s componentsSeparatedByString:@"."]) [parts addObject:@(part.integerValue)];
    return parts;
}
static inline BOOL KRCompareVersions(id latest, id installed, NSComparisonResult *result) {
    NSArray *a = KRVersionParts(latest), *b = KRVersionParts(installed);
    if (!a || !b || !result) return NO;
    *result = NSOrderedSame;
    for (NSUInteger i=0; i<3; ++i) {
        NSComparisonResult c = [a[i] compare:b[i]];
        if (c != NSOrderedSame) { *result = c; break; }
    }
    return YES;
}
#endif
