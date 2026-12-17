// What the Gradient page offers and what the hooks read back, one entry per setting: the names, the
// key it is stored under, the index it falls back to and the numbers behind the names.
#import "Core/SGCore.h"
#import "Home.h"

static NSDictionary *choiceDef(SGHomeChoice choice) {
    static NSDictionary<NSNumber *, NSDictionary *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            // Eight rotations of the green the wash was born as, at the same depth and saturation
            // around the wheel, so each of them sits behind white text the way the green does.
            @(SGHomeChoiceTint): @{
                @"key": @"spotifyglass.homeGradientTint",
                @"default": @0,
                @"names": @[@"Spotify green", @"Teal", @"Blue", @"Indigo", @"Purple", @"Pink",
                            @"Red", @"Amber"],
            },
            @(SGHomeChoiceStrength): @{
                @"key": @"spotifyglass.homeGradientStrength",
                @"default": @1,
                @"names": @[@"Subtle", @"Medium", @"Bold"],
            },
            @(SGHomeChoiceHeight): @{
                @"key": @"spotifyglass.homeGradientHeight",
                @"default": @1,
                @"names": @[@"Short", @"Medium", @"Tall", @"The whole screen"],
            },
        };
    });
    return table[@(choice)] ?: table[@(SGHomeChoiceTint)];
}

NSArray<NSString *> *SGHomeChoiceNames(SGHomeChoice choice) {
    return choiceDef(choice)[@"names"];
}

NSString *SGHomeChoiceKey(SGHomeChoice choice) {
    return choiceDef(choice)[@"key"];
}

NSInteger SGHomeChoiceDefault(SGHomeChoice choice) {
    return [choiceDef(choice)[@"default"] integerValue];
}

NSInteger SGHomeChoiceValue(SGHomeChoice choice) {
    NSDictionary *def = choiceDef(choice);
    NSInteger fallback = [def[@"default"] integerValue];
    NSInteger index = SGInt(def[@"key"], fallback);
    return index >= 0 && index < (NSInteger)[def[@"names"] count] ? index : fallback;
}

static uint32_t strengthened(uint32_t rgb, CGFloat factor) {
    uint32_t out = 0;
    for (int shift = 16; shift >= 0; shift -= 8) {
        uint32_t channel = (uint32_t)round(MIN(255.0, ((rgb >> shift) & 0xFF) * factor));
        out |= channel << shift;
    }
    return out;
}

uint32_t SGHomeGradientRGB(NSInteger artworkRGB) {
    static const uint32_t tints[] = {0x0B4110, 0x0B4138, 0x0B2B41, 0x160B41, 0x330B41, 0x410B2E, 0x410B10, 0x412A0B};
    static const CGFloat strengths[] = {0.62, 1.0, 1.45};
    uint32_t tint = artworkRGB < 0 ? tints[SGHomeChoiceValue(SGHomeChoiceTint)]
                                  : strengthened((uint32_t)artworkRGB, 0x41 / (255.0 * 0.96));
    return strengthened(tint, strengths[SGHomeChoiceValue(SGHomeChoiceStrength)]);
}

CGFloat SGHomeGradientSpan(CGFloat screenHeight) {
    static const CGFloat heights[] = {260, 390, 560, 0};
    CGFloat height = heights[SGHomeChoiceValue(SGHomeChoiceHeight)];
    return height > 0 ? height : screenHeight;
}

void SGPaintHomeGradient(CAGradientLayer *gradient, uint32_t rgb, CGFloat span, CGFloat overscroll) {
    UIColor *tint = [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                                   green:((rgb >> 8) & 0xFF) / 255.0
                                    blue:(rgb & 0xFF) / 255.0 alpha:1];
    CGFloat total = overscroll + MAX(1, span);
    gradient.colors = @[(id)tint.CGColor, (id)tint.CGColor, (id)[tint colorWithAlphaComponent:0].CGColor];
    gradient.locations = @[@0, @(MIN(1, (overscroll + 52) / total)), @1];
}
