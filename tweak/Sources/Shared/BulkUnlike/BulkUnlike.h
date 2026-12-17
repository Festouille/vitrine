// Bulk unlike: remove tracks from Liked Songs in bulk, by artist or by manual selection.
// Off by default (SGKeyBulkUnlike). When enabled, adds a Bulk unlike button on Liked Songs
// (both Native and Redesigned looks) and is also reachable from Mod Settings.
#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

#define SGKeyBulkUnlike @"spotifyglass.bulkUnlike"

@interface SGLikedTrack : NSObject
@property (nonatomic, copy) NSString *trackID;
@property (nonatomic, copy) NSString *trackURI;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray<NSString *> *artistNames;
@property (nonatomic, copy) NSArray<NSString *> *artistURIs;
@property (nonatomic, copy) NSString *primaryArtistName;
@property (nonatomic, copy) NSString *primaryArtistKey;
@property (nonatomic, copy) NSString *artistDisplay;
@property (nonatomic, copy) NSString *albumName;
@property (nonatomic, copy) NSString *addedAt;
@end

@interface SGLikedArtistGroup : NSObject
@property (nonatomic, copy) NSString *artistKey;
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, copy) NSArray<SGLikedTrack *> *tracks;
@end

@interface SGBulkUnlikePageResult : NSObject
@property (nonatomic, copy) NSArray<SGLikedTrack *> *tracks;
@property (nonatomic) NSUInteger total;
@property (nonatomic, copy) NSString *nextURL;
@end

// Pure model helpers (tested directly by harness/bulk-unlike/).
BOOL SGBulkUnlikeValidTrackID(NSString *trackID);
SGBulkUnlikePageResult *SGBulkUnlikeParseTracksPage(NSData *data, NSString **error);
NSArray<SGLikedArtistGroup *> *SGBulkUnlikeGroupByArtist(NSArray<SGLikedTrack *> *tracks);
NSArray<SGLikedTrack *> *SGBulkUnlikeFilterTracks(NSArray<SGLikedTrack *> *tracks, NSString *query);
NSArray<SGLikedArtistGroup *> *SGBulkUnlikeFilterArtists(NSArray<SGLikedArtistGroup *> *groups, NSString *query);
NSArray<NSArray<NSString *> *> *SGBulkUnlikeChunkIDs(NSArray<NSString *> *trackIDs, NSUInteger chunkSize);
NSURL *SGBulkUnlikeDeleteURLForIDs(NSArray<NSString *> *trackIDs);
NSDictionary<NSString *, NSString *> *SGBulkUnlikeWebAPIHeaders(NSDictionary<NSString *, NSString *> *spclientHeaders);

@protocol SGBulkUnlikeBackend <NSObject>
- (void)fetchLikedTracksWithProgress:(void (^)(NSArray<SGLikedTrack *> *tracksSoFar, NSUInteger total))progress
                          completion:(void (^)(NSArray<SGLikedTrack *> *tracks, NSString *error))completion;
- (void)cancelFetch;
- (void)removeTrackIDs:(NSArray<NSString *> *)trackIDs
              progress:(void (^)(NSUInteger removedCount, NSUInteger totalCount, NSArray<NSString *> *removedBatchIDs))progress
            completion:(void (^)(NSUInteger removedCount, NSUInteger failedCount, NSString *error))completion;
- (void)cancelRemoval;
@end

id<SGBulkUnlikeBackend> SGBulkUnlikeLiveBackend(void);

// Captured from Spotify's collection platform hooks as a fallback when Web API returns 401/403.
void SGBulkUnlikeRememberCollectionPlatform(id platform);
id SGBulkUnlikeCollectionPlatform(void);

#if TARGET_OS_IPHONE
// UI entry points.
UIViewController *SGBulkUnlikeManagerPage(id<SGBulkUnlikeBackend> backend);
void SGBulkUnlikePresentFrom(UIViewController *presenter);
UIViewController *SGBulkUnlikeSettingsPage(void);
#endif
