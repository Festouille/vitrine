#import <Foundation/Foundation.h>
#import "Shared/BulkUnlike/BulkUnlike.h"

static int gPassed = 0;
static int gFailed = 0;

static void check(BOOL cond, NSString *name) {
    if (cond) {
        gPassed++;
    } else {
        gFailed++;
        fprintf(stderr, "FAIL: %s\n", name.UTF8String);
    }
}

static NSString *fakeID(NSUInteger idx) {
    return [NSString stringWithFormat:@"%022lu", (unsigned long)idx];
}

static void testValidTrackID(void) {
    check(SGBulkUnlikeValidTrackID(@"4cOdK2wGLETKBW3PvgPWqT"), @"valid 22-char base62 track id");
    check(!SGBulkUnlikeValidTrackID(@""), @"empty id rejected");
    check(!SGBulkUnlikeValidTrackID(@"short"), @"short id rejected");
    check(!SGBulkUnlikeValidTrackID(@"4cOdK2wGLETKBW3PvgPWqT1"), @"23-char id rejected");
    check(!SGBulkUnlikeValidTrackID(@"4cOdK2wGLETKBW3PvgPWq-"), @"non-alnum id rejected");
    check(!SGBulkUnlikeValidTrackID(nil), @"nil id rejected");
}

static void testParseTracksPage(void) {
    NSString *json = @"{"
        "\"total\": 4,"
        "\"next\": \"https://api.spotify.com/v1/me/tracks?offset=50&limit=50\","
        "\"items\": ["
            "{\"added_at\": \"2025-01-01T00:00:00Z\", \"track\": {"
                "\"id\": \"1111111111111111111111\","
                "\"uri\": \"spotify:track:1111111111111111111111\","
                "\"name\": \"Around the World\","
                "\"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}],"
                "\"album\": {\"name\": \"Homework\"}"
            "}},"
            "{\"added_at\": \"2025-01-02T00:00:00Z\", \"track\": {"
                "\"id\": \"2222222222222222222222\","
                "\"uri\": \"spotify:track:2222222222222222222222\","
                "\"name\": \"Get Lucky\","
                "\"artists\": ["
                    "{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"},"
                    "{\"name\": \"Pharrell Williams\", \"uri\": \"spotify:artist:pharrell\"}"
                "],"
                "\"album\": {\"name\": \"Random Access Memories\"}"
            "}},"
            "{\"added_at\": \"2025-01-03T00:00:00Z\", \"track\": {"
                "\"id\": \"local-track-not-valid\","
                "\"name\": \"Local File\""
            "}},"
            "{\"added_at\": \"2025-01-04T00:00:00Z\", \"track\": null}"
        "]"
    "}";

    NSString *error = nil;
    SGBulkUnlikePageResult *page = SGBulkUnlikeParseTracksPage([json dataUsingEncoding:NSUTF8StringEncoding], &error);
    check(page != nil && error == nil, @"parses valid JSON page");
    NSArray<SGLikedTrack *> *tracks = page.tracks;
    check(tracks.count == 2, @"parses 2 valid tracks and skips local/null");
    check(page.total == 4, @"reads total count");
    check([page.nextURL isEqualToString:@"https://api.spotify.com/v1/me/tracks?offset=50&limit=50"], @"reads next URL");
    check([tracks[0].title isEqualToString:@"Around the World"], @"parses title");
    check([tracks[0].primaryArtistName isEqualToString:@"Daft Punk"], @"parses primary artist");
    check([tracks[0].albumName isEqualToString:@"Homework"], @"parses album");
    check([tracks[1].artistDisplay isEqualToString:@"Daft Punk, Pharrell Williams"], @"joins multi-artist display");
    check(tracks[1].artistNames.count == 2, @"preserves all artist names");

    NSString *badErr = nil;
    SGBulkUnlikePageResult *bad = SGBulkUnlikeParseTracksPage([@"{bad" dataUsingEncoding:NSUTF8StringEncoding], &badErr);
    check(bad == nil && badErr != nil, @"returns nil and error on malformed JSON");
}

