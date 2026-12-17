#import <Foundation/Foundation.h>

BOOL SGAlbumQueueIsAlbumURI(NSString *uri);
BOOL SGIsPlaylistURI(NSString *uri);
BOOL SGIsValidEntityURI(NSString *uri);
NSString *SGSanitizeEntityURI(NSString *raw);

// Strict context response parser: order and repeated tracks are preserved; partial albums fail.
NSArray<NSString *> *SGAlbumQueueTrackURIs(id context, NSString *uri, NSString **error);
