#import <Foundation/Foundation.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSError.h>
#include <Foundation/NSData.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSString.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreLocation/CoreLocation.h>
#import "GEOQueryToLatLng.h"
#import "GeoHeaders.h"

// Custom URL decoding function, i duplicated this because im tired
NSString *customURLDecode(NSString *string) {
    if (!string) return nil;
    
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [string length];
    NSUInteger i = 0;
    
    while (i < length) {
        unichar c = [string characterAtIndex:i];
        if (c == '%' && i + 2 < length) {
            // Try to parse the hex value
            NSString *hexStr = [string substringWithRange:NSMakeRange(i + 1, 2)];
            NSScanner *scanner = [NSScanner scannerWithString:hexStr];
            unsigned int hexValue;
            
            if ([scanner scanHexInt:&hexValue]) {
                [result appendFormat:@"%C", (unichar)hexValue];
                i += 3; // Skip the '%' and the two hex digits
            } else {
                // If it's not a valid hex sequence, just add the '%'
                [result appendString:@"%"];
                i++;
            }
        } else if (c == '+') {
            // '+' is decoded as space
            [result appendString:@" "];
            i++;
        } else {
            // Not encoded, add as is
            [result appendFormat:@"%C", c];
            i++;
        }
    }
    
    return result;
}

// Hell. You may be wondering why is this nessiary?
// well stringByAddingPercentEscapesUsingEncoding doesn't encode = for the query params :)
NSString *customURLEncode(NSString *string) {
    if (!string) return nil;
    
    // Characters that don't need encoding in URLs
    NSString *reservedChars = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";
    
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [string length];
    
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [string characterAtIndex:i];
        if ([reservedChars rangeOfString:[NSString stringWithFormat:@"%C", c]].location != NSNotFound) {
            // Character doesn't need encoding
            [result appendFormat:@"%C", c];
        } else {
            // Character needs encoding
            [result appendFormat:@"%%%02X", c];
        }
    }
    
    return result;
}

@interface NSObject (MapsX)
+ (id)sharedSearchRequester;
+ (id)newGEOSearchRequest;
- (void)search:(id)request finished:(void (^)(id response))finished spellingSuggestion:(void (^)(void))spellingSuggestion refinement:(void (^)(void))refinement networkActivity:(void (^)(BOOL active))networkActivity error:(void (^)(id error))error;
+ (id)sharedGeocodeRequester;
- (id)initReverseGeocodeWithCoordinate:(CLLocationCoordinate2D)coordinate includeBusinessOptions:(BOOL)includeBusinessOptions;
- (void)reverseGeocode:(id)request success:(void (^)(id result))success networkActivity:(void (^)(void))networkActivity error:(void (^)(id error))error;
+ (unsigned short)provider;
- (id)initDisplayableSearchRequest;
@end

static NSMutableDictionary *placeByMuid = nil;

@interface GEOQueryToLatLng ()
@end

@implementation GEOQueryToLatLng

+(void)getQueryToLatLng:(NSString*)query region:(GEOMapRegion*)currentMapRegion out:(GEOWaypointID*)output{
    id request = kCFCoreFoundationVersionNumber < 847.20 ? [NSClassFromString(@"GEOSearchRequest") newGEOSearchRequest] : [[NSClassFromString(@"GEOSearchRequest") alloc] initDisplayableSearchRequest];
    [request setValue:query forKey:@"search"];
    [request setValue:currentMapRegion forKey:@"mapRegion"];
    [request setValue:@1 forKey:@"maxResults"];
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
        NSLog(@"[MapsX] failed to get more info for location: %@", query);
        return;
    }

    output.placeNameHint = [place valueForKey:@"name"];
    output.locationHint = [place valueForKey:@"center"];
    output.formattedAddressLineHints = [[place address] valueForKey:@"formattedAddressLines"];
    output.addressHint = [[place address] valueForKey:@"structuredAddress"];

    if ([place businessCount]) {
        output.muid = [[[place businessAtIndex:0] valueForKey:@"uID"] unsignedLongLongValue];
        output.resultProviderId = [[place valueForKey:@"localSearchProviderID"] longLongValue];
        if (!placeByMuid) placeByMuid = [NSMutableDictionary dictionary];
        placeByMuid[@(output.muid)] = place;
    }
}

+(id)placeForMuid:(unsigned long long)muid {
    id place = placeByMuid[@(muid)];
    [placeByMuid removeObjectForKey:@(muid)];
    return place;
}

+(id)placeForLatitude:(double)latitude longitude:(double)longitude {
    id request = [[NSClassFromString(@"GEOGeocodeRequest") alloc] initReverseGeocodeWithCoordinate:CLLocationCoordinate2DMake(latitude, longitude) includeBusinessOptions:NO];
    [request setValue:@([NSClassFromString(@"GEOVoltaireGeocodeProvider") provider]) forKey:@"geocodeProvider"];
    __block id place = nil;
    __block BOOL done = NO;
    [[NSClassFromString(@"GEOGeocodeRequester") sharedGeocodeRequester] reverseGeocode:request success:^(id result) {
        place = [[[result placeResults] firstObject] place];
        done = YES;
    } networkActivity:^{
    } error:^(id error) {
        done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:4.0];
    while (!done && [deadline timeIntervalSinceNow] > 0) {
        if (![[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]) [NSThread sleepForTimeInterval:0.01];
    }
    if (!place) NSLog(@"[MapsX] failed to reverse geocode %f, %f", latitude, longitude);
    return place;
}

@end