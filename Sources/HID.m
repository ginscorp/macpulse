// Read-only temperature service. Private API is optional and loaded dynamically.
// ABI reference: Stats / MenuMeters; Stats MIT notice distributed with the app.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
typedef CFTypeRef (*CreateClient)(CFAllocatorRef);
typedef int (*SetMatching)(CFTypeRef,CFDictionaryRef);
typedef CFArrayRef (*CopyServices)(CFTypeRef);
typedef CFTypeRef (*CopyEvent)(CFTypeRef,int64_t,int32_t,int64_t);
typedef CFTypeRef (*CopyProperty)(CFTypeRef,CFStringRef);
typedef double (*FloatValue)(CFTypeRef,int32_t);
static CFTypeRef client;
static CFArrayRef services;
static NSTimeInterval discovered;
static void *library;
static CreateClient createClient;
static SetMatching setMatching;
static CopyServices copyServices;
static CopyEvent copyEvent;
static CopyProperty copyProperty;
static FloatValue floatValue;
void MPResetTemperatures(void) {
    if (services) { CFRelease(services); services=NULL; }
    if (client) { CFRelease(client); client=NULL; }
    discovered=0;
}
CFDictionaryRef MPCopyTemperatures(void) {
    @autoreleasepool {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            library=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY|RTLD_LOCAL);
            if (!library) return;
            createClient=(CreateClient)dlsym(library,"IOHIDEventSystemClientCreate");
            setMatching=(SetMatching)dlsym(library,"IOHIDEventSystemClientSetMatching");
            copyServices=(CopyServices)dlsym(library,"IOHIDEventSystemClientCopyServices");
            copyEvent=(CopyEvent)dlsym(library,"IOHIDServiceClientCopyEvent");
            copyProperty=(CopyProperty)dlsym(library,"IOHIDServiceClientCopyProperty");
            floatValue=(FloatValue)dlsym(library,"IOHIDEventGetFloatValue");
        });
        NSMutableDictionary *result=[NSMutableDictionary dictionary];
        if (!createClient || !setMatching || !copyServices || !copyEvent || !copyProperty || !floatValue) return CFBridgingRetain(result);
        if (!client) {
            client=createClient(kCFAllocatorDefault);
            if (!client) return CFBridgingRetain(result);
            // Match only Apple's temperature devices, never input/keyboard events.
            setMatching(client,(__bridge CFDictionaryRef)@{@"PrimaryUsagePage":@0xff00,@"PrimaryUsage":@5});
        }
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if (!services || now-discovered>=60) {
            if (services) CFRelease(services);
            services=copyServices(client);discovered=now;
        }
        if (!services) return CFBridgingRetain(result);
        CFIndex count=MIN(CFArrayGetCount(services),128);
        for (CFIndex i=0;i<count;i++) {
            CFTypeRef service=CFArrayGetValueAtIndex(services,i);
            CFTypeRef rawName=copyProperty(service,CFSTR("Product"));
            CFTypeRef event=copyEvent(service,15,0,0);
            if (rawName && CFGetTypeID(rawName)==CFStringGetTypeID() && event) {
                NSString *name=(__bridge NSString*)rawName;
                double value=floatValue(event,15<<16);
                if (name.length>0 && name.length<=128 && isfinite(value) && value>0 && value<=130) result[name]=@(value);
            }
            if (event) CFRelease(event);
            if (rawName) CFRelease(rawName);
        }
        return CFBridgingRetain(result);
    }
}
