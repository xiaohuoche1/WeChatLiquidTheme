#import <UIKit/UIKit.h>
#import "../Glass/WXGlassView.h"
#import "../Glass/WXTheme.h"

%hook UITabBar

- (void)layoutSubviews {
    %orig;
    @try {
        [WXGlassView applyToHost:self cornerRadius:0.0];
    } @catch (NSException *exception) {
        [[WXTheme shared] log:@"TabBar layout error: %@", exception.reason];
    }
}

@end
