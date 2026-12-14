#import <UIKit/UIKit.h>
#import "../Glass/WXGlassView.h"
#import "../Glass/WXTheme.h"

%hook UINavigationBar

- (void)layoutSubviews {
    %orig;
    @try {
        [WXGlassView applyToHost:self cornerRadius:0.0];
    } @catch (NSException *exception) {
        [[WXTheme shared] log:@"NavigationBar layout error: %@", exception.reason];
    }
}

@end
