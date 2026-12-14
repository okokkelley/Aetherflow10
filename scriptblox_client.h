#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ScriptBloxEntry : NSObject
@property (nonatomic, copy) NSString *scriptId;
@property (nonatomic, copy) NSString *slug;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *gameName;
@property (nonatomic, copy, nullable) NSString *scriptBody;
@property (nonatomic, assign) BOOL verified;
@property (nonatomic, assign) BOOL keySystem;
@property (nonatomic, assign) BOOL isPatched;
@property (nonatomic, assign) NSInteger views;
@end

typedef void (^ScriptBloxListCompletion)(NSArray<ScriptBloxEntry *> * _Nullable entries, NSError * _Nullable error);
typedef void (^ScriptBloxCodeCompletion)(NSString * _Nullable scriptCode, NSError * _Nullable error);

@interface ScriptBloxClient : NSObject
+ (instancetype)sharedClient;
- (void)fetchTrendingScriptsPage:(NSInteger)page completion:(ScriptBloxListCompletion)completion;
- (void)searchScriptsWithQuery:(NSString *)query page:(NSInteger)page completion:(ScriptBloxListCompletion)completion;
- (void)resolveScriptSourceForEntry:(ScriptBloxEntry *)entry completion:(ScriptBloxCodeCompletion)completion;
@end

NS_ASSUME_NONNULL_END
