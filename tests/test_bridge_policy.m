#import "../gui/src/KeyroxBridgePolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    @autoreleasepool {
        NSURL *ui = [NSURL fileURLWithPath:@"/Applications/Keyrox.app/Contents/Resources/ui/index.html"];
        assert(KRTrustedDocument(ui, ui, YES));
        assert(!KRTrustedDocument(ui, ui, NO));
        assert(!KRTrustedDocument(ui, nil, YES));
        assert(!KRTrustedDocument(ui, [NSURL URLWithString:@"https://example.org"], YES));
        assert(!KRTrustedDocument(ui, [NSURL fileURLWithPath:@"/tmp/index.html"], YES));
        assert(!KRTrustedDocument(ui, [NSURL URLWithString:[ui.absoluteString stringByAppendingString:@"?x=1"]], YES));
        assert(KRProjectURL(@"https://github.com/sl1mus/keyrox-mac"));
        assert(!KRProjectURL(@"https://github.com.evil.example/sl1mus/keyrox-mac"));
        assert(!KRProjectURL(@"file:///tmp/test"));
        assert(!KRProjectURL(@123));
        assert(!KRProjectURL(@"https://github.com/sl1mus/keyrox-mac/other"));
        assert(KRValidSnapshotName(@"keyrox_tab_led_v2_2.png"));
        assert(!KRValidSnapshotName(@"../outside.png"));
        assert(!KRValidSnapshotName(@"folder/file.png"));
        assert(!KRValidSnapshotName(@"file.png\n"));
        assert(!KRValidSnapshotName(@123));
        NSComparisonResult c;
        assert(KRCompareVersions(@"v1.10.0",@"1.9.9",&c) && c==NSOrderedDescending);
        assert(KRCompareVersions(@"v1.0.7",@"1.0.7",&c) && c==NSOrderedSame);
        assert(KRCompareVersions(@"v1.0.6",@"1.0.7",&c) && c==NSOrderedAscending);
        assert(!KRCompareVersions(@"v1.0.8-rc1",@"1.0.7",&c));
        assert(!KRCompareVersions(@123,@"1.0.7",&c));
        assert(!KRCompareVersions(@"",@"1.0.7",&c));
        puts("PASS: trusted main document, URL allowlist, snapshot filename and stable version comparison");
    }
    return 0;
}
