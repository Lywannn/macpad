// Runtime-resolved shim over private CoreGraphics / SkyLight / CoreDisplay APIs.
// Nothing here links against a private symbol: functions come from dlsym, classes from
// NSClassFromString. If Apple removes an API, the call fails soft instead of the binary not launching.
#ifndef IPM_PRIVATE_DISPLAY_H
#define IPM_PRIVATE_DISPLAY_H

#include <stdbool.h>
#include <stdint.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

CF_ASSUME_NONNULL_BEGIN

typedef struct { bool virtualDisplay; bool configureEnabled; bool displayList; bool displayInfo; } IPMPrivateAPIStatus;
IPMPrivateAPIStatus IPMGetPrivateAPIStatus(void);

typedef struct { uint32_t widthPoints; uint32_t heightPoints; double refreshHz; } IPMModeSpec;

// Handle is retained (release with IPMVirtualDisplayRelease), or NULL on failure.
void *_Nullable IPMVirtualDisplayCreate(const char *name, uint32_t vendorID, uint32_t productID, uint32_t serial,
    double widthMM, double heightMM, uint32_t maxPixelsWide, uint32_t maxPixelsHigh, bool hiDPI,
    const IPMModeSpec *modes, int modeCount, CGDirectDisplayID *outDisplayID);
void IPMVirtualDisplayRelease(void *_Nullable handle);

// kCGErrorNotImplemented when the symbol is missing.
CGError IPMConfigureDisplayEnabled(CGDisplayConfigRef config, CGDirectDisplayID display, bool enabled);
// CGSGetDisplayList, without vendor 0 entries.
uint32_t IPMCopyAllDisplayIDs(CGDirectDisplayID *out, uint32_t max);
// CoreDisplay_DisplayCreateInfoDictionary (caller releases), NULL if unavailable.
CFDictionaryRef _Nullable IPMCopyDisplayInfo(CGDirectDisplayID display);

// MARK: Sidecar (IPMSidecar.m)

// SidecarCore and every class and selector used were found.
bool IPMSidecarAvailable(void);
// The iPads offered as a display now (caller releases): dictionaries with "id" (pairing UUID), "name" and "model".
// NULL when SidecarCore is unavailable.
CFArrayRef _Nullable IPMSidecarCopyDisplayDevices(void);
// The connected iPad, as above plus "exclusive" (CFBoolean), or NULL when none (caller releases).
CFDictionaryRef _Nullable IPMSidecarCopySession(void);
// code 0: done; otherwise the SidecarErrorDomain code, with a description. Always on the main queue.
typedef void (^IPMSidecarCompletion)(long code, CFStringRef _Nullable detail);
// transport: 0 lets SidecarCore pick, 2 is the cable. SidecarCore may never answer: the caller times out.
void IPMSidecarConnect(CFStringRef deviceID, bool exclusive, long transport, IPMSidecarCompletion completion);
// Ends the session with that iPad; answers 0 at once when it is not connected.
void IPMSidecarDisconnect(CFStringRef deviceID, IPMSidecarCompletion completion);
// An iPad is attached over USB (IORegistry "USB Product Name").
bool IPMUSBHasIPad(void);

CF_ASSUME_NONNULL_END
#endif
