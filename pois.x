#import <Foundation/Foundation.h>

%hook VKIconAtlas

// iOS 6
-(void)getIconForName:(NSString*)icon style:(void*)style asynchronous:(BOOL)async handler:(id)handler {
    // NSLog(@"[MapsX] icon -> %@", icon);
    if ([icon isEqualToString:@"POI-Pizza"]) {
        return %orig(@"POI-Restaurant", style, async, handler);
    } else if ([icon isEqualToString:@"POI-ChineseFood-default"]) {
        return %orig(@"POI-Restaurant", style, async, handler);
    }
    return %orig;
}

// iOS 7
-(id)artworkForName:(NSString*)icon style:(void*)style contentScale:(float)contentScale styleAttributes:(id)styleAttributes {
    // NSLog(@"[MapsX] icon -> %@", icon);
    if ([icon isEqualToString:@"POI-Pizza"]) {
        return %orig(@"POI-Restaurant", style, contentScale, styleAttributes);
    } else if ([icon isEqualToString:@"POI-ChineseFood-default"]) {
        return %orig(@"POI-Restaurant", style, contentScale, styleAttributes);
    }
    return %orig;
}

%end