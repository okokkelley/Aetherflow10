#import "overlay_ui.h"
#import "scriptblox_client.h"
#import <UIKit/UIKit.h>
#include "execution_engine.hpp"

@interface RbxExecutorOverlay () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UIButton *floatingToggleBtn;
@property (nonatomic, strong) UIView *editorPanel;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIView *editorContainer;
@property (nonatomic, strong) UITextView *scriptInputView;
@property (nonatomic, strong) UIView *hubContainer;
@property (nonatomic, strong) UISearchBar *hubSearchBar;
@property (nonatomic, strong) UITableView *hubTableView;
@property (nonatomic, strong) UILabel *hubStatusLabel;
@property (nonatomic, strong) NSArray<ScriptBloxEntry *> *hubEntries;
@property (nonatomic, assign) BOOL hubLoadedOnce;
@property (nonatomic, assign) BOOL isPanelVisible;
@end

@implementation RbxExecutorOverlay

+ (instancetype)sharedInstance {
    static RbxExecutorOverlay *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[RbxExecutorOverlay alloc] init];
    });
    return instance;
}

- (UIWindow *)activeKeyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *window in windowScene.windows) {
                if (window.isKeyWindow) return window;
            }
            return windowScene.windows.firstObject;
        }
    }
    return nil;
}

