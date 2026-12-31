#import <Foundation/Foundation.h>
#import "GeoHeaders.h"
#import "GEONewerClasses.h"

@interface GEOQueryToLatLng : NSObject

+(void)getQueryToLatLng:(NSString*)query region:(GEOMapRegion*)currentMapRegion out:(GEOWaypointID*)output;
+(id)placeForMuid:(unsigned long long)muid;
+(id)placeForLatitude:(double)latitude longitude:(double)longitude;

@end