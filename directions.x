#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <execinfo.h>
#import "Protobufs.h"
#import "GeoHeaders.h"
#import "GEOQueryToLatLng.h"

@interface NSObject (MapsX)
- (id)startSearchResult;
- (id)startWaypoint;
- (id)responseSearch;
- (id)requestSearch;
+ (id)sharedManager;
- (void)processSearchResult:(id)result;
- (NSUInteger)businessIDsCount;
- (unsigned long long)businessIDAtIndex:(NSUInteger)index;
@end

static NSMutableArray *waypointNames = nil;
static NSMutableArray *waypointPlaces = nil;

static NSString *writeWaypointAsTyped(PBDataWriter* writer, GEOWaypoint *waypoint, GEOMapRegion *currentMapRegion, id *searchedPlace) {
    NSString *lookedUpName = nil;
    // I'm not sure of all the types but,
    // 2 = place search result?
    // 4 = Latlong/gps loc?

    // In actual source it's
    // 2 = Waypoint ID
    // 3 = Waypoint Place
    // 4 = Waypoint Location
    GEOPlaceSearchRequest *placeRequest = [waypoint valueForKey:@"_placeSearchRequest"];
    GEOPlaceSearchRequest *location = [waypoint valueForKey:@"_location"];
    if (placeRequest) { // type 2, GEOWaypointID, https://github.com/nst/iOS-Runtime-Headers/blob/f53e3d01aceb4aab6ec2c37338d2df992d917536/PrivateFrameworks/GeoServices.framework/GEOWaypointID.h
        // logGEOPlaceSearchRequestDetails(placeRequest);
        [writer writeInt32:2 forTag:1];
        PBDataWriter *waypointId = [[PBDataWriter alloc] init];
        // [waypointId writeUint64:11026153924627430591LLU forTag:1]; // I think this is some sort of ID for the location? i dunno.
        // [waypointId writeUint64:7618 forTag:2]; // ResultProviderId
        NSString *search = [placeRequest valueForKey:@"_search"]; // I am not happy about this being the only data for some requests.
        GEOLocation *placeLocation = [placeRequest valueForKey:@"_location"];
        if (placeLocation) {
            GEOLatLng *latLng = [placeLocation valueForKey:@"_latLng"];
            if (latLng) {
                NSNumber *lat = [latLng valueForKey:@"_lat"];
                NSNumber *lng = [latLng valueForKey:@"_lng"];
                if (lat && lng) {
                    PBDataWriter *latlong = [[PBDataWriter alloc] init];
                    [latlong writeDouble:[lat doubleValue] forTag:1];
                    [latlong writeDouble:[lng doubleValue] forTag:2];
                    [waypointId writeData:[latlong data] forTag:3];
                }
            }
            GEOAddress *address = [placeRequest valueForKey:@"_address"]; // if it has it.
            if (address) {
                GEOStructuredAddress *stAddress = [address valueForKey:@"_structuredAddress"];
                if (stAddress) {
                    PBDataWriter *stAddressP = [[PBDataWriter alloc] init];
                    [stAddress writeTo:stAddressP];
                    [waypointId writeData:[stAddressP data] forTag:4];
                }
            }
        } else {
            GEOAddress *address = [placeRequest valueForKey:@"_address"];
            if (address) {
                NSLog(@"[MapsX] has address");
                GEOStructuredAddress *stAddress = [address valueForKey:@"_structuredAddress"];
                if (stAddress) {
                    NSLog(@"[MapsX] writing structured address data ");
                    PBDataWriter *stAddressP = [[PBDataWriter alloc] init];
                    [stAddress writeTo:stAddressP];
                    [waypointId writeData:[stAddressP data] forTag:4];
                }
            } else {
                // welcome to nightmare mode. from here, we do not have enough information to complete the request successfully. We need extra data. Which means a web request! 2G users must be screaming rn.
                if (search) {
                    NSLog(@"[MapsX] search request %@", search);
                    if (currentMapRegion) { 
                        NSLog(@"[MapsX] generating new data");
                        GEOWaypointID *waypointID = [[GEOWaypointID alloc] init];
                        [GEOQueryToLatLng getQueryToLatLng:search region:currentMapRegion out:waypointID];
                        lookedUpName = waypointID.muid ? waypointID.placeNameHint : [waypointID.formattedAddressLineHints componentsJoinedByString:@", "];
                        *searchedPlace = [GEOQueryToLatLng placeForMuid:waypointID.muid];
                        waypointID.placeNameHint = nil; // match original request just in case
                        [waypointID writeTo:waypointId]; // crimes
                    } else {
                        NSLog(@"[MapsX] Uhhhh we don't have currentMapRegion, thats fun!");
                    }
                    

                    // [waypointId writeString:search forTag:5]; 
                    // [waypointId writeString:search forTag:6]; // mapRegion, or smth like that
                } else if ([(id)placeRequest businessIDsCount]) { // for siri since it only gives business id
                    GEOWaypointID *waypointID = [[GEOWaypointID alloc] init];
                    [GEOQueryToLatLng getBusinessIDToLatLng:[(id)placeRequest businessIDAtIndex:0] out:waypointID];
                    lookedUpName = waypointID.placeNameHint;
                    *searchedPlace = [GEOQueryToLatLng placeForMuid:waypointID.muid];
                    waypointID.placeNameHint = nil; // match original request just in case
                    [waypointID writeTo:waypointId];
                } else {
                    NSLog(@"[MapsX] no search request, uhhhh what? bruh.");
                }
            }
        }
        

        // [waypointId writeString:@"Los Angeles" forTag:5]; // placeName
        
        
        [waypointId writeInt32:16 forTag:7]; // placeTypeHint
        [writer writeData:[waypointId data] forTag:2];
    } else if (location) {
        [writer writeInt32:4 forTag:1];// types

        // // Create a properly nested message for tag4 inside tag22
        PBDataWriter *locationP = [[PBDataWriter alloc] init];
        [location writeTo:locationP];

        PBDataWriter *tag22_4 = [[PBDataWriter alloc] init];
        [tag22_4 writeData:[locationP data] forTag:1];
        
        [writer writeData:[tag22_4 data] forTag:4];
        [writer writeInt32:1 forTag:5];
    } else {
        // for the quick eta feature in ios 7
        GEOLatLng *latLng = [[waypoint valueForKey:@"_entryPoints"] firstObject];
        NSNumber *lat = [latLng valueForKey:@"_lat"], *lng = [latLng valueForKey:@"_lng"];
        if (lat && lng) {
            PBDataWriter *latLngWriter = [[PBDataWriter alloc] init];
            [latLngWriter writeDouble:[lat doubleValue] forTag:1];
            [latLngWriter writeDouble:[lng doubleValue] forTag:2];

            PBDataWriter *locationWriter = [[PBDataWriter alloc] init];
            [locationWriter writeData:[latLngWriter data] forTag:1];

            PBDataWriter *waypointLocWriter = [[PBDataWriter alloc] init];
            [waypointLocWriter writeData:[locationWriter data] forTag:1];

            [writer writeInt32:4 forTag:1];
            [writer writeData:[waypointLocWriter data] forTag:4];
            [writer writeInt32:1 forTag:5];
        }
    }
    return lookedUpName;
}

