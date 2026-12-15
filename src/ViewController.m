#import "ViewController.h"
#import "IconsCacheEngine.h"
#import "RootHelper.h"
#import <PhotosUI/PhotosUI.h>

static NSString * const kTargetBundleID = @"com.apple.mobilesafari";

@interface ViewController () <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIImageView *currentIconView;
@property (nonatomic, strong) UIImageView *replacementIconView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, strong) UIImage *selectedReplacementImage;
@property (nonatomic, strong) NSArray<IconsCacheEntry *> *matchedEntries;
@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"IconsCache POC";
    if (@available(iOS 13.0, *)) {
        self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    } else {
        self.view.backgroundColor = [UIColor whiteColor];
    }

    self.selectedReplacementImage = [IconsCacheEngine generateTestSafariIcon];
    [self setupUI];
    [self appendLog:@"IconsCacheChanger-POC ready.\nTarget: Safari (com.apple.mobilesafari)\nTap 'Scan Safari Cache' to inspect.\n"];
}

- (UIButton *)makeButtonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 12;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn.heightAnchor constraintEqualToConstant:46].active = YES;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)setupUI {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32]
    ]];

    // Preview card
    UIView *previewCard = [[UIView alloc] init];
    previewCard.layer.cornerRadius = 16;
    if (@available(iOS 13.0, *)) {
        previewCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    } else {
        previewCard.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    }

    UIStackView *previewRow = [[UIStackView alloc] init];
    previewRow.axis = UILayoutConstraintAxisHorizontal;
    previewRow.distribution = UIStackViewDistributionFillEqually;
    previewRow.spacing = 16;
    previewRow.translatesAutoresizingMaskIntoConstraints = NO;
    [previewCard addSubview:previewRow];

    self.currentIconView = [[UIImageView alloc] init];
    self.currentIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.currentIconView.layer.cornerRadius = 18;
    self.currentIconView.clipsToBounds = YES;
    self.currentIconView.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.15];
    [self.currentIconView.widthAnchor constraintEqualToConstant:80].active = YES;
    [self.currentIconView.heightAnchor constraintEqualToConstant:80].active = YES;

    self.replacementIconView = [[UIImageView alloc] initWithImage:self.selectedReplacementImage];
    self.replacementIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.replacementIconView.layer.cornerRadius = 18;
    self.replacementIconView.clipsToBounds = YES;
    [self.replacementIconView.widthAnchor constraintEqualToConstant:80].active = YES;
    [self.replacementIconView.heightAnchor constraintEqualToConstant:80].active = YES;

    [previewRow addArrangedSubview:[self wrapPreview:self.currentIconView title:@"Current Cache"]];
    [previewRow addArrangedSubview:[self wrapPreview:self.replacementIconView title:@"New Icon"]];

    [NSLayoutConstraint activateConstraints:@[
        [previewRow.topAnchor constraintEqualToAnchor:previewCard.topAnchor constant:16],
        [previewRow.bottomAnchor constraintEqualToAnchor:previewCard.bottomAnchor constant:-16],
        [previewRow.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor constant:16],
        [previewRow.trailingAnchor constraintEqualToAnchor:previewCard.trailingAnchor constant:-16]
    ]];
    [stack addArrangedSubview:previewCard];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.text = @"Target: Safari (com.apple.mobilesafari)";
    self.statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;
    [stack addArrangedSubview:self.statusLabel];

    // Action buttons
    [stack addArrangedSubview:[self makeButtonWithTitle:@"1. Scan Safari in IconsCache"
                                                  color:[UIColor systemBlueColor]
                                                 action:@selector(onScanTapped)]];
    [stack addArrangedSubview:[self makeButtonWithTitle:@"2. Pick Custom Icon (Photos)"
                                                  color:[UIColor systemIndigoColor]
                                                 action:@selector(onPickPhotoTapped)]];
    [stack addArrangedSubview:[self makeButtonWithTitle:@"3. Apply Icon to Safari Cache"
                                                  color:[UIColor systemGreenColor]
                                                 action:@selector(onApplyTapped)]];

    UIStackView *bottomRow = [[UIStackView alloc] init];
    bottomRow.axis = UILayoutConstraintAxisHorizontal;
    bottomRow.distribution = UIStackViewDistributionFillEqually;
    bottomRow.spacing = 10;
    [bottomRow addArrangedSubview:[self makeButtonWithTitle:@"Restore Backup"
                                                      color:[UIColor systemOrangeColor]
                                                     action:@selector(onRestoreTapped)]];
    [bottomRow addArrangedSubview:[self makeButtonWithTitle:@"Respring"
                                                      color:[UIColor systemRedColor]
                                                     action:@selector(onRespringTapped)]];
    [stack addArrangedSubview:bottomRow];

    // Log view + copy button
    UIStackView *logHeader = [[UIStackView alloc] init];
    logHeader.axis = UILayoutConstraintAxisHorizontal;
    UILabel *logTitle = [[UILabel alloc] init];
    logTitle.text = @"Diagnostic Log";
    logTitle.font = [UIFont boldSystemFontOfSize:13];
    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [copyBtn setTitle:@"Copy Log" forState:UIControlStateNormal];
    [copyBtn addTarget:self action:@selector(onCopyLogTapped) forControlEvents:UIControlEventTouchUpInside];
    [logHeader addArrangedSubview:logTitle];
    [logHeader addArrangedSubview:copyBtn];
    [stack addArrangedSubview:logHeader];

    self.logView = [[UITextView alloc] init];
    self.logView.editable = NO;
    self.logView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.logView.layer.cornerRadius = 12;
    if (@available(iOS 13.0, *)) {
        self.logView.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    } else {
        self.logView.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    }
    [self.logView.heightAnchor constraintEqualToConstant:260].active = YES;
    [stack addArrangedSubview:self.logView];
}

