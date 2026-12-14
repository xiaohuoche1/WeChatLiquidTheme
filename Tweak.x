#import <UIKit/UIKit.h>
#import "Glass/WXTheme.h"
#import "Glass/WXGlassView.h"

%ctor {
    @autoreleasepool {
        WXTheme *theme = [WXTheme shared];
        [theme log:@"微信液态主题 dylib loaded, enabled=%d", theme.enabled];

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *notification) {
            [[WXTheme shared] reload];
            [WXGlassView refreshAll];
        }];

        [[NSNotificationCenter defaultCenter] addObserverForName:@"WXThemeDidReload"
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *notification) {
            [WXGlassView refreshAll];
        }];
    }
}
