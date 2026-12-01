// Runtime-resolved shim over the private SidecarCore framework (spec §5.3, SP5/SP6). Nothing links against it:
// the framework is dlopen'ed and every class and selector is checked before use, so a missing API fails soft.
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "IPMPrivateDisplay.h"

#if !__has_feature(objc_arc)
#error "IPMSidecar.m needs ARC"
#endif

static NSString *const IPMSidecarCorePath = @"/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore";

static BOOL ipmResponds(Class c, BOOL instance, NSArray<NSString *> *sels) {
    for (NSString *n in sels) {
        SEL s = NSSelectorFromString(n);
        if (instance ? ![c instancesRespondToSelector:s] : ![c respondsToSelector:s]) return NO;
    }
    return YES;
}

/// Every class and selector the functions below send, checked once.
static BOOL ipmSidecarResolved(void) {
    static BOOL ok; static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!dlopen(IPMSidecarCorePath.fileSystemRepresentation, RTLD_LAZY)) return;
        Class m = NSClassFromString(@"SidecarDisplayManager");
        Class d = NSClassFromString(@"SidecarDevice");
        Class c = NSClassFromString(@"SidecarDisplayConfig");
        ok = m && d && c
            && ipmResponds(m, NO, @[@"sharedManager"])
            && ipmResponds(m, YES, @[@"devices", @"connectedDevices", @"configForDevice:",
                                     @"connectToDevice:withConfig:completion:", @"disconnectFromDevice:completion:"])
            && ipmResponds(d, YES, @[@"identifier", @"name", @"model", @"offersAdditionalDisplay"])
            && ipmResponds(c, YES, @[@"setDevice:", @"setTransport:", @"setConfigureDisplayExclusiveMode:",
                                     @"configureDisplayExclusiveMode"]);
    });
    return ok;
}

static id ipmManager(void) {
    if (!ipmSidecarResolved()) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"SidecarDisplayManager"), sel_registerName("sharedManager"));
}

static NSString *ipmDeviceID(id device) {
    NSUUID *uuid = ((id (*)(id, SEL))objc_msgSend)(device, sel_registerName("identifier"));
    return [uuid isKindOfClass:[NSUUID class]] ? uuid.UUIDString : nil;
}

static NSDictionary *ipmDescribe(id device) {
    NSString *ident = ipmDeviceID(device);
    if (!ident) return nil;
    NSString *name = ((id (*)(id, SEL))objc_msgSend)(device, sel_registerName("name"));
    NSString *model = ((id (*)(id, SEL))objc_msgSend)(device, sel_registerName("model"));
    return @{@"id": ident, @"name": [name isKindOfClass:[NSString class]] ? name : @"iPad",
             @"model": [model isKindOfClass:[NSString class]] ? model : @""};
}

static id ipmFind(NSArray *devices, NSString *ident) {
    for (id d in devices)
        if ([ipmDeviceID(d) caseInsensitiveCompare:ident] == NSOrderedSame) return d;
    return nil;
}

bool IPMSidecarAvailable(void) {
    return ipmSidecarResolved();
}

CFArrayRef IPMSidecarCopyDisplayDevices(void) {
    @autoreleasepool { @try {
        id m = ipmManager();
        if (!m) return NULL;
        NSMutableArray *out = [NSMutableArray array];
        for (id d in ((id (*)(id, SEL))objc_msgSend)(m, sel_registerName("devices"))) {
            if (!((BOOL (*)(id, SEL))objc_msgSend)(d, sel_registerName("offersAdditionalDisplay"))) continue;
            NSDictionary *entry = ipmDescribe(d);
            if (entry) [out addObject:entry];
        }
        return (CFArrayRef)CFBridgingRetain(out);
    } @catch (NSException *e) { return NULL; } }
}

