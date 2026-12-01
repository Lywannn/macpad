// Throwaway Sidecar diagnostic tool (SP5/SP6). `devices` and `watch` are read-only; `connect` and
// `disconnect` start or end a Sidecar session. Build:
//   clang -fobjc-arc -framework Foundation -framework CoreGraphics spikes/sidecar-spike/sidecar-spike.m -o <out>
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>
#import <unistd.h>

static const uint32_t kAppleVendor = 0x6161706C;   // 'aapl'
static const uint32_t kIPadProduct = 0x69506164;   // 'iPad'
static CFAbsoluteTime t0;

static void logf_(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void logf_(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    printf("[%7.3f] %s\n", CFAbsoluteTimeGetCurrent() - t0, s.UTF8String);
    fflush(stdout);
}

static id msg0(id target, const char *sel) {
    SEL s = sel_registerName(sel);
    if (![target respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(target, s);
}

static id manager(void) {
    if (!dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_LAZY)) {
        logf_(@"dlopen failed: %s", dlerror()); exit(3);
    }
    Class M = NSClassFromString(@"SidecarDisplayManager");
    if (!M) { logf_(@"SidecarDisplayManager missing"); exit(3); }
    return msg0(M, "sharedManager");
}

/// Sidecar displays in the online list: (id, active, main).
static NSArray<NSString *> *sidecarDisplays(void) {
    CGDirectDisplayID ids[32]; uint32_t n = 0;
    CGGetOnlineDisplayList(32, ids, &n);
    NSMutableArray *out = [NSMutableArray array];
    for (uint32_t i = 0; i < n; i++) {
        CGDirectDisplayID d = ids[i];
        if (CGDisplayVendorNumber(d) == kAppleVendor && CGDisplayModelNumber(d) == kIPadProduct) {
            CGRect b = CGDisplayBounds(d);
            [out addObject:[NSString stringWithFormat:@"id=%u active=%d main=%d %.0fx%.0f@(%.0f,%.0f)", d,
                            CGDisplayIsActive(d), CGDisplayIsMain(d), b.size.width, b.size.height, b.origin.x, b.origin.y]];
        }
    }
    return out;
}

static NSString *onlineSummary(void) {
    CGDirectDisplayID ids[32]; uint32_t n = 0;
    CGGetOnlineDisplayList(32, ids, &n);
    NSMutableArray *parts = [NSMutableArray array];
    for (uint32_t i = 0; i < n; i++)
        [parts addObject:[NSString stringWithFormat:@"%u%s%s", ids[i], CGDisplayIsActive(ids[i]) ? "" : "(inactive)",
                          CGDisplayIsMain(ids[i]) ? "*" : ""]];
    return [parts componentsJoinedByString:@" "];
}

static NSString *describeDevice(id d) {
    unsigned long status = ((unsigned long (*)(id, SEL))objc_msgSend)(d, sel_registerName("status"));
    NSUUID *ident = msg0(d, "identifier");
    // The identifier is the stable key `ipadmode setup` will store; it is a local pairing UUID, not a serial.
    return [NSString stringWithFormat:@"model=%@ typeId=%@ identifier=%@ status=0x%lx",
            msg0(d, "model"), msg0(d, "deviceTypeIdentifier"), ident.UUIDString, status];
}

static NSString *describeConfig(id c) {
    if (!c) return @"(nil)";
    long transport = ((long (*)(id, SEL))objc_msgSend)(c, sel_registerName("transport"));
    CGSize size = ((CGSize (*)(id, SEL))objc_msgSend)(c, sel_registerName("size"));
    double scale = ((double (*)(id, SEL))objc_msgSend)(c, sel_registerName("scale"));
    return [NSString stringWithFormat:@"transport=%ld exclusive=%@ dataLink=%@ displayID=%@ size=%.0fx%.0f scale=%.1f "
            "rtcp=%@ rtcpTimeout=%@ sidebar=%@ touchbar=%@ hdr=%@ service=%@",
            transport, msg0(c, "configureDisplayExclusiveMode"), msg0(c, "dataLink"), msg0(c, "displayID"),
            size.width, size.height, scale, msg0(c, "rtcp"), msg0(c, "rtcpTimeoutInterval"), msg0(c, "showSideBar"),
            msg0(c, "showTouchBar"), msg0(c, "hdr"), msg0(c, "service")];
}

static id pickDevice(id m) {
    NSArray *devs = msg0(m, "devices");
    for (id d in devs)
        if (((BOOL (*)(id, SEL))objc_msgSend)(d, sel_registerName("offersAdditionalDisplay"))) return d;
    return nil;
}

static void spin(double seconds, BOOL (^until)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        if (until && until()) return;
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
}

static void watchGeneration(void) {
    int token = 0;
    const char *name = [[NSString stringWithFormat:@"user.uid.%u.com.apple.sidecar-display-agent.connection-generation",
                         getuid()] UTF8String];
    notify_register_dispatch(name, &token, dispatch_get_main_queue(), ^(int tok) {
        uint64_t state = 0; notify_get_state(tok, &state);
        logf_(@"notify connection-generation state=0x%llx | online: %@ | sidecar: %@", state, onlineSummary(),
              sidecarDisplays());
    });
}

static NSString *errString(NSError *e) {
    return e ? [NSString stringWithFormat:@"%@ %ld %@", e.domain, (long)e.code, e.localizedDescription] : @"nil";
}

static void cmdDevices(void) {
    id m = manager();
    for (id d in msg0(m, "devices")) {
        logf_(@"device %@", describeDevice(d));
        id cfg = ((id (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("configForDevice:"), d);
        logf_(@"  configForDevice: %@", describeConfig(cfg));
    }
    for (id d in msg0(m, "connectedDevices")) logf_(@"connected %@", describeDevice(d));
    logf_(@"online: %@ | sidecar: %@", onlineSummary(), sidecarDisplays());
}

static void cmdConnect(NSArray<NSString *> *a) {
    id m = manager();
    id dev = pickDevice(m);
    if (!dev) { logf_(@"no device offers an additional display (iPad asleep, locked, or away?)"); exit(4); }
    logf_(@"device %@", describeDevice(dev));
    BOOL useConfig = [a containsObject:@"--exclusive"] || [a containsObject:@"--transport"];
    __block BOOL done = NO;
    __block NSError *result = nil;
    watchGeneration();
    void (^completion)(NSError *) = ^(NSError *e) { result = e; done = YES; logf_(@"completion error=%@", errString(e)); };
    if (useConfig) {
        id cfg = [[NSClassFromString(@"SidecarDisplayConfig") alloc] init];
        ((void (*)(id, SEL, id))objc_msgSend)(cfg, sel_registerName("setDevice:"), dev);
        NSUInteger ti = [a indexOfObject:@"--transport"];
        if (ti != NSNotFound && ti + 1 < a.count)
            ((void (*)(id, SEL, long))objc_msgSend)(cfg, sel_registerName("setTransport:"), a[ti + 1].integerValue);
        if ([a containsObject:@"--exclusive"])
            ((void (*)(id, SEL, id))objc_msgSend)(cfg, sel_registerName("setConfigureDisplayExclusiveMode:"), @YES);
        logf_(@"connect withConfig: %@", describeConfig(cfg));
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(m, sel_registerName("connectToDevice:withConfig:completion:"),
                                                      dev, cfg, completion);
    } else {
        logf_(@"connect (default config)");
        ((void (*)(id, SEL, id, id))objc_msgSend)(m, sel_registerName("connectToDevice:completion:"), dev, completion);
    }
    spin(30, ^BOOL { return done; });
    if (!done) logf_(@"TIMEOUT: no completion within 30 s");
    spin(10, ^BOOL { return sidecarDisplays().count > 0 && [sidecarDisplays().firstObject containsString:@"active=1"]; });
    logf_(@"after connect | online: %@ | sidecar: %@", onlineSummary(), sidecarDisplays());
    id cfg = ((id (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("configForDevice:"), dev);
    logf_(@"configForDevice: %@", describeConfig(cfg));
    exit(result ? 1 : 0);
}

static void cmdDisconnect(void) {
    id m = manager();
    NSArray *connected = msg0(m, "connectedDevices");
    if (connected.count == 0) { logf_(@"nothing connected"); return; }
    watchGeneration();
    __block BOOL done = NO;
    ((void (*)(id, SEL, id, id))objc_msgSend)(m, sel_registerName("disconnectFromDevice:completion:"), connected.firstObject,
                                              ^(NSError *e) { done = YES; logf_(@"completion error=%@", errString(e)); });
    spin(20, ^BOOL { return done; });
    if (!done) logf_(@"TIMEOUT: no completion within 20 s");
    spin(5, ^BOOL { return sidecarDisplays().count == 0; });
    logf_(@"after disconnect | online: %@ | sidecar: %@", onlineSummary(), sidecarDisplays());
}

/// Read-only: prints every connection-generation bump and every display reconfiguration for S seconds.
static void displayChanged(CGDirectDisplayID d, CGDisplayChangeSummaryFlags f, void *ctx) {
    if (f & kCGDisplayBeginConfigurationFlag) return;
    logf_(@"reconfig display %u flags=0x%x | online: %@", d, f, onlineSummary());
}
static void cmdWatch(NSArray<NSString *> *a) {
    double secs = a.count ? a[0].doubleValue : 60;
    manager();
    watchGeneration();
    CGDisplayRegisterReconfigurationCallback(displayChanged, NULL);
    logf_(@"watching %.0f s | online: %@ | sidecar: %@", secs, onlineSummary(), sidecarDisplays());
    spin(secs, nil);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        t0 = CFAbsoluteTimeGetCurrent();
        alarm(600);
        NSMutableArray *args = [NSMutableArray array];
        for (int i = 1; i < argc; i++) [args addObject:@(argv[i])];
        NSString *cmd = args.firstObject;
        NSArray *rest = args.count > 1 ? [args subarrayWithRange:NSMakeRange(1, args.count - 1)] : @[];
        if ([cmd isEqual:@"devices"]) cmdDevices();
        else if ([cmd isEqual:@"connect"]) cmdConnect(rest);
        else if ([cmd isEqual:@"disconnect"]) cmdDisconnect();
        else if ([cmd isEqual:@"watch"]) cmdWatch(rest);
        else { fprintf(stderr, "usage: sidecar-spike devices | watch [S] | connect [--transport N] [--exclusive] | disconnect\n"); return 2; }
    }
    return 0;
}