%group EnableDirectionsPatch

%hook GEODirectionsRequest

-(void)writeTo:(PBDataWriter*)writer {
    // void *callstack[128];
    // int frames = backtrace(callstack, 128);
    // char **symbols = backtrace_symbols(callstack, frames);
    // NSString *imlazy = @"a";
    // NSMutableString *callstackString = [NSMutableString stringWithFormat:@"[MapsX] Callstack for modifying %@:\n", imlazy];
    // for (int i = 0; i < frames; i++) {
    //     [callstackString appendFormat:@"%s\n", symbols[i]];
    // }
    // NSLog(@"%@", callstackString);
    
    // free(symbols);
    
    // route attributes  
    PBCodable *routeAttributes = [self valueForKey:@"_routeAttributes"];
    if (routeAttributes != nil) {
        PBDataWriter *dataWriter = [[PBDataWriter alloc] init];
        [routeAttributes writeTo:dataWriter];
        [writer writeData:[dataWriter data] forTag:1];
    }

    [writer writeUint32:3 forTag:3]; // this is the maxroutecount, which i believe is always to 3. the reason it's hardcoded here, is cause it for some reason was nil (or some other value that wasn't usable) when reading from the key, so it just defaulted to 1 route only.

    GEOLocation *currentUserLocation = [self valueForKey:@"_currentUserLocation"];
    if (currentUserLocation != nil) {
        PBDataWriter *dataWriter = [[PBDataWriter alloc] init];
        [currentUserLocation writeTo:dataWriter];
        [writer writeData:[dataWriter data] forTag:4];
    }

    GEOMapRegion *currentMapRegion = [self valueForKey:@"_currentMapRegion"];
    if (currentMapRegion != nil) {
        PBDataWriter *dataWriter = [[PBDataWriter alloc] init];
        [currentMapRegion writeTo:dataWriter];
        [writer writeData:[dataWriter data] forTag:5];
    }
    
    
    waypointNames = [NSMutableArray array];
    waypointPlaces = [NSMutableArray array];
    for (id waypoint in [self valueForKey:@"_waypoints"]) {
        PBDataWriter *dataWriter = [[PBDataWriter alloc] init];
        id searchedPlace = nil;
        NSString *name = writeWaypointAsTyped(dataWriter, waypoint, currentMapRegion, &searchedPlace);
        [waypointNames addObject:name ?: [NSNull null]];
        [waypointPlaces addObject:searchedPlace ?: [NSNull null]];
        [writer writeData:[dataWriter data] forTag:22]; // waypointTyped
    }

    for (id serviceTag in [self valueForKey:@"_serviceTags"]) {
        PBDataWriter *serviceWriter = [[PBDataWriter alloc] init];
        [serviceTag writeTo:serviceWriter];
        [writer writeData:[serviceWriter data] forTag:100];
    } 
}

