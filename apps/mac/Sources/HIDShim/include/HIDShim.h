#ifndef HIDShim_h
#define HIDShim_h

// Declarations only: every function below is resolved at runtime with dlsym (see PrivateHID.swift),
// so a symbol missing on some macOS version disables mouse control instead of failing to launch.
// SPI shapes adapted from LinearMouse (MIT), Copyright (c) 2021-2026 LinearMouse.

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dispatch/dispatch.h>
// The SDK already declares IOHIDEventSystemClientRef and IOHIDServiceClientRef publicly; reuse
// them so Swift sees a single type (a second typedef in this module would be ambiguous in Swift).
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>

CF_ASSUME_NONNULL_BEGIN

typedef CFTypeRef IOHIDEventRef;

typedef void (^HIDShimServiceClientBlock)(void * _Nullable target, void * _Nullable refcon,
                                          IOHIDServiceClientRef service);

typedef IOHIDEventRef _Nullable (*HIDShimCGEventCopyIOHIDEventFn)(CGEventRef event);
typedef uint64_t (*HIDShimIOHIDEventGetSenderIDFn)(IOHIDEventRef event);
typedef IOHIDEventSystemClientRef _Nullable (*HIDShimIOHIDEventSystemClientCreateFn)(CFAllocatorRef _Nullable allocator);
typedef CFArrayRef _Nullable (*HIDShimIOHIDEventSystemClientCopyServicesFn)(IOHIDEventSystemClientRef client);
typedef void (*HIDShimIOHIDEventSystemClientSetMatchingFn)(IOHIDEventSystemClientRef client,
                                                           CFDictionaryRef _Nullable matching);
typedef void (*HIDShimIOHIDEventSystemClientSetMatchingMultipleFn)(IOHIDEventSystemClientRef client,
                                                                   CFArrayRef _Nullable matching);
typedef void (*HIDShimIOHIDEventSystemClientScheduleWithDispatchQueueFn)(IOHIDEventSystemClientRef client,
                                                                         dispatch_queue_t queue);
typedef void (*HIDShimIOHIDEventSystemClientRegisterDeviceMatchingBlockFn)(IOHIDEventSystemClientRef client,
                                                                           HIDShimServiceClientBlock block,
                                                                           void * _Nullable target,
                                                                           void * _Nullable refcon);
typedef void (*HIDShimIOHIDServiceClientRegisterRemovalBlockFn)(IOHIDServiceClientRef service,
                                                                HIDShimServiceClientBlock block,
                                                                void * _Nullable target,
                                                                void * _Nullable refcon);
typedef CFTypeRef _Nullable (*HIDShimIOHIDServiceClientCopyPropertyFn)(IOHIDServiceClientRef service, CFStringRef key);
typedef Boolean (*HIDShimIOHIDServiceClientSetPropertyFn)(IOHIDServiceClientRef service, CFStringRef key,
                                                          CFTypeRef property);
typedef CFTypeRef _Nullable (*HIDShimIOHIDServiceClientGetRegistryIDFn)(IOHIDServiceClientRef service);

CF_ASSUME_NONNULL_END

#endif
