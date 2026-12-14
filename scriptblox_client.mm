#import "scriptblox_client.h"

@implementation ScriptBloxEntry
@end

@interface ScriptBloxClient ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSCache<NSString *, NSString *> *scriptSourceCache;
@end

@implementation ScriptBloxClient

+ (instancetype)sharedClient {
    static ScriptBloxClient *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ScriptBloxClient alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 12.0;
        cfg.HTTPAdditionalHeaders = @{
            @"Accept": @"application/json",
            @"User-Agent": @"AetherFlow-iOS/1.3.1"
        };
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _scriptSourceCache = [[NSCache alloc] init];
        _scriptSourceCache.countLimit = 128;
    }
    return self;
}

- (NSArray<ScriptBloxEntry *> *)parseEntriesFromJSONData:(NSData *)data error:(NSError **)outError {
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:outError];
    if (![json isKindOfClass:[NSDictionary class]]) return @[];

    NSDictionary *root = (NSDictionary *)json;
    NSDictionary *result = [root[@"result"] isKindOfClass:[NSDictionary class]] ? root[@"result"] : nil;
    NSArray *rawScripts = [result[@"scripts"] isKindOfClass:[NSArray class]] ? result[@"scripts"] : @[];

    NSMutableArray<ScriptBloxEntry *> *parsed = [NSMutableArray arrayWithCapacity:rawScripts.count];
    for (id item in rawScripts) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)item;

        ScriptBloxEntry *entry = [[ScriptBloxEntry alloc] init];
        entry.scriptId = [dict[@"_id"] isKindOfClass:[NSString class]] ? dict[@"_id"] : @"";
        entry.slug = [dict[@"slug"] isKindOfClass:[NSString class]] ? dict[@"slug"] : @"";
        entry.title = [dict[@"title"] isKindOfClass:[NSString class]] ? dict[@"title"] : @"Untitled Script";

        NSDictionary *gameObj = [dict[@"game"] isKindOfClass:[NSDictionary class]] ? dict[@"game"] : nil;
        entry.gameName = [gameObj[@"name"] isKindOfClass:[NSString class]] ? gameObj[@"name"] : @"Universal";

        if ([dict[@"script"] isKindOfClass:[NSString class]]) {
            entry.scriptBody = dict[@"script"];
            if (entry.slug.length > 0 && entry.scriptBody.length > 0) {
                [self.scriptSourceCache setObject:entry.scriptBody forKey:entry.slug];
            }
        }

        entry.verified = [dict[@"verified"] respondsToSelector:@selector(boolValue)] ? [dict[@"verified"] boolValue] : NO;
        entry.keySystem = [dict[@"key"] respondsToSelector:@selector(boolValue)] ? [dict[@"key"] boolValue] : NO;
        entry.isPatched = [dict[@"isPatched"] respondsToSelector:@selector(boolValue)] ? [dict[@"isPatched"] boolValue] : NO;
        entry.views = [dict[@"views"] respondsToSelector:@selector(integerValue)] ? [dict[@"views"] integerValue] : 0;
        [parsed addObject:entry];
    }
    return parsed;
}

- (void)performListRequestWithURL:(NSURL *)url completion:(ScriptBloxListCompletion)completion {
    NSURLSessionDataTask *task = [self.session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, error);
            });
            return;
        }
        NSError *parseErr = nil;
        NSArray<ScriptBloxEntry *> *entries = [self parseEntriesFromJSONData:data error:&parseErr];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(entries, parseErr);
        });
    }];
    [task resume];
}

- (void)fetchTrendingScriptsPage:(NSInteger)page completion:(ScriptBloxListCompletion)completion {
    NSInteger safePage = MAX(1, page);
    NSString *urlStr = [NSString stringWithFormat:@"https://scriptblox.com/api/script/fetch?page=%ld", (long)safePage];
    [self performListRequestWithURL:[NSURL URLWithString:urlStr] completion:completion];
}

- (void)searchScriptsWithQuery:(NSString *)query page:(NSInteger)page completion:(ScriptBloxListCompletion)completion {
    NSString *trimmed = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        [self fetchTrendingScriptsPage:page completion:completion];
        return;
    }
    NSInteger safePage = MAX(1, page);
    NSString *encoded = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"https://scriptblox.com/api/script/search?q=%@&mode=free&page=%ld", encoded, (long)safePage];
    [self performListRequestWithURL:[NSURL URLWithString:urlStr] completion:completion];
}

- (void)resolveScriptSourceForEntry:(ScriptBloxEntry *)entry completion:(ScriptBloxCodeCompletion)completion {
    if (entry.scriptBody.length > 0) {
        if (completion) completion(entry.scriptBody, nil);
        return;
    }
    if (entry.slug.length > 0) {
        NSString *cached = [self.scriptSourceCache objectForKey:entry.slug];
        if (cached.length > 0) {
            entry.scriptBody = cached;
            if (completion) completion(cached, nil);
            return;
        }
    }
    if (entry.slug.length == 0) {
        NSError *err = [NSError errorWithDomain:@"ScriptBloxClient" code:400 userInfo:@{NSLocalizedDescriptionKey: @"Missing script slug"}];
        if (completion) completion(nil, err);
        return;
    }

    NSString *encodedSlug = [entry.slug stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"https://scriptblox.com/api/script/%@", encodedSlug];
    NSURLSessionDataTask *task = [self.session dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, error);
            });
            return;
        }
        NSError *jsonErr = nil;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
        NSString *resolvedCode = nil;
        if ([json isKindOfClass:[NSDictionary class]]) {
            NSDictionary *scriptObj = [json[@"script"] isKindOfClass:[NSDictionary class]] ? json[@"script"] : nil;
            if ([scriptObj[@"script"] isKindOfClass:[NSString class]]) {
                resolvedCode = scriptObj[@"script"];
            }
        }
        if (resolvedCode.length > 0) {
            entry.scriptBody = resolvedCode;
            [self.scriptSourceCache setObject:resolvedCode forKey:entry.slug];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (resolvedCode.length > 0) {
                if (completion) completion(resolvedCode, nil);
            } else {
                NSError *missingErr = jsonErr ?: [NSError errorWithDomain:@"ScriptBloxClient" code:404 userInfo:@{NSLocalizedDescriptionKey: @"Script body unavailable"}];
                if (completion) completion(nil, missingErr);
            }
        });
    }];
    [task resume];
}

@end
