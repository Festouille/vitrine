#import <Foundation/Foundation.h>
#import "PlayerState.h"

#define SGKeyTapToQueue @"spotifyglass.queue.tapToQueue"
#define SGKeyQueueReshuffle @"spotifyglass.queue.reshuffle"

NSString *SGQueueDurationText(SPTPlayerState *state);
NSString *SGQueueEndTimeText(SPTPlayerState *state, NSDate *now);
