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
#endif
