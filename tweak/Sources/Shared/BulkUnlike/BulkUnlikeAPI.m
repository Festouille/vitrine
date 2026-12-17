// Live Spotify backend for Bulk Unlike:
// - Fetches Liked Songs via GET https://api.spotify.com/v1/me/tracks (50 per page) using the signed-in
//   session's bearer token captured by SGSpclientHeaders.
// - Removes selected tracks in batches of 50 via DELETE https://api.spotify.com/v1/me/tracks?ids=...
//   with HTTP 429 Retry-After backoff.
// - Falls back to Spotify's captured SPTCollectionPlatform (-removeURL:showUIConfirmation:completion:)
//   if the Web API returns 401/403.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "BulkUnlike.h"

@protocol SGBulkUnlikeCollectionPlatform <NSObject>
- (void)removeURL:(NSURL *)url showUIConfirmation:(BOOL)show completion:(id)completion;
@end

static __weak id sg_collectionPlatform;

void SGBulkUnlikeRememberCollectionPlatform(id platform) {
    if (!platform || ![platform respondsToSelector:@selector(removeURL:showUIConfirmation:completion:)]) return;
    @synchronized (NSObject.class) {
        sg_collectionPlatform = platform;
    }
}

id SGBulkUnlikeCollectionPlatform(void) {
    @synchronized (NSObject.class) {
        return sg_collectionPlatform;
    }
}

static const NSTimeInterval kMaxRetryAfterSeconds = 60.0;

static NSTimeInterval retryDelayFromResponse(NSURLResponse *response) {
    if (![response isKindOfClass:NSHTTPURLResponse.class]) return 1.0;
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
    NSString *header = http.allHeaderFields[@"Retry-After"] ?: http.allHeaderFields[@"retry-after"];
    double secs = header.doubleValue;
    if (secs <= 0) secs = 1.0;
    return secs;
}

@interface SGBulkUnlikeLiveClient : NSObject <SGBulkUnlikeBackend>
@end

@implementation SGBulkUnlikeLiveClient {
    NSUInteger _fetchToken;
    NSUInteger _removeToken;
    NSURLSessionDataTask *_activeFetchTask;
    NSURLSessionDataTask *_activeRemoveTask;
}

- (void)cancelFetch {
    _fetchToken++;
    [_activeFetchTask cancel];
    _activeFetchTask = nil;
}

- (void)cancelRemoval {
    _removeToken++;
    [_activeRemoveTask cancel];
    _activeRemoveTask = nil;
}

- (void)fetchLikedTracksWithProgress:(void (^)(NSArray<SGLikedTrack *> *, NSUInteger))progress
                          completion:(void (^)(NSArray<SGLikedTrack *> *, NSString *))completion {
    [self cancelFetch];
    NSUInteger token = _fetchToken;

    __block BOOL headersArrived = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (headersArrived || self->_fetchToken != token) return;
        self->_fetchToken++;
        if (completion) completion(nil, @"Spotify session is not ready yet. Open Liked Songs or play a track and try again.");
    });

    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *rawHeaders) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_fetchToken != token) return;
            headersArrived = YES;
            NSDictionary<NSString *, NSString *> *headers = SGBulkUnlikeWebAPIHeaders(rawHeaders);
            if (!headers) {
                if (completion) completion(nil, @"Spotify session token is unavailable. Try again in a moment.");
                return;
            }
            NSMutableArray<SGLikedTrack *> *collected = [NSMutableArray array];
            NSMutableSet<NSString *> *seenIDs = [NSMutableSet set];
            NSMutableSet<NSString *> *visitedURLs = [NSMutableSet set];
            [self fetchPageURL:@"https://api.spotify.com/v1/me/tracks?limit=50&offset=0"
                       headers:headers
                         token:token
                     collected:collected
                       seenIDs:seenIDs
                   visitedURLs:visitedURLs
                       retries:0
                      progress:progress
                    completion:completion];
        });
    });
}