%end

%hook GEODirectionsResponse

// to fill in the name for the directions searches in lieu of "Arrive at the destination" and "Start on the route"
- (BOOL)readFrom:(id)arg1 {
    BOOL orig = %orig;
    for (unsigned int i = 0; i < [self placeSearchResponsesCount] && i < waypointNames.count; i++) {
        NSString *waypointName = waypointNames[i];
        if (![waypointName isKindOfClass:[NSString class]]) continue;
        id searchedPlace = waypointPlaces[i];
        for (GEOPlaceResult *placeResult in [[self placeSearchResponseAtIndex:i] placeResults]) {
            GEOPlace *place = [placeResult place];
            if (![place address]) [place setAddress:[[%c(GEOAddress) alloc] init]];
            [[place address] setFormattedAddressLines:[NSMutableArray arrayWithObject:waypointName]];
            if (![searchedPlace isKindOfClass:[NSNull class]]) {
                [[place address] setValue:[[searchedPlace address] valueForKey:@"structuredAddress"] forKey:@"structuredAddress"];
                if (![place businessCount]) [place setValue:[searchedPlace valueForKey:@"business"] forKey:@"business"];
            }
        }
    }
    waypointNames = nil;
    waypointPlaces = nil;
    return orig;
}

%end

// populate the info card for your current location origin
%hook DirectionsManager

- (void)updateStartAndEndSearchResultsFromRouteSet:(id)routeSet {
    %orig;
    id startResult = kCFCoreFoundationVersionNumber < 847.20 ? [(id)self startSearchResult] : [[(id)self startWaypoint] responseSearch];
    [[%c(CustomLocationManager) sharedManager] processSearchResult:startResult];
    if (kCFCoreFoundationVersionNumber >= 847.20) [[%c(CustomLocationManager) sharedManager] processSearchResult:[[(id)self startWaypoint] requestSearch]];
}

%end

// eta updates and reroutes
%hook GEOCountryConfiguration

// iOS 6
- (id)defaultForKey:(NSString *)key defaultValue:(id)defaultValue {
    if ([key isEqualToString:@"GEOVoltaireETAURL"]) return @"http://gsp-ssl.ls.apple.com/directions.arpc";
    return %orig;
}

// iOS 7
- (id)defaultForKey:(NSString *)key defaultValue:(id)defaultValue sourcePtr:(long long *)sourcePtr {
    if ([key isEqualToString:@"GEOVoltaireETAURL"]) return @"http://gsp-ssl.ls.apple.com/directions.arpc";
    return %orig;
}

%end
%end

%ctor {
	if (kCFCoreFoundationVersionNumber <= 847.27) %init(EnableDirectionsPatch);
}