#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface MNGuidanceSignsDisplay : NSObject
- (void)setCurrentRoadDescription:(NSString *)description;
- (void)setCurrentRoadDescriptionIsUnreliable:(BOOL)unreliable;
@end

@interface GEONameInfo : NSObject
- (NSString *)name;
@end

@interface GEONameInfoList : NSObject
- (NSArray *)nameInfos;
@end

@interface GEOStep : NSObject
- (NSArray *)signposts;
- (NSArray *)maneuverNames;
@end

@interface GEORoute : NSObject
- (NSArray *)steps;
@end

@interface VKAttributedRoute : NSObject
- (GEORoute *)geoRoute;
@end

@interface VKAttributedRouteMatch : NSObject
- (unsigned int)stepIndex;
- (VKAttributedRoute *)route;
@end

@interface MNLocation : NSObject
- (VKAttributedRouteMatch *)routeMatch;
- (id)rawLocation;
@end

@interface VKMapMatch : NSObject
- (NSString *)featureName;
@end

@interface VKMapMatcher : NSObject
- (VKMapMatch *)matchLocation:(id)location;
@end

@interface MNMapMatcher : NSObject
- (VKMapMatcher *)roadMatcher;
@end

@interface MNNavigator : NSObject
- (MNLocation *)lastMatchedLocation;
- (MNMapMatcher *)mapMatcher;
@end

@interface MNNavViewController : NSObject
- (MNGuidanceSignsDisplay *)guidanceDisplay;
- (MNNavigator *)navigator;
@end

@interface VKPolylineOverlayPainter : NSObject
- (GEORoute *)route;
@end

@interface VKLabelNavSupport : NSObject
- (VKPolylineOverlayPainter *)route;
@end

static unsigned int currentStepIndex = 0;

// the tile data doesn't usually carry a road name, so get it from the current route step instead
static NSString *roadNameFromRouteStep(MNNavigator *navigator) {
    VKAttributedRouteMatch *match = [[navigator lastMatchedLocation] routeMatch];
    if (!match) return nil;
    unsigned int stepIndex = [match stepIndex];
    if (stepIndex == 0) return nil;
    GEORoute *geoRoute = [[match route] geoRoute];
    NSArray *steps = [geoRoute steps];
    if (!steps || stepIndex-1 >= steps.count) return nil;
    GEOStep *step = steps[stepIndex-1];
    GEONameInfo *signpost = [step signposts].firstObject;
    if (signpost.name.length) return signpost.name;
    GEONameInfoList *nameList = [step maneuverNames].firstObject;
    GEONameInfo *nameInfo = nameList.nameInfos.firstObject;
    if (nameInfo.name.length) return nameInfo.name;
    return nil;
}

__attribute__((unused))
static BOOL routeHasRoadName(GEORoute *route, NSString *name) {
    if (!name.length || currentStepIndex == 0) return NO;
    NSArray *steps = [route steps];
    for (NSUInteger i = currentStepIndex - 1; i < steps.count; i++) {
        GEOStep *step = steps[i];
        for (GEONameInfo *signpost in [step signposts]) {
            if ([signpost.name isEqualToString:name]) return YES;
        }
        for (GEONameInfoList *nameList in [step maneuverNames]) {
            for (GEONameInfo *nameInfo in nameList.nameInfos) {
                if ([nameInfo.name isEqualToString:name]) return YES;
            }
        }
    }
    return NO;
}

%group DrivingViewPatches
%hook VKMapModel

- (int)tileStyleForMapLayer:(unsigned int)layer {
    int s = %orig;
    if (s == 18) return 20; // style 18 is no longer available on the server. this is for the road name balloons. style 20 works fine for this.
    return s;
}

- (void)configureTileSources { // disabling the realistic tiles, so it just displays the regular tiles. this stops it from transitioning to the dead tiles, rather than actually patching it.
    Ivar ivar = class_getInstanceVariable(object_getClass(self), "_activeMapLayers");
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (type && strchr(type + 1, '[')) {
        int layerCount = atoi(strchr(type + 1, '[') + 1); // cause for some reason on 6.1.3 there's 27 layers now instead of 26 on 6.1.2 and prob earlier
        for (int mode = 0; mode < 3; mode++) {
            char *layers = (char *)(__bridge void *)self + ivar_getOffset(ivar) + mode * layerCount;
            if (layers[10]) layers[2] = layers[6] = layers[8] = layers[9] = 1;
        }
    }
    %orig;
}

// this originally stops the tiles from downloading in driving view. this probably also explains why it makes a bunch of style 18 requests before i even start the route. it's pre-downloading all the tiles along the route. this could work!
- (BOOL)tileProviderMayUseNetwork:(id)provider {
    return YES;
}

%end

%hook VKTileProvider

- (void)setTileSource:(id)source forMapLayer:(unsigned int)layer optional:(BOOL)optional {
    %orig(source, layer, layer == 2048 ? YES : optional); // make 2048 optional cause its the realistic layer, no longer on the server. a tile won't show at all until all the required layers have loaded in.
}

%end

%hook MNNavViewController

- (void)_updateGuidanceRoadDescription:(NSString *)description locationIsUnreliable:(BOOL)unreliable { // current street name fails to display because the alpha is 0, making the banner invisible. did some tracing and found that this function dictates that.
    %orig;
    currentStepIndex = [[[[self navigator] lastMatchedLocation] routeMatch] stepIndex];
    if (unreliable) return;
    // fall back to the road under the current location (to account for cases when the street name changes while you're driving), then the route step name if it can't do that, since the route match doesn't carry a road name anymore
    NSString *roadName = description;
    if (!roadName.length && !unreliable) {
        MNNavigator *navigator = [self navigator];
        roadName = [[[navigator mapMatcher] roadMatcher] matchLocation:[[navigator lastMatchedLocation] rawLocation]].featureName;
        if (!roadName.length) roadName = roadNameFromRouteStep(navigator);
    }
    MNGuidanceSignsDisplay *display = [self guidanceDisplay];
    [display setCurrentRoadDescription:roadName ?: @""];
    [display setCurrentRoadDescriptionIsUnreliable:unreliable];
}

%end

// show road name bubble in blue when on the route. however this is purely based on road name and therefore will appear blue anywhere on the same street. not the best ux, and it makes the blue pretty useless, if not more distracting to a driver.
// %hook VKLabelNavSupport

// - (void)_tryAddRoadSignForRoad:(id)road isShield:(BOOL)shield labelContext:(void *)context labelCollisionEnabled:(BOOL)collision {
//     Ivar onRoute = class_getInstanceVariable(object_getClass(road), "_onRoute");
//     Ivar routeOffset = class_getInstanceVariable(object_getClass(road), "_routeOffset");
//     if (onRoute && routeOffset && !shield && routeHasRoadName([[self route] route], [road name])) {
//         *(BOOL *)((char *)(__bridge void *)road + ivar_getOffset(onRoute)) = YES;
//         *(unsigned int *)((char *)(__bridge void *)road + ivar_getOffset(routeOffset)) = UINT_MAX;
//     }
//     %orig;
// }

// %end
%end

%ctor {
    if (kCFCoreFoundationVersionNumber < 847.20) { // apply only to ios 6 cause it's half-assed on ios 7
        %init(DrivingViewPatches);
    }
    // %init(DrivingViewPatches);
}