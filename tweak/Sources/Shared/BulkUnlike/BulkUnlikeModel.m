// Pure data model, JSON parsing, artist grouping, search filtering, and batch chunking for Bulk Unlike.
// Kept free of UIKit/Spotify runtime dependencies so harness/bulk-unlike/ can compile and test it directly.
#import <Foundation/Foundation.h>
#import "BulkUnlike.h"

@implementation SGLikedTrack
@end

@implementation SGLikedArtistGroup
@end

@implementation SGBulkUnlikePageResult
@end

BOOL SGBulkUnlikeValidTrackID(NSString *trackID) {
    if (![trackID isKindOfClass:NSString.class] || trackID.length != 22) return NO;
    for (NSUInteger i = 0; i < 22; i++) {
        unichar c = [trackID characterAtIndex:i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return NO;
    }
    return YES;
}

static NSString *nonEmptyString(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : nil;
}

SGBulkUnlikePageResult *SGBulkUnlikeParseTracksPage(NSData *data, NSString **error) {
    if (error) *error = @"Spotify returned an unreadable Liked Songs page.";
    if (!data.length || data.length > 8 * 1024 * 1024) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![json isKindOfClass:NSDictionary.class]) return nil;
    id items = json[@"items"];
    if (![items isKindOfClass:NSArray.class]) return nil;

    NSMutableArray<SGLikedTrack *> *tracks = [NSMutableArray arrayWithCapacity:[(NSArray *)items count]];
    for (id item in (NSArray *)items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        id rawTrack = item[@"track"];
        if (![rawTrack isKindOfClass:NSDictionary.class]) continue;

        NSString *trackID = nonEmptyString(rawTrack[@"id"]);
        NSString *trackURI = nonEmptyString(rawTrack[@"uri"]);
        if (!trackID && [trackURI hasPrefix:@"spotify:track:"]) {
            trackID = [trackURI substringFromIndex:@"spotify:track:".length];
        }
        if (!SGBulkUnlikeValidTrackID(trackID)) continue;
        if (!trackURI) trackURI = [@"spotify:track:" stringByAppendingString:trackID];

        NSString *title = nonEmptyString(rawTrack[@"name"]) ?: @"Unknown track";
        NSMutableArray<NSString *> *artistNames = [NSMutableArray array];
        NSMutableArray<NSString *> *artistURIs = [NSMutableArray array];
        id rawArtists = rawTrack[@"artists"];
        if ([rawArtists isKindOfClass:NSArray.class]) {
            for (id rawArtist in (NSArray *)rawArtists) {
                if (![rawArtist isKindOfClass:NSDictionary.class]) continue;
                NSString *name = nonEmptyString(rawArtist[@"name"]);
                if (!name) continue;
                NSString *uri = nonEmptyString(rawArtist[@"uri"]) ?: nonEmptyString(rawArtist[@"id"]) ?: name.lowercaseString;
                [artistNames addObject:name];
                [artistURIs addObject:uri];
            }
        }
        if (!artistNames.count) {
            [artistNames addObject:@"Unknown artist"];
            [artistURIs addObject:@"unknown"];
        }

        NSString *albumName = @"";
        id rawAlbum = rawTrack[@"album"];
        if ([rawAlbum isKindOfClass:NSDictionary.class]) {
            albumName = nonEmptyString(rawAlbum[@"name"]) ?: @"";
        }

        SGLikedTrack *track = [SGLikedTrack new];
        track.trackID = trackID;
        track.trackURI = trackURI;
        track.title = title;
        track.artistNames = [artistNames copy];
        track.artistURIs = [artistURIs copy];
        track.primaryArtistName = artistNames.firstObject;
        track.primaryArtistKey = artistURIs.firstObject;
        track.artistDisplay = [artistNames componentsJoinedByString:@", "];
        track.albumName = albumName;
        track.addedAt = nonEmptyString(item[@"added_at"]) ?: @"";
        [tracks addObject:track];
    }

    SGBulkUnlikePageResult *result = [SGBulkUnlikePageResult new];
    result.tracks = [tracks copy];
    id rawTotal = json[@"total"];
    result.total = [rawTotal isKindOfClass:NSNumber.class] ? [(NSNumber *)rawTotal unsignedIntegerValue] : tracks.count;
    NSString *next = nonEmptyString(json[@"next"]);
    if (next && [next hasPrefix:@"https://api.spotify.com/"]) {
        result.nextURL = next;
    }
    if (error) *error = nil;
    return result;
}