- (UIView *)wrapPreview:(UIImageView *)imgView title:(NSString *)title {
    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.alignment = UIStackViewAlignmentCenter;
    col.spacing = 8;
    [col addArrangedSubview:imgView];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [col addArrangedSubview:lbl];
    return col;
}

- (void)appendLog:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.logView.text = [self.logView.text stringByAppendingString:text];
        if (self.logView.text.length > 0) {
            NSRange bottom = NSMakeRange(self.logView.text.length - 1, 1);
            [self.logView scrollRangeToVisible:bottom];
        }
    });
}

- (void)onScanTapped {
    self.logView.text = @"";
    [self appendLog:@"--- Scanning Safari in IconsCache ---\n"];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *log = [NSMutableString string];

        NSString *whoamiOut = nil;
        int rc = spawnRootHelper(@[@"whoami"], &whoamiOut);
        [log appendFormat:@"[ROOT] whoami rc=%d: %@\n", rc, [whoamiOut stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]]];

        NSUUID *digest = [IconsCacheEngine digestUUIDForBundleIdentifier:kTargetBundleID log:log];
        NSArray<IconsCacheEntry *> *entries = @[];
        if (digest) {
            entries = [IconsCacheEngine findEntriesForKeyUUID:digest log:log];
        }

        UIImage *previewImg = nil;
        for (IconsCacheEntry *e in entries) {
            BOOL isMasked = NO;
            UIImage *decoded = [IconsCacheEngine decodeIsDataAtPath:e.filePath isMasked:&isMasked log:log];
            if (decoded) {
                [log appendFormat:@"[PREVIEW] Decoded %@ (masked=%@)\n", e.filePath.lastPathComponent, isMasked ? @"YES" : @"NO"];
                if (!previewImg || isMasked) {
                    previewImg = decoded;
                    if (isMasked) break;
                }
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self.matchedEntries = entries;
            self.currentIconView.image = previewImg;
            self.statusLabel.text = [NSString stringWithFormat:@"Matched %lu .isdata file(s) for Safari", (unsigned long)entries.count];
            [self appendLog:log];
        });
    });
}

- (void)onPickPhotoTapped {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.selectionLimit = 1;
        config.filter = [PHPickerFilter imagesFilter];
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *first = results.firstObject;
    if (!first) return;
    if ([first.itemProvider canLoadObjectOfClass:[UIImage class]]) {
        [first.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            if ([object isKindOfClass:[UIImage class]]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.selectedReplacementImage = (UIImage *)object;
                    self.replacementIconView.image = self.selectedReplacementImage;
                    [self appendLog:@"[OK] Selected custom image from Photos.\n"];
                });
            }
        }];
    }
}

- (void)onApplyTapped {
    if (self.matchedEntries.count == 0) {
        [self appendLog:@"[WARN] Please tap '1. Scan Safari in IconsCache' first.\n"];
        return;
    }
    [self appendLog:@"\n--- Applying New Icon ---\n"];
    UIImage *img = self.selectedReplacementImage;
    NSArray<IconsCacheEntry *> *entries = self.matchedEntries;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *log = [NSMutableString string];
        BOOL ok = [IconsCacheEngine applyImage:img toEntries:entries log:log];
        UIImage *updatedPreview = nil;
        if (ok && entries.firstObject) {
            updatedPreview = [IconsCacheEngine decodeIsDataAtPath:entries.firstObject.filePath isMasked:NULL log:log];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (updatedPreview) self.currentIconView.image = updatedPreview;
            [self appendLog:log];
        });
    });
}

- (void)onRestoreTapped {
    [self appendLog:@"\n--- Restoring Original Safari Icon ---\n"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *log = [NSMutableString string];
        [IconsCacheEngine restoreBackupsWithLog:log];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self appendLog:log];
        });
    });
}

- (void)onRespringTapped {
    [self appendLog:@"\n--- Triggering Respring ---\n"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *out = nil;
        int rc = spawnRootHelper(@[@"respring"], &out);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self appendLog:[NSString stringWithFormat:@"[RESPRING] rc=%d %@\n", rc, out]];
        });
    });
}

- (void)onCopyLogTapped {
    [UIPasteboard generalPasteboard].string = self.logView.text ?: @"";
    self.statusLabel.text = @"Diagnostic log copied to clipboard!";
}

@end
