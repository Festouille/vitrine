#import <UIKit/UIKit.h>

#define SGKeyABLoop @"spotifyglass.player.abLoop"

@class SPTPlayerState;
BOOL SGABLoopIsActive(SPTPlayerState *state);
UIMenu *SGABLoopMenu(void);
