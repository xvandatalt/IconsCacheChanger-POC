#import "IconsCacheEngine.h"
#import "RootHelper.h"
#import <dlfcn.h>
#import <objc/message.h>

static NSString * const kIconsCacheDir = @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache";

#pragma pack(push, 1)
typedef struct {
    uint32_t version;      // 5
    float    widthPt;      // e.g. 60.0
    float    heightPt;     // e.g. 60.0
    uint32_t scale;        // e.g. 3
    uint32_t payloadSize;  // widthPx * heightPx * 4
    float    minWidthPt;   // e.g. 41.0
    float    minHeightPt;  // e.g. 41.0
    uint32_t flags;        // 0
} ISDataHeader;
#pragma pack(pop)

@implementation IconsCacheEntry
@end

@implementation IconsCacheEngine

+ (NSString *)iconsCacheDirectory {
    return kIconsCacheDir;
}

+ (NSString *)backupDirectory {
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *dir = [docs.firstObject stringByAppendingPathComponent:@"IconsCacheBackup"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

+ (NSString *)workTempDirectory {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"IconsCacheWork"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

+ (nullable NSUUID *)digestUUIDForBundleIdentifier:(NSString *)bundleID log:(NSMutableString *)log {
    void *handle = dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices", RTLD_NOW);
    if (!handle) {
        [log appendFormat:@"[ERR] dlopen IconServices failed: %s\n", dlerror()];
        return nil;
    }

    Class ISIconClass = NSClassFromString(@"ISIcon");
    Class ISBundleIconClass = NSClassFromString(@"ISBundleIcon");
    SEL initSel = NSSelectorFromString(@"initWithBundleIdentifier:");

    id icon = nil;
    if (ISIconClass) {
        id placeholder = [ISIconClass alloc];
        [log appendFormat:@"[INFO] [ISIcon alloc] -> %@\n", NSStringFromClass([placeholder class])];
        if ([placeholder respondsToSelector:initSel]) {
            icon = ((id (*)(id, SEL, id))objc_msgSend)(placeholder, initSel, bundleID);
        }
    }
    if (!icon && ISBundleIconClass) {
        id placeholder = [ISBundleIconClass alloc];
        if ([placeholder respondsToSelector:initSel]) {
            icon = ((id (*)(id, SEL, id))objc_msgSend)(placeholder, initSel, bundleID);
        }
    }
    if (!icon) {
        [log appendFormat:@"[ERR] Failed to instantiate ISIcon/ISBundleIcon for %@\n", bundleID];
        return nil;
    }
    [log appendFormat:@"[OK] Created icon: %@ (%@)\n", NSStringFromClass([icon class]), icon];

    // Ensure at least the standard home screen icon is cached if missing
    Class ISImageDescriptorClass = NSClassFromString(@"ISImageDescriptor");
    if (ISImageDescriptorClass) {
        SEL homeDescSel = NSSelectorFromString(@"imageDescriptorNamed:");
        if ([ISImageDescriptorClass respondsToSelector:homeDescSel]) {
            id desc = ((id (*)(id, SEL, id))objc_msgSend)(ISImageDescriptorClass, homeDescSel, @"com.apple.IconServices.ImageDescriptor.HomeScreen");
            SEL prepSel = NSSelectorFromString(@"prepareImagesForImageDescriptors:");
            if (desc && [icon respondsToSelector:prepSel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(icon, prepSel, @[desc]);
            }
        }
    }

    // Try digest / _digest / _identity.digest
    NSArray<NSString *> *digestSels = @[@"digest", @"_digest", @"UUID", @"_UUID"];
    for (NSString *selName in digestSels) {
        SEL s = NSSelectorFromString(selName);
        if ([icon respondsToSelector:s]) {
            id val = ((id (*)(id, SEL))objc_msgSend)(icon, s);
            if ([val isKindOfClass:[NSUUID class]]) {
                [log appendFormat:@"[OK] [icon %@] = %@\n", selName, [(NSUUID *)val UUIDString]];
                return (NSUUID *)val;
            }
        }
    }

    SEL idSel = NSSelectorFromString(@"_identity");
    if ([icon respondsToSelector:idSel]) {
        id ident = ((id (*)(id, SEL))objc_msgSend)(icon, idSel);
        [log appendFormat:@"[INFO] _identity = %@\n", ident];
        SEL dSel = NSSelectorFromString(@"digest");
        if (ident && [ident respondsToSelector:dSel]) {
            id val = ((id (*)(id, SEL))objc_msgSend)(ident, dSel);
            if ([val isKindOfClass:[NSUUID class]]) {
                [log appendFormat:@"[OK] [_identity digest] = %@\n", [(NSUUID *)val UUIDString]];
                return (NSUUID *)val;
            }
        }
    }

    [log appendString:@"[WARN] Could not extract NSUUID digest from icon\n"];
    return nil;
}

+ (nullable NSData *)readCacheFileAtPath:(NSString *)cachePath log:(NSMutableString *)log {
    // Try direct read first (in case no-sandbox + permissions allow it)
    NSData *direct = [NSData dataWithContentsOfFile:cachePath];
    if (direct && direct.length > 0) {
        return direct;
    }
    // Fall back to root helper copy-out
    NSString *tmpDst = [[self workTempDirectory] stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"read_%@.bin", [[NSUUID UUID] UUIDString]]];
    NSString *out = nil;
    int rc = spawnRootHelper(@[@"copy-out", cachePath, tmpDst], &out);
    if (rc != 0) {
        [log appendFormat:@"[ERR] root copy-out failed (rc=%d): %@\n", rc, out];
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:tmpDst];
    [[NSFileManager defaultManager] removeItemAtPath:tmpDst error:nil];
    return data;
}

+ (NSArray<IconsCacheEntry *> *)findEntriesForKeyUUID:(NSUUID *)keyUUID log:(NSMutableString *)log {
    NSString *indexPath = [kIconsCacheDir stringByAppendingPathComponent:@"store.index"];
    NSData *idxData = [self readCacheFileAtPath:indexPath log:log];
    if (!idxData || idxData.length < 32) {
        [log appendFormat:@"[ERR] Could not read store.index at %@\n", indexPath];
        return @[];
    }

    const uint8_t *bytes = (const uint8_t *)idxData.bytes;
    uint32_t version = 0, valid = 0, entryCount = 0, bucketCount = 0, usedBytes = 0;
    memcpy(&version, bytes + 0, 4);
    memcpy(&valid, bytes + 4, 4);
    memcpy(&entryCount, bytes + 8, 4);
    memcpy(&bucketCount, bytes + 12, 4);
    memcpy(&usedBytes, bytes + 16, 4);
    [log appendFormat:@"[INFO] store.index: len=%lu, ver=%u, valid=%u, entries=%u, buckets=%u, used=%u\n",
     (unsigned long)idxData.length, version, valid, entryCount, bucketCount, usedBytes];

    uuid_t targetBytes;
    [keyUUID getUUIDBytes:targetBytes];

    NSMutableArray<IconsCacheEntry *> *results = [NSMutableArray array];
    NSMutableSet<NSString *> *seenUUIDs = [NSMutableSet set];

    // Scan store.index for the 16-byte key_uuid preceded by flags == 1 (152-byte node layout)
    NSUInteger maxScan = (idxData.length > 152) ? (idxData.length - 120) : 0;
    for (NSUInteger pos = 4; pos < maxScan; pos++) {
        if (bytes[pos] == targetBytes[0] && memcmp(bytes + pos, targetBytes, 16) == 0) {
            uint32_t flags = 0;
            memcpy(&flags, bytes + pos - 4, 4);
            if (flags != 1) continue;

            NSUInteger e = pos - 4;
            if (e + 120 > idxData.length) continue;

            double minSz = 0, w = 0, h = 0;
            uint32_t scale = 0;
            memcpy(&minSz, bytes + e + 20, 8);
            memcpy(&w,     bytes + e + 28, 8);
            memcpy(&h,     bytes + e + 36, 8);
            memcpy(&scale, bytes + e + 44, 4);

            // Sanity-check dimensions
            if (w < 8.0 || w > 1024.0 || h < 8.0 || h > 1024.0 || scale < 1 || scale > 4) {
                continue;
            }

            uuid_t dataUuidBytes;
            memcpy(dataUuidBytes, bytes + e + 64, 16);
            NSUUID *dataUUID = [[NSUUID alloc] initWithUUIDBytes:dataUuidBytes];
            NSString *uuidStr = [dataUUID UUIDString];

            if ([seenUUIDs containsObject:uuidStr]) continue;
            [seenUUIDs addObject:uuidStr];

            IconsCacheEntry *entry = [[IconsCacheEntry alloc] init];
            entry.dataUUID = uuidStr;
            entry.filePath = [kIconsCacheDir stringByAppendingPathComponent:[uuidStr stringByAppendingString:@".isdata"]];
            entry.widthPt = w;
            entry.heightPt = h;
            entry.scale = scale;
            entry.minSizePt = minSz;
            entry.storeOffset = e;
            [results addObject:entry];

            [log appendFormat:@"  -> Found: %@.isdata (%.0fx%.0f @%ux, off=0x%lx)\n",
             uuidStr, w, h, scale, (unsigned long)e];
        }
    }

    // Sort largest (60x60 @3x) first
    [results sortUsingComparator:^NSComparisonResult(IconsCacheEntry *a, IconsCacheEntry *b) {
        double areaA = a.widthPt * a.heightPt * a.scale;
        double areaB = b.widthPt * b.heightPt * b.scale;
        if (areaA > areaB) return NSOrderedAscending;
        if (areaA < areaB) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    [log appendFormat:@"[OK] Total unique .isdata files matched: %lu\n", (unsigned long)results.count];
    return results;
}

+ (nullable UIImage *)decodeIsDataAtPath:(NSString *)isDataPath
                                 isMasked:(BOOL * _Nullable)isMaskedOut
                                      log:(NSMutableString *)log {
    NSData *data = [self readCacheFileAtPath:isDataPath log:log];
    if (!data || data.length < sizeof(ISDataHeader)) {
        return nil;
    }

    ISDataHeader hdr;
    memcpy(&hdr, data.bytes, sizeof(ISDataHeader));
    int wPx = (int)llroundf(hdr.widthPt * (float)hdr.scale);
    int hPx = (int)llroundf(hdr.heightPt * (float)hdr.scale);
    size_t expected = (size_t)wPx * (size_t)hPx * 4;
    if (wPx <= 0 || hPx <= 0 || data.length < sizeof(ISDataHeader) + expected) {
        [log appendFormat:@"[ERR] Invalid .isdata header for %@ (ver=%u, %dx%d, len=%lu)\n",
         isDataPath.lastPathComponent, hdr.version, wPx, hPx, (unsigned long)data.length];
        return nil;
    }

    const uint8_t *pixels = (const uint8_t *)data.bytes + sizeof(ISDataHeader);
    if (isMaskedOut) {
        *isMaskedOut = (pixels[3] == 0);
    }

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, wPx, hPx, 8, wPx * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;

    void *ctxData = CGBitmapContextGetData(ctx);
    memcpy(ctxData, pixels, expected);
    CGImageRef cgImg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cgImg) return nil;

    UIImage *img = [UIImage imageWithCGImage:cgImg scale:(CGFloat)hdr.scale orientation:UIImageOrientationUp];
    CGImageRelease(cgImg);
    return img;
}

+ (UIImage *)generateTestSafariIcon {
    CGSize size = CGSizeMake(180, 180);
    UIGraphicsBeginImageContextWithOptions(size, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    // Rich purple-to-indigo gradient background (unmistakably different from Safari blue)
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[
        (__bridge id)[UIColor colorWithRed:0.42 green:0.10 blue:0.85 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.95 green:0.25 blue:0.55 alpha:1.0].CGColor
    ];
    CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(180, 180), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    // Gold compass ring
    [[UIColor colorWithRed:1.0 green:0.84 blue:0.20 alpha:1.0] setStroke];
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(24, 24, 132, 132)];
    ring.lineWidth = 10;
    [ring stroke];

    // Bold "POC" label centered
    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    para.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:48],
        NSForegroundColorAttributeName: [UIColor whiteColor],
        NSParagraphStyleAttributeName: para
    };
    [@"POC" drawInRect:CGRectMake(0, 62, 180, 60) withAttributes:attrs];

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (BOOL)applyImage:(UIImage *)replacementImage
         toEntries:(NSArray<IconsCacheEntry *> *)entries
               log:(NSMutableString *)log {
    if (entries.count == 0) {
        [log appendString:@"[ERR] No entries to patch.\n"];
        return NO;
    }

    NSString *backupDir = [self backupDirectory];
    NSString *workDir = [self workTempDirectory];
    NSUInteger patchedCount = 0;

    for (IconsCacheEntry *entry in entries) {
        NSString *filename = entry.filePath.lastPathComponent;
        NSString *backupPath = [backupDir stringByAppendingPathComponent:filename];

        // 1. Read original .isdata
        NSData *origData = [self readCacheFileAtPath:entry.filePath log:log];
        if (!origData || origData.length < sizeof(ISDataHeader)) {
            [log appendFormat:@"[SKIP] Cannot read %@\n", filename];
            continue;
        }

        // 2. Save backup once (do not overwrite existing original backup!)
        if (![[NSFileManager defaultManager] fileExistsAtPath:backupPath]) {
            [origData writeToFile:backupPath atomically:YES];
            [log appendFormat:@"[BACKUP] Saved original %@\n", filename];
        }

        ISDataHeader hdr;
        memcpy(&hdr, origData.bytes, sizeof(ISDataHeader));
        int wPx = (int)llroundf(hdr.widthPt * (float)hdr.scale);
        int hPx = (int)llroundf(hdr.heightPt * (float)hdr.scale);
        size_t pixelBytes = (size_t)wPx * (size_t)hPx * 4;
        if (wPx <= 0 || hPx <= 0 || origData.length < sizeof(ISDataHeader) + pixelBytes) {
            [log appendFormat:@"[SKIP] Unexpected size in %@\n", filename];
            continue;
        }

        // 3. Render replacementImage to wPx x hPx RGBA8888
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, wPx, hPx, 8, wPx * 4, cs,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (!ctx) continue;

        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
        // Flip UIKit coords so UIImage draws right-side up in CGBitmapContext
        CGContextTranslateCTM(ctx, 0, hPx);
        CGContextScaleCTM(ctx, 1.0, -1.0);
        UIGraphicsPushContext(ctx);
        [replacementImage drawInRect:CGRectMake(0, 0, wPx, hPx)];
        UIGraphicsPopContext();

        uint8_t *newPixels = (uint8_t *)CGBitmapContextGetData(ctx);
        const uint8_t *origPixels = (const uint8_t *)origData.bytes + sizeof(ISDataHeader);

        // 4. Preserve Apple's exact squircle mask if the original .isdata is masked
        BOOL isMasked = (origPixels[3] == 0);
        if (isMasked) {
            for (size_t i = 0; i < pixelBytes; i += 4) {
                uint8_t maskA = origPixels[i + 3];
                if (maskA == 0) {
                    newPixels[i] = 0;
                    newPixels[i + 1] = 0;
                    newPixels[i + 2] = 0;
                    newPixels[i + 3] = 0;
                } else if (maskA < 255) {
                    uint32_t m = maskA;
                    newPixels[i]     = (uint8_t)((newPixels[i]     * m + 127) / 255);
                    newPixels[i + 1] = (uint8_t)((newPixels[i + 1] * m + 127) / 255);
                    newPixels[i + 2] = (uint8_t)((newPixels[i + 2] * m + 127) / 255);
                    newPixels[i + 3] = (uint8_t)((newPixels[i + 3] * m + 127) / 255);
                }
            }
        }

        // 5. Assemble patched .isdata = [original 32-byte header] + [new RGBA pixels]
        NSMutableData *patched = [NSMutableData dataWithCapacity:sizeof(ISDataHeader) + pixelBytes];
        [patched appendBytes:&hdr length:sizeof(ISDataHeader)];
        [patched appendBytes:newPixels length:pixelBytes];
        CGContextRelease(ctx);

        NSString *tmpSrc = [workDir stringByAppendingPathComponent:filename];
        [patched writeToFile:tmpSrc atomically:YES];

        // 6. Atomically write into IconsCache via root helper
        NSString *out = nil;
        int rc = spawnRootHelper(@[@"write-in", tmpSrc, entry.filePath], &out);
        [[NSFileManager defaultManager] removeItemAtPath:tmpSrc error:nil];

        if (rc == 0) {
            patchedCount++;
            [log appendFormat:@"[PATCHED] %@ (%dx%d, masked=%@)\n", filename, wPx, hPx, isMasked ? @"YES" : @"NO"];
        } else {
            [log appendFormat:@"[ERR] write-in failed for %@ (rc=%d): %@\n", filename, rc, out];
        }
    }

    [log appendFormat:@"[DONE] Patched %lu / %lu files. Tap Respring to reload!\n",
     (unsigned long)patchedCount, (unsigned long)entries.count];
    return patchedCount > 0;
}

+ (BOOL)restoreBackupsWithLog:(NSMutableString *)log {
    NSString *backupDir = [self backupDirectory];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:backupDir error:nil];
    if (files.count == 0) {
        [log appendString:@"[WARN] No backups found to restore.\n"];
        return NO;
    }

    NSUInteger restored = 0;
    for (NSString *filename in files) {
        if (![filename hasSuffix:@".isdata"]) continue;
        NSString *src = [backupDir stringByAppendingPathComponent:filename];
        NSString *dst = [kIconsCacheDir stringByAppendingPathComponent:filename];
        NSString *out = nil;
        int rc = spawnRootHelper(@[@"write-in", src, dst], &out);
        if (rc == 0) {
            restored++;
            [log appendFormat:@"[RESTORED] %@\n", filename];
        } else {
            [log appendFormat:@"[ERR] Restore failed for %@ (rc=%d): %@\n", filename, rc, out];
        }
    }

    [log appendFormat:@"[DONE] Restored %lu backup file(s). Tap Respring to reload!\n", (unsigned long)restored];
    return restored > 0;
}

@end
