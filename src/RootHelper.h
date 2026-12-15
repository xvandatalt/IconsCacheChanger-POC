#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Entry point when the binary is spawned with `--root-helper ...`.
/// Returns an exit code (0 on success).
int runRootHelper(int argc, char * _Nonnull argv[_Nonnull]);

/// Spawns this app's own executable as uid=0, gid=0 via TrollStore's persona-mgmt entitlement.
int spawnRootHelper(NSArray<NSString *> *args, NSString * _Nullable * _Nullable outputOut);

NS_ASSUME_NONNULL_END
