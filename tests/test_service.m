#import "../keyrox_service.m"
#include <assert.h>
#include <sys/resource.h>

/* Low-number descriptor census; warm Foundation before establishing baseline. */
static unsigned count_open_fds(void) {
    unsigned n=0;
    for(int fd=0;fd<1024;fd++) if(fcntl(fd,F_GETFD)!=-1) ++n;
    return n;
}

int main(void) {
    @autoreleasepool {
        NSString *output = nil;
        NSString *literal = @"path with spaces & 'quote' \"double\" $(literal)";
        assert(KRRunTask(@"/usr/bin/printf", @[@"%s", literal], 3, &output) == 0);
        assert([output isEqual:literal]);
        assert(KRRunTask(@"/usr/bin/false", @[], 3, NULL) != 0);
        NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
        assert(KRRunTask(@"/bin/sleep", @[@"5"], 0.1, NULL) == -1);
        assert(NSProcessInfo.processInfo.systemUptime - start < 2);
        puts("PASS: direct subprocess argument preservation, nonzero exit and bounded timeout");
        for(int i=0;i<5;i++) @autoreleasepool {
            assert(KRRunTask(@"/usr/bin/true", @[], 3, NULL)==0);
        }
        unsigned fd_before=count_open_fds();
        for(int i=0;i<100;i++) @autoreleasepool {
            NSString *captured=nil;
            assert(KRRunTask(@"/usr/bin/printf", @[@"%s",literal], 3, &captured)==0);
            assert([captured isEqual:literal]);
            assert(KRRunTask(@"/usr/bin/false", @[], 3, NULL)!=0);
        }
        unsigned fd_after=count_open_fds();
        printf("SERVICE_FD_STRESS before=%u after=%u launches=200\\n",fd_before,fd_after);
        assert(fd_after<=fd_before);
        puts("PASS: no net increase in low-number descriptors after 200 service subprocesses");
        NSString *home = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"Keyrox test & '%@", NSUUID.UUID.UUIDString]];
        assert(KRDirectory(home));
        NSString *source = [home stringByAppendingPathComponent:@"source"];
        NSData *old = [@"old" dataUsingEncoding:NSUTF8StringEncoding], *newData = [@"new" dataUsingEncoding:NSUTF8StringEncoding];
        assert(KRWrite(source, old, 0755));
        __block BOOL registered = NO, legacy = NO, unknown = NO, failStart = NO, failStop = NO;
        __block int bootstraps = 0, stops = 0;
        KRRunner runner = ^int(NSArray *args, NSString **out) {
            if ([args[0] isEqual:@"print"]) {
                BOOL isLegacy = [args[1] isEqual:KRJob(KRLegacy)];
                assert(isLegacy || [args[1] isEqual:KRJob(KRLabel)]);
                if (unknown) { if (out) *out = @"Permission denied"; return 1; }
                if (isLegacy ? legacy : registered) { if (out) *out = @"state = running\n pid = 123\n"; return 0; }
                if (out) *out = @"Could not find service";
                return 113;
            }
            if ([args[0] isEqual:@"bootstrap"]) {
                assert([args[1] isEqual:KRDomain()] && [args[2] isEqual:KRPlist(home, KRLabel)]);
                ++bootstraps;
                if (failStart) { failStart = NO; return 1; }
                registered = YES; return 0;
            }
            assert([args[0] isEqual:@"bootout"]); ++stops;
            if (failStop) return 1;
            if ([args[1] isEqual:KRJob(KRLegacy)]) legacy = NO;
            else { assert([args[1] isEqual:KRJob(KRLabel)]); registered = NO; }
            return 0;
        };
        assert(KRInstall(home, source, runner) == 0 && registered);
        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:KRPlist(home, KRLabel)];
        assert([plist[@"ProgramArguments"][0] isEqual:KRBinary(home)]);
        assert([KRStatus(home, runner)[@"running"] boolValue]);
        assert([KRStatus(home, runner)[@"pid"] intValue] == 123);
        assert(KRWrite(source, newData, 0755));
        failStart = YES;
        assert(KRInstall(home, source, runner) == -1 && registered);
        assert([[NSData dataWithContentsOfFile:KRBinary(home)] isEqual:old]);
        failStop = YES;
        assert(KRUninstall(home, runner) != 0 && registered);
        assert([[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLabel)]);
        failStop = NO;
        unknown = YES;
        assert(![KRStatus(home, runner)[@"known"] boolValue]);
        int previous = bootstraps;
        assert(KRInstall(home, source, runner) != 0 && bootstraps == previous);
        unknown = NO; legacy = YES;
        assert(KRInstall(home, source, runner) != 0 && bootstraps == previous);
        assert(KRUninstall(home, runner) == 0 && !registered && !legacy);
        assert(KRUninstall(home, runner) == 0);
        assert([[NSFileManager defaultManager] fileExistsAtPath:KRBinary(home)]);
        failStart = YES;
        assert(KRInstall(home, source, runner) != 0 && !registered);
        assert(![[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLabel)]);
        assert([[NSData dataWithContentsOfFile:KRBinary(home)] isEqual:old]);
        assert(stops >= 3);
        assert([[NSFileManager defaultManager] removeItemAtPath:home error:nil]);
        puts("PASS: service manager escaped plist paths, registration, rollback, stop failure, unknown state, legacy and idempotent removal");
    }
    return 0;
}
