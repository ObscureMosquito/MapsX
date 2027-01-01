#import <Foundation/Foundation.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSError.h>
#include <Foundation/NSData.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSString.h>
#import <CoreFoundation/CoreFoundation.h>
#import "GEOQueryToLatLng.h"
#import "GeoHeaders.h"

@interface NSObject (MapsX)
+ (id)sharedSearchRequester;
+ (id)newGEOSearchRequest;
- (void)search:(id)request finished:(void (^)(id response))finished spellingSuggestion:(void (^)(void))spellingSuggestion refinement:(void (^)(void))refinement networkActivity:(void (^)(BOOL active))networkActivity error:(void (^)(id error))error;
- (id)initDisplayableSearchRequest;
- (void)addBusinessID:(unsigned long long)businessID;
@end

static NSMutableDictionary *placeByMuid = nil;

@interface GEOQueryToLatLng ()
@end

@implementation GEOQueryToLatLng

+(void)getQueryToLatLng:(NSString*)query region:(GEOMapRegion*)currentMapRegion out:(GEOWaypointID*)output {
    id request = kCFCoreFoundationVersionNumber < 847.20 ? [NSClassFromString(@"GEOSearchRequest") newGEOSearchRequest] : [[NSClassFromString(@"GEOSearchRequest") alloc] initDisplayableSearchRequest];
    [request setValue:query forKey:@"search"];
    [request setValue:currentMapRegion forKey:@"mapRegion"];
    [request setValue:@1 forKey:@"maxResults"];
    [self getRequestToLatLng:request out:output];
}

+(void)getBusinessIDToLatLng:(unsigned long long)businessID out:(GEOWaypointID*)output {
    id request = kCFCoreFoundationVersionNumber < 847.20 ? [NSClassFromString(@"GEOSearchRequest") newGEOSearchRequest] : [[NSClassFromString(@"GEOSearchRequest") alloc] initDisplayableSearchRequest];
    [request addBusinessID:businessID];
    [request setValue:@1 forKey:@"maxResults"];
    [self getRequestToLatLng:request out:output];
}

+(void)getRequestToLatLng:(id)request out:(GEOWaypointID*)output {
    __block id place = nil;
    __block BOOL done = NO;
    [[NSClassFromString(@"GEOSearchRequester") sharedSearchRequester] search:request finished:^(id response) {
        if ([response isKindOfClass:NSClassFromString(@"GEOPlaceSearchResponse")]) place = [[[response placeResults] firstObject] place];
        done = YES;
    } spellingSuggestion:^{
    } refinement:^{
    } networkActivity:nil error:^(id error) {
        done = YES;
    }]; // oh my god what the fuck did i just write
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6.0];
    while (!done && [deadline timeIntervalSinceNow] > 0) {
        if (![[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]) [NSThread sleepForTimeInterval:0.01];
    }

    if (!place) {
        NSLog(@"[MapsX] failed to get more info for location: %@", request);
        return;
    }

    output.placeNameHint = [place valueForKey:@"name"];
    output.locationHint = [place valueForKey:@"center"];
    output.formattedAddressLineHints = [[place address] valueForKey:@"formattedAddressLines"];
    output.addressHint = [[place address] valueForKey:@"structuredAddress"];

    if ([place businessCount]) {
        output.muid = [[[place businessAtIndex:0] valueForKey:@"uID"] unsignedLongLongValue];
        output.resultProviderId = [[place valueForKey:@"localSearchProviderID"] longLongValue];  
    }
    if (!placeByMuid) placeByMuid = [NSMutableDictionary dictionary];
    placeByMuid[@(output.muid)] = place;
}

+(id)placeForMuid:(unsigned long long)muid {
    id place = placeByMuid[@(muid)];
    [placeByMuid removeObjectForKey:@(muid)];
    return place;
}

@end