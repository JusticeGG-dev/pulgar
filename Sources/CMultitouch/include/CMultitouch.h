// Declaraciones privadas (no documentadas por Apple).
#pragma once
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>
#include <stdbool.h>

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;      // 1 fuera, 2-3 flotando, 4 apoya, 5 tocando, 6 levanta, 7 se va
    int32_t fingerID, handID;
    MTVector normalized; // 0..1, origen abajo-izquierda
    float zTotal;
    int32_t field9;
    float angle, majorAxis, minorAxis;
    MTVector absolute;
    int32_t field14, field15;
    float zDensity;
} MTTouch;
_Static_assert(sizeof(MTTouch) == 96, "MTTouch");

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int, double, int);

CFArrayRef MTDeviceCreateList(void);
bool MTDeviceIsBuiltIn(MTDeviceRef);
int MTDeviceGetFamilyID(MTDeviceRef, int *);
int MTDeviceGetDeviceID(MTDeviceRef, uint64_t *);
int MTDeviceGetSensorSurfaceDimensions(MTDeviceRef, int *, int *);
io_service_t MTDeviceGetService(MTDeviceRef);
void MTRegisterContactFrameCallback(MTDeviceRef, MTContactCallback);
void MTUnregisterContactFrameCallback(MTDeviceRef, MTContactCallback);
int MTDeviceStart(MTDeviceRef, int);
int MTDeviceStop(MTDeviceRef);

typedef struct __IOHIDEvent *IOHIDEventRefP;
IOHIDEventRefP CGEventCopyIOHIDEvent(CGEventRef);   // +1
uint64_t IOHIDEventGetSenderID(IOHIDEventRefP);