- (void)fetchPageURL:(NSString *)urlString
             headers:(NSDictionary<NSString *, NSString *> *)headers
               token:(NSUInteger)token
           collected:(NSMutableArray<SGLikedTrack *> *)collected
             seenIDs:(NSMutableSet<NSString *> *)seenIDs
         visitedURLs:(NSMutableSet<NSString *> *)visitedURLs
             retries:(NSUInteger)retries
            progress:(void (^)(NSArray<SGLikedTrack *> *, NSUInteger))progress
          completion:(void (^)(NSArray<SGLikedTrack *> *, NSString *))completion {
    if (_fetchToken != token) return;
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url || (retries == 0 && [visitedURLs containsObject:urlString])) {
        if (completion) completion([collected copy], nil);
        return;
    }
    [visitedURLs addObject:urlString];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"GET";
    req.timeoutInterval = 15;
    req.allHTTPHeaderFields = headers;

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || strongSelf->_fetchToken != token) return;
                strongSelf->_activeFetchTask = nil;

                if (status == 429) {
                    NSTimeInterval delay = retryDelayFromResponse(response);
                    if (retries < 2 && delay <= kMaxRetryAfterSeconds) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [strongSelf fetchPageURL:urlString headers:headers token:token collected:collected seenIDs:seenIDs
                                         visitedURLs:visitedURLs retries:retries + 1 progress:progress completion:completion];
                        });
                        return;
                    }
                    if (completion) completion(collected.count ? [collected copy] : nil, @"Spotify rate-limited requests. Try again in a moment.");
                    return;
                }

                if (error || status != 200) {
                    SGLog(@"bulk unlike: fetch status %ld, %@", (long)status, error);
                    NSString *msg = (status == 401 || status == 403)
                        ? @"Spotify refused access to Liked Songs. Restart Spotify and try again."
                        : @"Could not load Liked Songs from Spotify.";
                    if (completion) completion(collected.count ? [collected copy] : nil, msg);
                    return;
                }

                NSString *parseError = nil;
                SGBulkUnlikePageResult *page = SGBulkUnlikeParseTracksPage(data, &parseError);
                if (!page) {
                    if (completion) completion(collected.count ? [collected copy] : nil, parseError ?: @"Could not read Liked Songs.");
                    return;
                }

                for (SGLikedTrack *track in page.tracks) {
                    if ([seenIDs containsObject:track.trackID]) continue;
                    [seenIDs addObject:track.trackID];
                    [collected addObject:track];
                }

                NSUInteger total = MAX(page.total, collected.count);
                if (progress) progress([collected copy], total);

                if (page.nextURL.length && ![visitedURLs containsObject:page.nextURL]) {
                    [strongSelf fetchPageURL:page.nextURL headers:headers token:token collected:collected seenIDs:seenIDs
                                 visitedURLs:visitedURLs retries:0 progress:progress completion:completion];
                } else {
                    if (completion) completion([collected copy], nil);
                }
            });
        }];
    _activeFetchTask = task;
    [task resume];
}

- (void)removeTrackIDs:(NSArray<NSString *> *)trackIDs
              progress:(void (^)(NSUInteger, NSUInteger, NSArray<NSString *> *))progress
            completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    [self cancelRemoval];
    NSArray<NSArray<NSString *> *> *chunks = SGBulkUnlikeChunkIDs(trackIDs, 50);
    if (!chunks.count) {
        if (completion) completion(0, 0, nil);
        return;
    }

    NSUInteger totalCount = 0;
    for (NSArray<NSString *> *chunk in chunks) totalCount += chunk.count;
    NSUInteger token = _removeToken;

    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *rawHeaders) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_removeToken != token) return;
            NSDictionary<NSString *, NSString *> *headers = SGBulkUnlikeWebAPIHeaders(rawHeaders);
            if (!headers) {
                [self fallbackRemoveChunks:chunks index:0 totalCount:totalCount removed:0 token:token
                                  progress:progress completion:completion];
                return;
            }
            [self removeChunkAtIndex:0
                              chunks:chunks
                             headers:headers
                               token:token
                          totalCount:totalCount
                             removed:0
                             retries:0
                            progress:progress
                          completion:completion];
        });
    });
}

