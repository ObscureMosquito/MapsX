#import <Foundation/Foundation.h>
#import <malloc/malloc.h>
#import <substrate.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import "GEOShieldMappingManager.h"

typedef struct PointsStruct {
	unsigned x;
	unsigned y;
} PointsStruct;


typedef struct {
	int list;
	unsigned count;
	unsigned size;
} SCD_Struct_VK106;

typedef struct {
	CGPoint origin;
	CGPoint size;
} SCD_Struct_VK63;

// @interface VKPShieldIndex : NSObject
// -(id)entries;
// @end

struct GEOAttributePair {
    unsigned int key;
    int value;
};

struct GEOStyleAttributes {
    void *isa;
    struct GEOAttributePair v[16];
};

struct GEOPOI {
    void *tile;
    char *label;
    unsigned int f3, f4, f5, f6, f7;
    unsigned long long featureID;
    char f9;
    unsigned long long secondID;
    float minZoom;
    struct GEOStyleAttributes *styleAttributes;
    int f13;
    float x, y;
    unsigned char b0, b1, b2;
};

@interface GEOVectorTile : NSObject
- (struct GEOPOI *)pois;
- (unsigned int)poisCount;
@end

static NSMutableDictionary *landmarkValues = nil;

static void ReachabilityCallback(SCNetworkReachabilityRef target,
                                  SCNetworkReachabilityFlags flags,
                                  void *info) {
    BOOL reachable = (flags & kSCNetworkReachabilityFlagsReachable) &&
                      !(flags & kSCNetworkReachabilityFlagsConnectionRequired);

    if (reachable) {
        [GEOShieldMappingManager cacheToFile];
    }
}

static SCNetworkReachabilityRef reachabilityRef;

%hook GEOResourceManifestServer 

-(id)init {
    reachabilityRef = SCNetworkReachabilityCreateWithName(NULL, "www.apple.com");

    SCNetworkReachabilityContext context = {0, NULL, NULL, NULL, NULL};
    SCNetworkReachabilitySetCallback(reachabilityRef, ReachabilityCallback, &context);
    SCNetworkReachabilityScheduleWithRunLoop(reachabilityRef, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    return %orig;
}

%end

// %hook VKPShieldIndex

// -(id)addEntries:(id)entries {
//     [GEOShieldMappingManager initForUse];
//     return %orig;
// }

// -(id)artworkIdentifierForShieldType:(int)shieldType
// {
//     int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
//     if (newShieldID == 0) return %orig;
//     return %orig(newShieldID);
// }

// // iOS 7
// -(id)artworkIdentifierForShieldType:(int)shieldType textSpecificIdentifiers:(void **)textSpecificIdentifiers {
//     int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
//     if (newShieldID == 0) return %orig;
//     return %orig(newShieldID, textSpecificIdentifiers);
// }

// %end

%hook VKShieldManager
-(id)init {
    [GEOShieldMappingManager initForUse];
    return %orig;
}

// iOS 6
-(id)artworkForShieldType:(int)shieldType textLength:(NSUInteger)textLen contentScale:(CGFloat)contentScale resourceNames:(id)resourceNames style:(id)style mode:(NSInteger)mode numberOfLines:(NSUInteger)numOfLines {
    // NSLog(@"shield type -> %i", shieldType);
    int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
    if (newShieldID == 0) return %orig;
    return %orig(newShieldID, textLen, contentScale, resourceNames, style, mode, numOfLines);
}

-(id)artworkForShieldType:(int)shieldType textLength:(NSUInteger)textLen contentScale:(CGFloat)contentScale resourceNames:(id)resourceNames style:(id)style mode:(NSInteger)mode {
    // NSLog(@"shield type -> %i", shieldType);
    int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
    if (newShieldID == 0) return %orig;
    return %orig(newShieldID, textLen, contentScale, resourceNames, style, mode);
}

/// iOS 7
- (id)artworkForShieldType:(int)shieldType textLength:(NSUInteger)textLen contentScale:(CGFloat)contentScale resourceNames:(id)resourceNames style:(id)style size:(NSInteger)size idiom:(NSInteger)idiom numberOfLines:(NSUInteger)numberOfLines {
    // NSLog(@"shield type -> %i", shieldType);
    int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
    if (newShieldID == 0) return %orig;
    // NSLog(@"[MapsX] aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    return %orig(newShieldID, textLen, contentScale, resourceNames, style, size, idiom, numberOfLines);
}

-(id)artworkForShieldType:(int)shieldType textLength:(NSUInteger)textLen contentScale:(CGFloat)contentScale size:(NSUInteger)size idiom:(NSUInteger)idiom mapRect:(SCD_Struct_VK63)mapRect {
    // NSLog(@"shield type -> %i", shieldType);
    int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
    if (newShieldID == 0) return %orig;
    return %orig(newShieldID, textLen, contentScale, size, idiom, mapRect);
}

-(id)artworkForShieldType:(int)shieldType textLength:(NSUInteger)textLen contentScale:(CGFloat)contentScale size:(NSUInteger)size idiom:(NSUInteger)idiom {
    // NSLog(@"shield type -> %i", shieldType);
    int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
    if (newShieldID == 0) return %orig;
    return %orig(newShieldID, textLen, contentScale, size, idiom);
}
%end

%hook VKIconManager 

// iOS 6
-(id)iconForFeatureID:(uint64_t)featureId withResourceNames:(id)resourceNames style:(void*)style {
    NSNumber *value = [landmarkValues objectForKey:[NSNumber numberWithUnsignedLongLong:featureId]];
    if (!value) return %orig;
    return %orig([value unsignedLongLongValue], resourceNames, style);
}

/// iOS 7
-(id)artworkForFeatureID:(uint64_t)featureId withResourceNames:(id)resourceNames style:(void*)style contentScale:(CGFloat)contentScale {
    NSNumber *value = [landmarkValues objectForKey:[NSNumber numberWithUnsignedLongLong:featureId]];
    if (!value) return %orig;
    return %orig([value unsignedLongLongValue], resourceNames, style, contentScale);
}

// -(id)artworkForShieldType:(int)shieldType textLength:(unsigned)textLen contentScale:(float)contentScale resourceNames:(id)resourceNames style:(id)style mode:(int)mode {
//     int newShieldID = [[GEOShieldMappingManager sharedManager] translateShieldMap:shieldType];
//     if (newShieldID == 0) return %orig;

//     return %orig(newShieldID, textLen, contentScale, resourceNames, style, mode);
// }

%end

// read the custom landmark icon ids from the tile, if present. ios 8 and later use this approach. apple maps now puts something else in the field that ios 6/7 look for to get the id.
%hook GEOVectorTile

- (char)_readPois:(void *)chapters {
    char ok = %orig;
    if (!landmarkValues) landmarkValues = [[NSMutableDictionary alloc] init];
    size_t stride = (kCFCoreFoundationVersionNumber < 847.20) ? 0x48 : 0x4c;
    char *base = (char *)[self pois];
    if (!base) return ok;
    for (unsigned int i = 0; i < [self poisCount]; i++) {
        struct GEOPOI *poi = (struct GEOPOI *)(base + i * stride);
        struct GEOStyleAttributes *attrs = poi->styleAttributes;
        if (!attrs) continue;
        for (int k = 0; k < 16; k++) {
            if (attrs->v[k].key == 47) [landmarkValues setObject:[NSNumber numberWithInt:attrs->v[k].value] forKey:[NSNumber numberWithUnsignedLongLong:poi->featureID]];
        }
    }
    return ok;
}

%end