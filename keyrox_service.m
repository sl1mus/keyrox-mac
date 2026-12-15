#import "keyrox_service.h"
#include <sys/stat.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <stdio.h>
#include <errno.h>
#include <mach-o/dyld.h>
#include <limits.h>
#include <string.h>

static NSString *const KRLabel = @"io.github.sl1mus.keyrox-watchdog";
static NSString *const KRLegacy = @"com.kistenev.juchen-keepalive";
typedef int (^KRRunner)(NSArray<NSString *> *, NSString **);

static int KRRunTask(NSString *executable, NSArray<NSString *> *args, NSTimeInterval timeout, NSString **output) {
    if (output) *output = nil;
    // Capture to an anonymous file: no pipe buffer deadlock, bounded wait.
    FILE *file = tmpfile();
    if (!file) return -1;
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fileno(file) closeOnDealloc:NO];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:executable];
    task.arguments = args;
    task.standardOutput = handle;
    task.standardError = handle;
    int result = -1;
    if ([task launchAndReturnError:nil]) {
        NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + timeout;
        while (task.running && NSProcessInfo.processInfo.systemUptime < deadline) usleep(20000);
        if (task.running) {
            kill(task.processIdentifier, SIGKILL);
        } else {
            result = task.terminationReason == NSTaskTerminationReasonExit ? task.terminationStatus : -1;
            if (output) {
                [handle seekToFileOffset:0];
                NSData *data = [handle readDataOfLength:1024 * 1024];
                *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            }
        }
    }
    fclose(file);
    return result;
}

static int KRLaunchctl(NSArray<NSString *> *args, NSString **output) {
    return KRRunTask(@"/bin/launchctl", args, 10, output);
}

static NSString *KRDomain(void) { return [NSString stringWithFormat:@"gui/%u", (unsigned)getuid()]; }
static NSString *KRJob(NSString *label) { return [KRDomain() stringByAppendingPathComponent:label]; }
static NSString *KRSupport(NSString *home) { return [home stringByAppendingPathComponent:@"Library/Application Support/Keyrox"]; }
static NSString *KRAgents(NSString *home) { return [home stringByAppendingPathComponent:@"Library/LaunchAgents"]; }
static NSString *KRPlist(NSString *home, NSString *label) {
    return [KRAgents(home) stringByAppendingPathComponent:[label stringByAppendingString:@".plist"]];
}
static NSString *KRBinary(NSString *home) { return [KRSupport(home) stringByAppendingPathComponent:@"keyrox-watchdog"]; }

