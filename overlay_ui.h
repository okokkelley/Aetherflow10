#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RbxExecutorOverlay : NSObject
+ (instancetype)sharedInstance;
- (void)installOverlay;
- (void)toggleEditorVisibility;
@end

NS_ASSUME_NONNULL_END