- (void)installOverlay {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *keyWindow = [self activeKeyWindow];
        if (!keyWindow) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self installOverlay];
            });
            return;
        }

        if (self.floatingToggleBtn) return;
        self.hubEntries = @[];

        self.floatingToggleBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        self.floatingToggleBtn.frame = CGRectMake(24, 90, 50, 50);
        self.floatingToggleBtn.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.13 alpha:0.95];
        self.floatingToggleBtn.layer.cornerRadius = 25.0;
        self.floatingToggleBtn.clipsToBounds = YES;
        self.floatingToggleBtn.layer.borderWidth = 1.5;
        self.floatingToggleBtn.layer.borderColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:0.9].CGColor;

        NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"AppIcon1024" ofType:@"png"];
        UIImage *logoImg = iconPath ? [UIImage imageWithContentsOfFile:iconPath] : nil;
        if (logoImg) {
            [self.floatingToggleBtn setImage:logoImg forState:UIControlStateNormal];
        } else {
            [self.floatingToggleBtn setTitle:@"AF" forState:UIControlStateNormal];
            [self.floatingToggleBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            self.floatingToggleBtn.titleLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightBold];
        }
        [self.floatingToggleBtn addTarget:self action:@selector(toggleEditorVisibility) forControlEvents:UIControlEventTouchUpInside];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self.floatingToggleBtn addGestureRecognizer:pan];
        [keyWindow addSubview:self.floatingToggleBtn];

        CGFloat panelW = MIN(keyWindow.bounds.size.width - 32.0, 500.0);
        CGFloat panelH = MIN(keyWindow.bounds.size.height - 80.0, 310.0);
        self.editorPanel = [[UIView alloc] initWithFrame:CGRectMake(
            (keyWindow.bounds.size.width - panelW) * 0.5,
            (keyWindow.bounds.size.height - panelH) * 0.45,
            panelW,
            panelH
        )];
        self.editorPanel.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:0.96];
        self.editorPanel.layer.cornerRadius = 14.0;
        self.editorPanel.layer.borderWidth = 1.0;
        self.editorPanel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
        self.editorPanel.hidden = YES;

        UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, 140, 26)];
        header.text = @"AetherFlow";
        header.textColor = [UIColor colorWithRed:0.55 green:0.82 blue:1.0 alpha:1.0];
        header.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightBold];
        [self.editorPanel addSubview:header];

        self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Editor", @"ScriptBlox"]];
        self.tabControl.frame = CGRectMake(panelW - 196, 9, 184, 28);
        self.tabControl.selectedSegmentIndex = 0;
        self.tabControl.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        self.tabControl.selectedSegmentTintColor = [UIColor colorWithRed:0.18 green:0.52 blue:0.95 alpha:1.0];
        [self.tabControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
        [self.tabControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor lightGrayColor], NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightMedium]} forState:UIControlStateNormal];
        [self.tabControl addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
        [self.editorPanel addSubview:self.tabControl];

        CGRect contentFrame = CGRectMake(0, 44, panelW, panelH - 44);

        self.editorContainer = [[UIView alloc] initWithFrame:contentFrame];
        self.scriptInputView = [[UITextView alloc] initWithFrame:CGRectMake(12, 0, panelW - 24, contentFrame.size.height - 50)];
        self.scriptInputView.backgroundColor = [UIColor colorWithRed:0.05 green:0.05 blue:0.07 alpha:1.0];
        self.scriptInputView.textColor = [UIColor colorWithRed:0.90 green:0.93 blue:0.98 alpha:1.0];
        self.scriptInputView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
        self.scriptInputView.autocorrectionType = UITextAutocorrectionTypeNo;
        self.scriptInputView.autocapitalizationType = UITextAutapitalizationTypeNone;
        self.scriptInputView.layer.cornerRadius = 8.0;
        self.scriptInputView.text = @"print('AetherFlow iOS + ScriptBlox synced')";
        [self.editorContainer addSubview:self.scriptInputView];

        UIButton *execBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        execBtn.frame = CGRectMake(12, contentFrame.size.height - 42, 105, 32);
        execBtn.backgroundColor = [UIColor colorWithRed:0.18 green:0.52 blue:0.95 alpha:1.0];
        execBtn.layer.cornerRadius = 6.0;
        [execBtn setTitle:@"Execute" forState:UIControlStateNormal];
        [execBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        execBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        [execBtn addTarget:self action:@selector(onExecuteTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.editorContainer addSubview:execBtn];

        UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        clearBtn.frame = CGRectMake(125, contentFrame.size.height - 42, 75, 32);
        clearBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        clearBtn.layer.cornerRadius = 6.0;
        [clearBtn setTitle:@"Clear" forState:UIControlStateNormal];
        [clearBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        clearBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        [clearBtn addTarget:self action:@selector(onClearTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.editorContainer addSubview:clearBtn];

        UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        pasteBtn.frame = CGRectMake(208, contentFrame.size.height - 42, 95, 32);
        pasteBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        pasteBtn.layer.cornerRadius = 6.0;
        [pasteBtn setTitle:@"Clipboard" forState:UIControlStateNormal];
        [pasteBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        pasteBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        [pasteBtn addTarget:self action:@selector(onClipboardTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.editorContainer addSubview:pasteBtn];

        [self.editorPanel addSubview:self.editorContainer];

        self.hubContainer = [[UIView alloc] initWithFrame:contentFrame];
        self.hubContainer.hidden = YES;

        self.hubSearchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(8, 0, panelW - 16, 36)];
        self.hubSearchBar.delegate = self;
        self.hubSearchBar.placeholder = @"Search ScriptBlox (e.g. Blox Fruits, Infinite Yield)...";
        self.hubSearchBar.searchBarStyle = UISearchBarStyleMinimal;
        self.hubSearchBar.barStyle = UIBarStyleBlack;
        self.hubSearchBar.tintColor = [UIColor colorWithRed:0.35 green:0.70 blue:1.0 alpha:1.0];
        [self.hubContainer addSubview:self.hubSearchBar];

        self.hubStatusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 36, panelW - 28, 18)];
        self.hubStatusLabel.text = @"Tap ScriptBlox to sync trending scripts";
        self.hubStatusLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        self.hubStatusLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
        [self.hubContainer addSubview:self.hubStatusLabel];

        self.hubTableView = [[UITableView alloc] initWithFrame:CGRectMake(12, 56, panelW - 24, contentFrame.size.height - 64) style:UITableViewStylePlain];
        self.hubTableView.dataSource = self;
        self.hubTableView.delegate = self;
        self.hubTableView.backgroundColor = [UIColor colorWithRed:0.05 green:0.05 blue:0.07 alpha:1.0];
        self.hubTableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        self.hubTableView.layer.cornerRadius = 8.0;
        self.hubTableView.rowHeight = 54.0;
        [self.hubContainer addSubview:self.hubTableView];

        [self.editorPanel addSubview:self.hubContainer];
        [keyWindow addSubview:self.editorPanel];
    });
}

- (void)handlePan:(UIPanGestureRecognizer *)recognizer {
    UIView *target = recognizer.view;
    CGPoint translation = [recognizer translationInView:target.superview];
    target.center = CGPointMake(target.center.x + translation.x, target.center.y + translation.y);
    [recognizer setTranslation:CGPointZero inView:target.superview];
}

- (void)toggleEditorVisibility {
    self.isPanelVisible = !self.isPanelVisible;
    self.editorPanel.hidden = !self.isPanelVisible;
    if (!self.isPanelVisible) {
        [self.scriptInputView resignFirstResponder];
        [self.hubSearchBar resignFirstResponder];
    }
}

- (void)onTabChanged:(UISegmentedControl *)sender {
    BOOL showHub = (sender.selectedSegmentIndex == 1);
    self.editorContainer.hidden = showHub;
    self.hubContainer.hidden = !showHub;
    [self.scriptInputView resignFirstResponder];
    [self.hubSearchBar resignFirstResponder];

    if (showHub && !self.hubLoadedOnce) {
        self.hubLoadedOnce = YES;
        [self loadTrendingFromScriptBlox];
    }
}

- (void)loadTrendingFromScriptBlox {
    self.hubStatusLabel.text = @"Syncing trending scripts from scriptblox.com...";
    [[ScriptBloxClient sharedClient] fetchTrendingScriptsPage:1 completion:^(NSArray<ScriptBloxEntry *> *entries, NSError *error) {
        if (error) {
            self.hubStatusLabel.text = [NSString stringWithFormat:@"Sync failed: %@", error.localizedDescription];
            return;
        }
        self.hubEntries = entries ?: @[];
        self.hubStatusLabel.text = [NSString stringWithFormat:@"Loaded %lu scripts from ScriptBlox", (unsigned long)self.hubEntries.count];
        [self.hubTableView reloadData];
    }];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *q = searchBar.text ?: @"";
    self.hubStatusLabel.text = [NSString stringWithFormat:@"Searching ScriptBlox for "%@"...", q];
    [[ScriptBloxClient sharedClient] searchScriptsWithQuery:q page:1 completion:^(NSArray<ScriptBloxEntry *> *entries, NSError *error) {
        if (error) {
            self.hubStatusLabel.text = [NSString stringWithFormat:@"Search error: %@", error.localizedDescription];
            return;
        }
        self.hubEntries = entries ?: @[];
        self.hubStatusLabel.text = [NSString stringWithFormat:@"Found %lu results for "%@"", (unsigned long)self.hubEntries.count, q];
        [self.hubTableView reloadData];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.hubEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellId = @"ScriptBloxCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];

        UIButton *runChip = [UIButton buttonWithType:UIButtonTypeSystem];
        runChip.frame = CGRectMake(0, 0, 56, 26);
        runChip.backgroundColor = [UIColor colorWithRed:0.18 green:0.52 blue:0.95 alpha:1.0];
        runChip.layer.cornerRadius = 5.0;
        [runChip setTitle:@"Run" forState:UIControlStateNormal];
        [runChip setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        runChip.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
        [runChip addTarget:self action:@selector(onRowRunTapped:) forControlEvents:UIControlEventTouchUpInside];
        cell.accessoryView = runChip;
    }

    ScriptBloxEntry *entry = self.hubEntries[indexPath.row];
    NSString *badge = entry.verified ? @" [Verified]" : @"";
    NSString *keyTag = entry.keySystem ? @" • Key" : @" • Keyless";
    NSString *patchTag = entry.isPatched ? @" • Patched" : @"";
    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", entry.title, badge];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@%@ • %ld views", entry.gameName, keyTag, patchTag, (long)entry.views];
    cell.accessoryView.tag = indexPath.row;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    ScriptBloxEntry *entry = self.hubEntries[indexPath.row];
    self.hubStatusLabel.text = [NSString stringWithFormat:@"Loading "%@" into editor...", entry.title];

    [[ScriptBloxClient sharedClient] resolveScriptSourceForEntry:entry completion:^(NSString *scriptCode, NSError *error) {
        if (error || scriptCode.length == 0) {
            self.hubStatusLabel.text = [NSString stringWithFormat:@"Failed to fetch script: %@", error.localizedDescription];
            return;
        }
        self.scriptInputView.text = scriptCode;
        self.tabControl.selectedSegmentIndex = 0;
        [self onTabChanged:self.tabControl];
    }];
}

- (void)onRowRunTapped:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.hubEntries.count) return;
    ScriptBloxEntry *entry = self.hubEntries[row];
    self.hubStatusLabel.text = [NSString stringWithFormat:@"Fetching & running "%@"...", entry.title];

    [[ScriptBloxClient sharedClient] resolveScriptSourceForEntry:entry completion:^(NSString *scriptCode, NSError *error) {
        if (error || scriptCode.length == 0) {
            self.hubStatusLabel.text = [NSString stringWithFormat:@"Run failed: %@", error.localizedDescription];
            return;
        }
        self.scriptInputView.text = scriptCode;
        self.hubStatusLabel.text = [NSString stringWithFormat:@"Queued "%@"", entry.title];
        rbx::exec::enqueue_script(std::string([scriptCode UTF8String]));
    }];
}

- (void)onExecuteTapped {
    NSString *code = self.scriptInputView.text;
    if (code.length == 0) return;
    rbx::exec::enqueue_script(std::string([code UTF8String]));
}

- (void)onClearTapped {
    self.scriptInputView.text = @"";
}

- (void)onClipboardTapped {
    NSString *clip = [UIPasteboard generalPasteboard].string;
    if (clip.length > 0) {
        rbx::exec::enqueue_script(std::string([clip UTF8String]));
    }
}

@end