/* 1 registered, 0 explicitly absent, -1 unknown (fail closed). */
static int KRReadJob(KRRunner run, NSString *label, int *pid) {
    NSString *out = nil;
    int rc = run(@[@"print", KRJob(label)], &out);
    if (pid) *pid = 0;
    if (rc != 0) {
        return rc > 0 && [out containsString:@"Could not find service"] ? 0 : -1;
    }
    if (!out.length) return -1;
    for (NSString *line in [out componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([trim hasPrefix:@"pid = "]) {
            NSScanner *scanner = [NSScanner scannerWithString:[trim substringFromIndex:6]];
            int value = 0;
            if ([scanner scanInt:&value] && scanner.isAtEnd && value > 0 && pid) *pid = value;
        }
    }
    return 1;
}

static BOOL KRDirectory(NSString *path) {
    if (![[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    struct stat st;
    return lstat(path.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode) && st.st_uid == getuid();
}

/* Snapshot only regular, user-owned files. Missing is distinct from failure. */
static BOOL KRSnapshot(NSString *path, NSData **data, mode_t *mode) {
    struct stat st;
    *data = nil;
    if (lstat(path.fileSystemRepresentation, &st) != 0) return errno == ENOENT;
    if (!S_ISREG(st.st_mode) || st.st_uid != getuid()) return NO;
    *mode = st.st_mode & 0777;
    *data = [NSData dataWithContentsOfFile:path];
    return *data != nil;
}
static BOOL KRRemove(NSString *path) {
    return unlink(path.fileSystemRepresentation) == 0 || errno == ENOENT;
}
static BOOL KRWrite(NSString *path, NSData *data, mode_t mode) {
    if (!data) return KRRemove(path);
    return [data writeToFile:path options:NSDataWritingAtomic error:nil] &&
           chmod(path.fileSystemRepresentation, mode) == 0;
}
static NSData *KRPlistData(NSString *binary, NSString *log) {
    NSDictionary *dict = @{@"Label": KRLabel, @"ProgramArguments": @[binary],
        @"RunAtLoad": @YES, @"KeepAlive": @YES, @"ProcessType": @"Background",
        @"StandardOutPath": log, @"StandardErrorPath": log};
    return [NSPropertyListSerialization dataWithPropertyList:dict format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}
static BOOL KRStop(KRRunner run, NSString *label) {
    int state = KRReadJob(run, label, NULL);
    if (state < 0) return NO;
    if (state == 0) return YES;
    int rc = run(@[@"bootout", KRJob(label)], NULL);
    return rc == 0 && KRReadJob(run, label, NULL) == 0;
}
static BOOL KRStart(KRRunner run, NSString *home) {
    return run(@[@"bootstrap", KRDomain(), KRPlist(home, KRLabel)], NULL) == 0 &&
           KRReadJob(run, KRLabel, NULL) == 1;
}
static NSDictionary *KRStatus(NSString *home, KRRunner run) {
    int pid = 0, legacyPid = 0;
    int state = KRReadJob(run, KRLabel, &pid), legacy = KRReadJob(run, KRLegacy, &legacyPid);
    BOOL installed = [[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLabel)] ||
                     [[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLegacy)] || state == 1 || legacy == 1;
    return @{@"known": @(state >= 0 && legacy >= 0), @"installed": @(installed),
             @"running": @(pid > 0 || legacyPid > 0), @"pid": @(pid > 0 ? pid : legacyPid),
             @"legacy": @(legacy == 1 || [[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLegacy)])};
}

/* The caller holds the service-management lock. Preserve previous configuration
 * on failed replacement; do not overwrite a job whose registration is unknown. */
static int KRInstall(NSString *home, NSString *source, KRRunner run) {
    if (!source.length || !source.isAbsolutePath) return -1;
    NSString *resolved = source.stringByResolvingSymlinksInPath;
    struct stat st;
    if (stat(resolved.fileSystemRepresentation, &st) != 0 || !S_ISREG(st.st_mode) ||
        access(resolved.fileSystemRepresentation, X_OK) != 0) return -1;
    NSData *binaryData = [NSData dataWithContentsOfFile:resolved];
    if (!binaryData.length) return -1;
    NSString *logs = [home stringByAppendingPathComponent:@"Library/Logs"];
    if (!KRDirectory(KRSupport(home)) || !KRDirectory(KRAgents(home)) || !KRDirectory(logs)) return -1;
    NSString *binary = KRBinary(home), *plist = KRPlist(home, KRLabel);
    NSString *log = [logs stringByAppendingPathComponent:@"keyrox-watchdog.log"];
    NSData *oldBinary = nil, *oldPlist = nil;
    mode_t binaryMode = 0755, plistMode = 0644;
    if (!KRSnapshot(binary, &oldBinary, &binaryMode) || !KRSnapshot(plist, &oldPlist, &plistMode)) return -1;
    NSData *plistData = KRPlistData(binary, log);
    if (!plistData) return -1;
    int previous = KRReadJob(run, KRLabel, NULL);
    int legacy = KRReadJob(run, KRLegacy, NULL);
    if (previous < 0 || legacy != 0 ||
        [[NSFileManager defaultManager] fileExistsAtPath:KRPlist(home, KRLegacy)]) {
        fprintf(stderr, "[-] Unknown service state or legacy Watchdog; uninstall legacy service explicitly first.\n");
        return -1;
    }
    if (previous == 1 && (!oldBinary || !oldPlist)) return -1;
    if (!KRStop(run, KRLabel)) return -1;
    if (KRWrite(binary, binaryData, 0755) && KRWrite(plist, plistData, 0644) && KRStart(run, home)) return 0;

    // Restore prior files and registration after a failed installation.
    if (!KRStop(run, KRLabel)) {
        fprintf(stderr, "[-] Installation failed; registration uncertain, files retained for diagnosis.\n");
        return -2;
    }
    BOOL restoredBinary = KRWrite(binary, oldBinary, binaryMode);
    BOOL restoredPlist = KRWrite(plist, oldPlist, plistMode);
    if (!restoredBinary || !restoredPlist || (previous == 1 && !KRStart(run, home))) {
        fprintf(stderr, "[-] Installation failed and rollback was incomplete.\n");
        return -2;
    }
    return -1;
}
static int KRUninstall(NSString *home, KRRunner run) {
    // Stop both exact, known labels before removing their registration files.
    if (!KRStop(run, KRLabel) || !KRStop(run, KRLegacy)) return -1;
    for (NSString *label in @[KRLabel, KRLegacy]) {
        NSString *path = KRPlist(home, label);
        NSData *data = nil; mode_t mode = 0;
        if (!KRSnapshot(path, &data, &mode) || !KRRemove(path)) return -1;
    }
    // Preserve binary, profiles and logs. A future install may reuse the directory.
    return 0;
}
static int KRWithLock(NSString *home, int (^operation)(void)) {
    if (getuid() == 0 || geteuid() != getuid() || !home.isAbsolutePath || !KRDirectory(KRSupport(home))) return -1;
    NSString *path = [KRSupport(home) stringByAppendingPathComponent:@"service.lock"];
    int fd = open(path.fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return -1;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_uid != getuid() ||
        flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); return -1; }
    int result = operation();
    close(fd);
    return result;
}

int keyrox_service_install(const char *source) {
    @autoreleasepool {
        NSString *home = NSHomeDirectory();
        NSString *path = source ? [[NSFileManager defaultManager] stringWithFileSystemRepresentation:source length:strlen(source)] : nil;
        return KRWithLock(home, ^int{ return KRInstall(home, path, ^int(NSArray *args, NSString **out){ return KRLaunchctl(args, out); }); });
    }
}
int keyrox_service_uninstall(void) {
    @autoreleasepool {
        NSString *home = NSHomeDirectory();
        return KRWithLock(home, ^int{ return KRUninstall(home, ^int(NSArray *args, NSString **out){ return KRLaunchctl(args, out); }); });
    }
}
NSDictionary *keyrox_service_status(void) {
    return KRStatus(NSHomeDirectory(), ^int(NSArray *args, NSString **out){ return KRLaunchctl(args, out); });
}
int keyrox_service_cli_install(void) {
    @autoreleasepool {
        char executable[PATH_MAX]; uint32_t size = sizeof(executable);
        if (_NSGetExecutablePath(executable, &size) != 0) return -1;
        NSString *path = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:executable length:strlen(executable)];
        NSString *sibling = [[path.stringByResolvingSymlinksInPath stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"keyrox-watchdog"];
        // No search through current directory or PATH. Prefer the matching CLI installation.
        if (access(sibling.fileSystemRepresentation, X_OK) != 0) {
            NSString *buildSibling = [[path.stringByResolvingSymlinksInPath stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"daemon/keyrox-watchdog"];
            sibling = access(buildSibling.fileSystemRepresentation, X_OK) == 0 ? buildSibling : @"/Applications/Keyrox.app/Contents/MacOS/keyrox-watchdog";
        }
        return keyrox_service_install(sibling.fileSystemRepresentation);
    }
}
