#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "GeoHeaders.h"

@interface SearchResult : NSObject
- (GEOPlace *)place;
@end

@interface InfoCardContentProvider : NSObject
- (SearchResult *)searchResult;
@end

@interface InfoCardHeaderView : UIView
- (SearchResult *)searchResult;
- (void)setSearchResult:(SearchResult *)searchResult;
- (GEOBusiness *)currentBusiness;
- (NSString *)businessPriceRange;
@end

static NSMutableDictionary *photosByMuid = nil;
static NSMutableSet *fetchingMuids = nil;
static NSMutableDictionary *yelpIDByMuid = nil;
static NSMutableDictionary *priceByMuid = nil;

%hook InfoCardHeaderView

- (void)setSearchResult:(SearchResult *)searchResult {
    GEOPlace *searchResultPlace = [searchResult place];
    GEOBusiness *business = [searchResultPlace businessCount] ? [searchResultPlace businessAtIndex:0] : nil;
    NSString *muid = [NSString stringWithFormat:@"%llu", [business uID]];
    if (!photosByMuid) photosByMuid = [NSMutableDictionary dictionary];
    if (!fetchingMuids) fetchingMuids = [NSMutableSet set];
    if (!yelpIDByMuid) yelpIDByMuid = [NSMutableDictionary dictionary];
    if (!priceByMuid) priceByMuid = [NSMutableDictionary dictionary];
    BOOL hasYelpSource = NO;
    for (unsigned int index = 0; index < [business sourcesCount]; index++) {
        NSString *sourceName = [[business sourceAtIndex:index] sourceName];
        if (sourceName && [sourceName caseInsensitiveCompare:@"yelp"] == NSOrderedSame) hasYelpSource = YES;
    }
    if (!business || ![business uID] || ([business photosCount] && hasYelpSource)) {
        %orig;
        return;
    }
    NSMutableArray *cachedPhotos = photosByMuid[muid];
    if (cachedPhotos) {
        if (cachedPhotos.count && ![business photosCount]) {
            [business setPhotos:cachedPhotos];
            [business setTotalNumberOfPhotos:(unsigned int)cachedPhotos.count];
        }
        NSString *cachedYelpID = yelpIDByMuid[muid];
        if ([cachedYelpID isKindOfClass:[NSString class]] && !hasYelpSource) {
            GEOSource *source = [[NSClassFromString(@"GEOSource") alloc] init];
            [source setSourceName:@"yelp"];
            [source setSourceId:cachedYelpID];
            [business addSource:source];
        }
        return %orig;
    }
    if ([fetchingMuids containsObject:muid]) return %orig;
    [fetchingMuids addObject:muid];
    NSData *requestBody = [NSJSONSerialization dataWithJSONObject:@{@"places": @[@{@"muid": muid}]} options:0 error:nil];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://maps.apple.com/data/place"]]; // requires tls 1.3 so user needs http proxy or tlsfix or some other way to connect
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = requestBody;
    request.timeoutInterval = 4;
    __block BOOL waiting = YES;
    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    [NSURLConnection sendAsynchronousRequest:request queue:queue completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
        NSMutableArray *GEOPhotos = nil;
        NSString *yelpID = nil;
        NSString *priceText = nil;
        NSDictionary *responseJSON = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([responseJSON isKindOfClass:[NSDictionary class]]) {
            GEOPhotos = [NSMutableArray array];
            NSMutableDictionary *placesByMuid = [NSMutableDictionary dictionary];
            for (NSDictionary *place in responseJSON[@"places"]) placesByMuid[place[@"muid"]] = place;
            // size is an enum, rather than a pixel size. confusing. 8 is large, 4 is medium.
            NSArray *photoSizes = @[@8, @4];
            NSArray *photoDimensions = @[@"600x400", @"100x100"];
            NSMutableSet *seenPhotoIDs = [NSMutableSet set];
            // the json is a mess. it's so ridiculously long and it lags textedit. unfortunately no other json endpoint provides photo urls. it's either this or dispatcher.arpc. yuck.
            for (NSDictionary *component in placesByMuid[muid][@"component"]) {
                NSDictionary *attribution = component[@"attribution"];
                if ([attribution[@"vendorId"] isEqual:@"com.yelp"]) yelpID = attribution[@"externalItemId"];
                if ([component[@"type"] isEqual:@"COMPONENT_TYPE_RATING"]) {
                    for (NSDictionary *item in component[@"value"]) {
                        NSDictionary *rating = item[@"rating"];
                        NSNumber *score = rating[@"score"];
                        if (![rating[@"ratingType"] isEqual:@"PRICE_RANGE"] || ![score isKindOfClass:[NSNumber class]] || [score intValue] < 1) continue;
                        NSString *symbol = [rating[@"currencySymbol"] isKindOfClass:[NSString class]] ? rating[@"currencySymbol"] : @"$";
                        priceText = [@"" stringByPaddingToLength:[score intValue] * symbol.length withString:symbol startingAtIndex:0];
                    }
                }
                if (![component[@"type"] isEqual:@"COMPONENT_TYPE_CATEGORIZED_PHOTOS"]) continue; // using isEqual not isEqualToString just in case the value isn't a string. it will crash if you try to do isEqualToString on something that isn't a string. shouldn't ever be the case, but you never know.
                for (NSDictionary *categoryValue in component[@"value"]) {
                    for (NSDictionary *photoItem in categoryValue[@"categorizedPhotos"][@"photo"]) {
                        NSDictionary *photo = photoItem[@"photo"];
                        if ([seenPhotoIDs containsObject:photo[@"photoId"]]) continue;
                        [seenPhotoIDs addObject:photo[@"photoId"]];
                        NSString *templateURL = nil;
                        NSString *regularURL = nil;
                        for (NSDictionary *photoVersion in photo[@"photoVersion"]) {
                            if ([photoVersion[@"urlType"] isEqual:@"URL_TYPE_AMP_TEMPLATE"]) templateURL = photoVersion[@"url"];
                            else regularURL = photoVersion[@"url"];
                        }
                        NSMutableArray *GEOPhotoInfos = [NSMutableArray array];
                        for (int index = 0; index < 2; index++) {
                            NSString *photoURL = regularURL;
                            if (templateURL) {
                                photoURL = [templateURL stringByReplacingOccurrencesOfString:@"{w}x{h}" withString:photoDimensions[index]];
                                photoURL = [photoURL stringByReplacingOccurrencesOfString:@"{f}" withString:@"jpg"];
                            }
                            if (!photoURL) continue;
                            GEOPhotoInfo *GEOPhotoInfo = [[NSClassFromString(@"GEOPhotoInfo") alloc] init];
                            [GEOPhotoInfo setUrl:photoURL];
                            [GEOPhotoInfo setSize:[photoSizes[index] intValue]];
                            [GEOPhotoInfos addObject:GEOPhotoInfo];
                        }
                        if (!GEOPhotoInfos.count) continue;
                        GEOPhoto *GEOPhoto = [[NSClassFromString(@"GEOPhoto") alloc] init];
                        [GEOPhoto setUid:photo[@"photoId"]];
                        [GEOPhoto setPhotoInfos:GEOPhotoInfos];
                        [GEOPhotos addObject:GEOPhoto];
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [fetchingMuids removeObject:muid];
            if (!GEOPhotos) return;
            photosByMuid[muid] = GEOPhotos;
            if (priceText) priceByMuid[muid] = priceText;
            if (yelpID) yelpIDByMuid[muid] = yelpID;
            if (GEOPhotos.count && ![business photosCount]) {
                [business setPhotos:GEOPhotos];
                [business setTotalNumberOfPhotos:(unsigned int)GEOPhotos.count];
            }
            if (yelpID && !hasYelpSource) {
                GEOSource *source = [[NSClassFromString(@"GEOSource") alloc] init];
                [source setSourceName:@"yelp"];
                [source setSourceId:yelpID];
                [business addSource:source];
            }
            if (!waiting && [self searchResult] == searchResult) [self setSearchResult:searchResult];
        });
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while ([fetchingMuids containsObject:muid] && [deadline timeIntervalSinceNow] > 0) {
        if (![[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]) [NSThread sleepForTimeInterval:0.01];
    }
    waiting = NO;
    %orig;
}

// so it shows the category even if there is no price range
- (void)refreshContent {
    %orig;
    UILabel *label = [self valueForKey:@"categoryLabel"];
    if ([[label text] length] && [label isHidden]) {
        [label setHidden:NO];
        [self setNeedsLayout];
    }
}

- (NSString *)businessPriceRange {
    NSString *price = %orig;
    if ([price length]) return price;
    return priceByMuid[[NSString stringWithFormat:@"%llu", [[self currentBusiness] uID]]];
}

%end

// %hook InfoCardContentProvider

// - (BOOL)showsContentSwitchingControl {
//     BOOL orig = %orig;
//     if (orig) return orig;
//     GEOPlace *place = [[self searchResult] place];
//     if (![place businessCount]) return orig;
//     return [[place businessAtIndex:0] photosCount] > 0;
// }

// %end