- (void)removeChunkAtIndex:(NSUInteger)index
                    chunks:(NSArray<NSArray<NSString *> *> *)chunks
                   headers:(NSDictionary<NSString *, NSString *> *)headers
                     token:(NSUInteger)token
                totalCount:(NSUInteger)totalCount
                   removed:(NSUInteger)removed
                   retries:(NSUInteger)retries
                  progress:(void (^)(NSUInteger, NSUInteger, NSArray<NSString *> *))progress
                completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    if (_removeToken != token) return;
    if (index >= chunks.count) {
        if (completion) completion(removed, totalCount - removed, nil);
        return;
    }

    NSArray<NSString *> *batch = chunks[index];
    NSURL *url = SGBulkUnlikeDeleteURLForIDs(batch);
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"DELETE";
    req.timeoutInterval = 15;
    req.allHTTPHeaderFields = headers;

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || strongSelf->_removeToken != token) return;
                strongSelf->_activeRemoveTask = nil;

                if (status == 429) {
                    NSTimeInterval delay = retryDelayFromResponse(response);
                    if (retries < 2 && delay <= kMaxRetryAfterSeconds) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [strongSelf removeChunkAtIndex:index chunks:chunks headers:headers token:token
                                                totalCount:totalCount removed:removed retries:retries + 1
                                                  progress:progress completion:completion];
                        });
                        return;
                    }
                    if (completion) completion(removed, totalCount - removed, @"Spotify rate-limited requests. Try again in a moment.");
                    return;
                }

                if ((status == 401 || status == 403) && SGBulkUnlikeCollectionPlatform() != nil) {
                    SGLog(@"bulk unlike: Web API DELETE returned %ld, falling back to collection platform", (long)status);
                    [strongSelf fallbackRemoveChunks:chunks index:index totalCount:totalCount removed:removed token:token
                                            progress:progress completion:completion];
                    return;
                }

                if (error || (status != 200 && status != 204)) {
                    SGLog(@"bulk unlike: DELETE status %ld, %@", (long)status, error);
                    if (completion) completion(removed, totalCount - removed, @"Spotify could not remove all selected tracks.");
                    return;
                }

                NSUInteger nowRemoved = removed + batch.count;
                if (progress) progress(nowRemoved, totalCount, batch);
                [strongSelf removeChunkAtIndex:index + 1 chunks:chunks headers:headers token:token
                                    totalCount:totalCount removed:nowRemoved retries:0
                                      progress:progress completion:completion];
            });
        }];
    _activeRemoveTask = task;
    [task resume];
}

// Fallback through Spotify's own collection platform when Web API DELETE is unavailable.
- (void)fallbackRemoveChunks:(NSArray<NSArray<NSString *> *> *)chunks
                       index:(NSUInteger)chunkIndex
                  totalCount:(NSUInteger)totalCount
                     removed:(NSUInteger)removed
                       token:(NSUInteger)token
                    progress:(void (^)(NSUInteger, NSUInteger, NSArray<NSString *> *))progress
                  completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    id<SGBulkUnlikeCollectionPlatform> platform = SGBulkUnlikeCollectionPlatform();
    if (!platform) {
        if (completion) completion(removed, totalCount - removed, @"Spotify refused the removal request.");
        return;
    }
    NSMutableArray<NSString *> *remaining = [NSMutableArray array];
    for (NSUInteger i = chunkIndex; i < chunks.count; i++) {
        [remaining addObjectsFromArray:chunks[i]];
    }
    [self fallbackRemoveTrackList:remaining offset:0 platform:platform totalCount:totalCount removed:removed token:token
                         progress:progress completion:completion];
}

- (void)fallbackRemoveTrackList:(NSArray<NSString *> *)trackIDs
                         offset:(NSUInteger)offset
                       platform:(id<SGBulkUnlikeCollectionPlatform>)platform
                     totalCount:(NSUInteger)totalCount
                        removed:(NSUInteger)removed
                          token:(NSUInteger)token
                       progress:(void (^)(NSUInteger, NSUInteger, NSArray<NSString *> *))progress
                     completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    if (_removeToken != token) return;
    if (offset >= trackIDs.count) {
        if (completion) completion(removed, totalCount - removed, nil);
        return;
    }
    NSString *trackID = trackIDs[offset];
    NSURL *uri = [NSURL URLWithString:[@"spotify:track:" stringByAppendingString:trackID]];
    __weak typeof(self) weakSelf = self;
    [platform removeURL:uri showUIConfirmation:NO completion:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_removeToken != token) return;
            NSUInteger nextRemoved = removed + 1;
            if (progress) progress(nextRemoved, totalCount, @[trackID]);
            [strongSelf fallbackRemoveTrackList:trackIDs offset:offset + 1 platform:platform
                                     totalCount:totalCount removed:nextRemoved token:token
                                       progress:progress completion:completion];
        });
    }];
}

@end

id<SGBulkUnlikeBackend> SGBulkUnlikeLiveBackend(void) {
    return [SGBulkUnlikeLiveClient new];
}