CFDictionaryRef IPMSidecarCopySession(void) {
    @autoreleasepool { @try {
        id m = ipmManager();
        if (!m) return NULL;
        NSArray *connected = ((id (*)(id, SEL))objc_msgSend)(m, sel_registerName("connectedDevices"));
        id device = connected.firstObject;
        if (!device) return NULL;
        NSMutableDictionary *entry = [ipmDescribe(device) mutableCopy];
        if (!entry) return NULL;
        id config = ((id (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("configForDevice:"), device);
        NSNumber *exclusive = ((id (*)(id, SEL))objc_msgSend)(config, sel_registerName("configureDisplayExclusiveMode"));
        entry[@"exclusive"] = @([exclusive isKindOfClass:[NSNumber class]] && exclusive.boolValue);
        return (CFDictionaryRef)CFBridgingRetain(entry);
    } @catch (NSException *e) { return NULL; } }
}

/// SidecarCore answers on a queue of its own; the answer is handed to the main queue.
static void ipmAnswer(IPMSidecarCompletion completion, NSError *error) {
    long code = error ? (error.code != 0 ? (long)error.code : -1) : 0;
    NSString *detail = error ? [NSString stringWithFormat:@"%@ %ld %@", error.domain, (long)error.code,
                                error.localizedDescription] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(code, (__bridge CFStringRef)detail); });
}

void IPMSidecarConnect(CFStringRef deviceID, bool exclusive, long transport, IPMSidecarCompletion completion) {
    @autoreleasepool { @try {
        id m = ipmManager();
        id device = m ? ipmFind(((id (*)(id, SEL))objc_msgSend)(m, sel_registerName("devices")),
                                (__bridge NSString *)deviceID) : nil;
        if (!device) {
            ipmAnswer(completion, [NSError errorWithDomain:@"ipadmode" code:-2
                                                  userInfo:@{NSLocalizedDescriptionKey: @"iPad not offered by SidecarCore"}]);
            return;
        }
        id config = [[NSClassFromString(@"SidecarDisplayConfig") alloc] init];
        ((void (*)(id, SEL, id))objc_msgSend)(config, sel_registerName("setDevice:"), device);
        ((void (*)(id, SEL, long))objc_msgSend)(config, sel_registerName("setTransport:"), transport);
        if (exclusive)
            ((void (*)(id, SEL, id))objc_msgSend)(config, sel_registerName("setConfigureDisplayExclusiveMode:"), @YES);
        void (^done)(NSError *) = ^(NSError *error) { ipmAnswer(completion, error); };
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(m, sel_registerName("connectToDevice:withConfig:completion:"),
                                                      device, config, done);
    } @catch (NSException *e) {
        ipmAnswer(completion, [NSError errorWithDomain:@"ipadmode" code:-3
                                              userInfo:@{NSLocalizedDescriptionKey: e.reason ?: e.name}]);
    } }
}

void IPMSidecarDisconnect(CFStringRef deviceID, IPMSidecarCompletion completion) {
    @autoreleasepool { @try {
        id m = ipmManager();
        id device = m ? ipmFind(((id (*)(id, SEL))objc_msgSend)(m, sel_registerName("connectedDevices")),
                                (__bridge NSString *)deviceID) : nil;
        if (!device) {
            ipmAnswer(completion, nil);   // nothing connected: already ended
            return;
        }
        void (^done)(NSError *) = ^(NSError *error) { ipmAnswer(completion, error); };
        ((void (*)(id, SEL, id, id))objc_msgSend)(m, sel_registerName("disconnectFromDevice:completion:"), device, done);
    } @catch (NSException *e) {
        ipmAnswer(completion, [NSError errorWithDomain:@"ipadmode" code:-3
                                              userInfo:@{NSLocalizedDescriptionKey: e.reason ?: e.name}]);
    } }
}

bool IPMUSBHasIPad(void) {
    io_iterator_t it = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) != KERN_SUCCESS)
        return false;
    bool found = false;
    io_object_t service;
    while (!found && (service = IOIteratorNext(it))) {
        CFTypeRef name = IORegistryEntryCreateCFProperty(service, CFSTR("USB Product Name"), kCFAllocatorDefault, 0);
        if (name) {
            found = CFGetTypeID(name) == CFStringGetTypeID() && CFStringHasPrefix((CFStringRef)name, CFSTR("iPad"));
            CFRelease(name);
        }
        IOObjectRelease(service);
    }
    IOObjectRelease(it);
    return found;
}
