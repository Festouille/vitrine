#import "QueueHelpers.h"
#import "ABLoop.h"
#import "Settings/SGLocalize.h"
#import <math.h>

static NSArray *upcoming(SPTPlayerState *state) {
    NSArray *future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    return [future isKindOfClass:NSArray.class] ? future : nil;
}

static double queueMilliseconds(NSArray *future, NSUInteger *known) {
    double milliseconds = 0;
    *known = 0;
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    for (id track in future) {
        if (![track isKindOfClass:trackClass] || ![track respondsToSelector:@selector(metadata)]) continue;
        NSDictionary *metadata = ((SPTPlayerTrack *)track).metadata;
        id value = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"duration"] : nil;
        if (![value isKindOfClass:NSNumber.class] && ![value isKindOfClass:NSString.class]) continue;
        double duration = [value doubleValue];
        if (!isfinite(duration) || duration <= 0) continue;
        milliseconds += duration;
        (*known)++;
    }
    return milliseconds;
}

NSString *SGQueueDurationText(SPTPlayerState *state) {
    NSArray *future = upcoming(state);
    if (!future) return @"Queue duration unavailable";
    if (!future.count) return @"Queue is empty";

    NSUInteger known;
    double milliseconds = queueMilliseconds(future, &known);
    if (!known || !isfinite(milliseconds)) return @"Queue duration unavailable";
    if (known < future.count) {
        if (milliseconds < 60000) return @"Total duration unavailable";
        return [NSString stringWithFormat:@"At least %.0f min in queue", floor(milliseconds / 60000)];
    }
    if (milliseconds < 60000) return @"Less than 1 min in queue";
    return [NSString stringWithFormat:@"About %.0f min in queue", round(milliseconds / 60000)];
}

NSString *SGQueueEndTimeText(SPTPlayerState *state, NSDate *now) {
    NSArray *future = upcoming(state);
    if (!future.count || !state.isPlaying || state.isPaused || state.isLoading) return nil;
    SPTPlayerOptions *options = state.options;
    if (!options || options.repeatingContext || options.repeatingTrack || SGABLoopIsActive(state)) return nil;

    double position = state.position, duration = state.duration, speed = state.playbackSpeed;
    if (!isfinite(position) || position < 0 || !isfinite(duration) || duration <= 0 || !isfinite(speed) || speed <= 0) return nil;

    NSUInteger known;
    double milliseconds = queueMilliseconds(future, &known);
    double seconds = (MAX(0, duration - position) + milliseconds / 1000.0) / speed;
    if (known != future.count || !isfinite(seconds)) return nil;

    NSString *time = [NSDateFormatter localizedStringFromDate:[now dateByAddingTimeInterval:seconds]
                                                    dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
    return [NSString stringWithFormat:SGL(@"Ends around %@"), time];
}
