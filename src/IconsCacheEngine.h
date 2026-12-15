#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface IconsCacheEntry : NSObject
@property (nonatomic, copy) NSString *dataUUID;
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, assign) double widthPt;
@property (nonatomic, assign) double heightPt;
@property (nonatomic, assign) uint32_t scale;
@property (nonatomic, assign) double minSizePt;
@property (nonatomic, assign) NSUInteger storeOffset;
@end

@interface IconsCacheEngine : NSObject

+ (NSString *)iconsCacheDirectory;
+ (NSString *)backupDirectory;

/// Queries IconServices.framework for the 16-byte digest UUID of a bundle identifier.
+ (nullable NSUUID *)digestUUIDForBundleIdentifier:(NSString *)bundleID log:(NSMutableString *)log;

/// Scans store.index for all entries matching the given 16-byte key UUID.
+ (NSArray<IconsCacheEntry *> *)findEntriesForKeyUUID:(NSUUID *)keyUUID log:(NSMutableString *)log;

/// Decodes a .isdata file (via root helper copy-out) into a UIImage for preview.
+ (nullable UIImage *)decodeIsDataAtPath:(NSString *)isDataPath
                                 isMasked:(BOOL * _Nullable)isMaskedOut
                                      log:(NSMutableString *)log;

/// Generates an unmistakable default test icon for Safari.
+ (UIImage *)generateTestSafariIcon;

/// Backs up and patches all given .isdata entries with the supplied replacement image.
+ (BOOL)applyImage:(UIImage *)replacementImage
         toEntries:(NSArray<IconsCacheEntry *> *)entries
               log:(NSMutableString *)log;

/// Restores all backed-up .isdata files back into IconsCache.
+ (BOOL)restoreBackupsWithLog:(NSMutableString *)log;

@end

NS_ASSUME_NONNULL_END