NSArray<SGLikedArtistGroup *> *SGBulkUnlikeGroupByArtist(NSArray<SGLikedTrack *> *tracks) {
    if (!tracks.count) return @[];
    NSMutableDictionary<NSString *, NSMutableArray<SGLikedTrack *> *> *byKey = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *namesByKey = [NSMutableDictionary dictionary];

    for (SGLikedTrack *track in tracks) {
        NSArray<NSString *> *names = track.artistNames.count ? track.artistNames : @[track.primaryArtistName ?: @"Unknown artist"];
        NSArray<NSString *> *uris = track.artistURIs;
        NSMutableSet<NSString *> *seenOnTrack = [NSMutableSet set];
        for (NSUInteger i = 0; i < names.count; i++) {
            NSString *name = names[i];
            NSString *rawKey = (i < uris.count && uris[i].length) ? uris[i] : name.lowercaseString;
            if (!rawKey.length || [seenOnTrack containsObject:rawKey]) continue;
            [seenOnTrack addObject:rawKey];
            NSMutableArray<SGLikedTrack *> *list = byKey[rawKey];
            if (!list) {
                list = [NSMutableArray array];
                byKey[rawKey] = list;
                namesByKey[rawKey] = name;
            }
            [list addObject:track];
        }
    }

    NSMutableArray<SGLikedArtistGroup *> *groups = [NSMutableArray arrayWithCapacity:byKey.count];
    [byKey enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSMutableArray<SGLikedTrack *> *list, BOOL *stop) {
        SGLikedArtistGroup *group = [SGLikedArtistGroup new];
        group.artistKey = key;
        group.artistName = namesByKey[key];
        group.tracks = [list copy];
        [groups addObject:group];
    }];

    [groups sortUsingComparator:^NSComparisonResult(SGLikedArtistGroup *a, SGLikedArtistGroup *b) {
        if (a.tracks.count != b.tracks.count) {
            return a.tracks.count > b.tracks.count ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.artistName localizedCaseInsensitiveCompare:b.artistName];
    }];
    return [groups copy];
}

static BOOL matchesQuery(NSString *haystack, NSArray<NSString *> *terms) {
    if (!haystack.length) return NO;
    NSStringCompareOptions opts = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    for (NSString *term in terms) {
        if ([haystack rangeOfString:term options:opts].location == NSNotFound) return NO;
    }
    return YES;
}

static NSArray<NSString *> *queryTerms(NSString *query) {
    if (![query isKindOfClass:NSString.class]) return @[];
    NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return @[];
    NSMutableArray<NSString *> *terms = [NSMutableArray array];
    for (NSString *part in [trimmed componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (part.length) [terms addObject:part];
    }
    return terms;
}

NSArray<SGLikedTrack *> *SGBulkUnlikeFilterTracks(NSArray<SGLikedTrack *> *tracks, NSString *query) {
    NSArray<NSString *> *terms = queryTerms(query);
    if (!terms.count) return tracks ?: @[];
    NSMutableArray<SGLikedTrack *> *filtered = [NSMutableArray array];
    for (SGLikedTrack *track in tracks) {
        NSString *combined = [NSString stringWithFormat:@"%@ %@ %@",
                              track.title ?: @"", track.artistDisplay ?: @"", track.albumName ?: @""];
        if (matchesQuery(combined, terms)) [filtered addObject:track];
    }
    return [filtered copy];
}

NSArray<SGLikedArtistGroup *> *SGBulkUnlikeFilterArtists(NSArray<SGLikedArtistGroup *> *groups, NSString *query) {
    NSArray<NSString *> *terms = queryTerms(query);
    if (!terms.count) return groups ?: @[];
    NSMutableArray<SGLikedArtistGroup *> *filtered = [NSMutableArray array];
    for (SGLikedArtistGroup *group in groups) {
        if (matchesQuery(group.artistName, terms)) [filtered addObject:group];
    }
    return [filtered copy];
}

NSArray<NSArray<NSString *> *> *SGBulkUnlikeChunkIDs(NSArray<NSString *> *trackIDs, NSUInteger chunkSize) {
    if (!trackIDs.count) return @[];
    NSUInteger size = chunkSize > 0 ? MIN(chunkSize, (NSUInteger)50) : 50;
    NSMutableArray<NSString *> *clean = [NSMutableArray arrayWithCapacity:trackIDs.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:trackIDs.count];
    for (NSString *trackID in trackIDs) {
        if (!SGBulkUnlikeValidTrackID(trackID) || [seen containsObject:trackID]) continue;
        [seen addObject:trackID];
        [clean addObject:trackID];
    }
    NSMutableArray<NSArray<NSString *> *> *chunks = [NSMutableArray array];
    for (NSUInteger i = 0; i < clean.count; i += size) {
        NSUInteger len = MIN(size, clean.count - i);
        [chunks addObject:[clean subarrayWithRange:NSMakeRange(i, len)]];
    }
    return [chunks copy];
}

NSURL *SGBulkUnlikeDeleteURLForIDs(NSArray<NSString *> *trackIDs) {
    NSArray<NSArray<NSString *> *> *chunks = SGBulkUnlikeChunkIDs(trackIDs, 50);
    if (!chunks.count) return nil;
    NSString *joined = [chunks.firstObject componentsJoinedByString:@","];
    return [NSURL URLWithString:[@"https://api.spotify.com/v1/me/tracks?ids=" stringByAppendingString:joined]];
}

NSDictionary<NSString *, NSString *> *SGBulkUnlikeWebAPIHeaders(NSDictionary<NSString *, NSString *> *spclientHeaders) {
    if (![spclientHeaders isKindOfClass:NSDictionary.class]) return nil;
    NSString *auth = nil;
    NSMutableDictionary<NSString *, NSString *> *out = [NSMutableDictionary dictionary];
    [spclientHeaders enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        if (![key isKindOfClass:NSString.class] || ![value isKindOfClass:NSString.class]) return;
        NSString *lower = key.lowercaseString;
        if ([lower isEqualToString:@"authorization"]) {
            out[@"Authorization"] = value;
        } else if ([lower isEqualToString:@"accept-language"]) {
            out[@"Accept-Language"] = value;
        } else if ([lower isEqualToString:@"user-agent"]) {
            out[@"User-Agent"] = value;
        }
    }];
    auth = out[@"Authorization"];
    if (!auth.length) return nil;
    out[@"Accept"] = @"application/json";
    return [out copy];
}
