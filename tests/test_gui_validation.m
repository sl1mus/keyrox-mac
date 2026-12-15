#import "../gui/src/KeyroxValidation.h"
#include <assert.h>
#include <stdio.h>
#include <math.h>
int main(void) {
    @autoreleasepool {
        int v = 99;
        assert(KRReadInteger(@0, 0, 255, &v) && v == 0);
        assert(KRReadInteger(@255, 0, 255, &v) && v == 255);
        NSArray *bad = @[@YES, @NO, @"1", [NSNull null], @(-1), @256, @1.5, @(NAN), @(INFINITY), @{}];
        for (id item in bad) assert(!KRReadInteger(item, 0, 255, &v) && v == 255);
        assert(!KRReadInteger(nil, 0, 255, &v));
        assert(KROptionalInteger(@{}, @"x", 0, 4, 2, &v) && v == 2);
        assert(!KROptionalInteger(@{@"x": [NSNull null]}, @"x", 0, 4, 2, &v));
        puts("PASS: native bridge numeric bounds and types");
    }
    return 0;
}