static void testGroupAndFilter(void) {
    NSString *json = @"{"
        "\"items\": ["
            "{\"track\": {\"id\": \"1111111111111111111111\", \"name\": \"Été\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}], \"album\": {\"name\": \"Homework\"}}},"
            "{\"track\": {\"id\": \"2222222222222222222222\", \"name\": \"Get Lucky\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}, {\"name\": \"Pharrell Williams\", \"uri\": \"spotify:artist:pharrell\"}], \"album\": {\"name\": \"RAM\"}}},"
            "{\"track\": {\"id\": \"3333333333333333333333\", \"name\": \"One More Time\", \"artists\": [{\"name\": \"Daft Punk\", \"uri\": \"spotify:artist:daft\"}], \"album\": {\"name\": \"Discovery\"}}},"
            "{\"track\": {\"id\": \"4444444444444444444444\", \"name\": \"Happy\", \"artists\": [{\"name\": \"Pharrell Williams\", \"uri\": \"spotify:artist:pharrell\"}], \"album\": {\"name\": \"G I R L\"}}},"
            "{\"track\": {\"id\": \"5555555555555555555555\", \"name\": \"Nightcall\", \"artists\": [{\"name\": \"Kavinsky\", \"uri\": \"spotify:artist:kavinsky\"}], \"album\": {\"name\": \"OutRun\"}}}"
        "]"
    "}";
    SGBulkUnlikePageResult *page = SGBulkUnlikeParseTracksPage([json dataUsingEncoding:NSUTF8StringEncoding], NULL);
    NSArray<SGLikedTrack *> *tracks = page.tracks;
    NSArray<SGLikedArtistGroup *> *groups = SGBulkUnlikeGroupByArtist(tracks);

    check(groups.count == 3, @"3 distinct artists");
    check([groups[0].artistName isEqualToString:@"Daft Punk"] && groups[0].tracks.count == 3, @"Daft Punk first with 3 tracks");
    check([groups[1].artistName isEqualToString:@"Pharrell Williams"] && groups[1].tracks.count == 2, @"Pharrell second with 2 tracks (including collab)");
    check([groups[2].artistName isEqualToString:@"Kavinsky"] && groups[2].tracks.count == 1, @"Kavinsky third with 1 track");

    // Diacritic and case-insensitive search
    NSArray<SGLikedTrack *> *ete = SGBulkUnlikeFilterTracks(tracks, @"ete");
    check(ete.count == 1 && [ete[0].trackID isEqualToString:@"1111111111111111111111"], @"diacritic-insensitive title filter");

    NSArray<SGLikedTrack *> *albumMatch = SGBulkUnlikeFilterTracks(tracks, @"outrun");
    check(albumMatch.count == 1 && [albumMatch[0].title isEqualToString:@"Nightcall"], @"album filter");

    NSArray<SGLikedArtistGroup *> *artistMatch = SGBulkUnlikeFilterArtists(groups, @"phar");
    check(artistMatch.count == 1 && [artistMatch[0].artistName isEqualToString:@"Pharrell Williams"], @"artist filter");

    check(SGBulkUnlikeFilterTracks(tracks, @"   ").count == tracks.count, @"whitespace query returns all tracks");
    check(SGBulkUnlikeFilterArtists(groups, @"").count == groups.count, @"empty query returns all artists");
}

static void testChunkingAndDeleteURL(void) {
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 125; i++) {
        [ids addObject:fakeID(i)];
    }
    // Add duplicates and invalid IDs
    [ids addObject:fakeID(1)];
    [ids addObject:fakeID(50)];
    [ids addObject:@"bad-id"];

    NSArray<NSArray<NSString *> *> *chunks = SGBulkUnlikeChunkIDs(ids, 50);
    check(chunks.count == 3, @"125 unique valid IDs split into 3 chunks");
    check(chunks[0].count == 50 && chunks[1].count == 50 && chunks[2].count == 25, @"chunk sizes 50, 50, 25");

    NSArray<NSArray<NSString *> *> *clamped = SGBulkUnlikeChunkIDs(ids, 200);
    check(clamped.count == 3 && clamped[0].count == 50, @"maxSize > 50 clamped to 50");

    NSArray<NSArray<NSString *> *> *zeroClamp = SGBulkUnlikeChunkIDs(ids, 0);
    check(zeroClamp.count == 3 && zeroClamp[0].count == 50, @"maxSize 0 defaults to 50");

    NSURL *url = SGBulkUnlikeDeleteURLForIDs(@[fakeID(1), fakeID(2), fakeID(1), @"invalid"]);
    NSString *expected = [NSString stringWithFormat:@"https://api.spotify.com/v1/me/tracks?ids=%@,%@", fakeID(1), fakeID(2)];
    check([url.absoluteString isEqualToString:expected], @"DELETE URL deduplicates and strips invalid IDs");
    check(SGBulkUnlikeDeleteURLForIDs(@[@"bad"]) == nil, @"DELETE URL nil when no valid IDs");
}

static void testWebAPIHeaders(void) {
    NSDictionary *raw = @{
        @"Authorization": @"Bearer abc123",
        @"Client-Token": @"ct-xyz",
        @"App-Platform": @"iOS",
        @"Spotify-App-Version": @"9.2.2",
        @"User-Agent": @"Spotify/9.2.2",
        @"Accept-Language": @"fr-FR",
        @"X-Unrelated": @"ignored"
    };
    NSDictionary *out = SGBulkUnlikeWebAPIHeaders(raw);
    check([out[@"Authorization"] isEqualToString:@"Bearer abc123"], @"passes Authorization");
    check([out[@"Accept-Language"] isEqualToString:@"fr-FR"], @"passes Accept-Language");
    check([out[@"User-Agent"] isEqualToString:@"Spotify/9.2.2"], @"passes User-Agent");
    check([out[@"Accept"] isEqualToString:@"application/json"], @"adds Accept JSON");
    check(out[@"X-Unrelated"] == nil, @"drops unrelated headers");

    check(SGBulkUnlikeWebAPIHeaders(@{@"Client-Token": @"only"}) == nil, @"returns nil without Authorization");
    check(SGBulkUnlikeWebAPIHeaders(nil) == nil, @"returns nil on nil headers");
}

int main(void) {
    @autoreleasepool {
        testValidTrackID();
        testParseTracksPage();
        testGroupAndFilter();
        testChunkingAndDeleteURL();
        testWebAPIHeaders();
        printf("bulk-unlike model tests: %d passed, %d failed\n", gPassed, gFailed);
        return gFailed ? 1 : 0;
    }
}
