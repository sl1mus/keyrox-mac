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
        puts("PASS: trusted main document, URL allowlist and snapshot filename");
    }
    return 0;
}
