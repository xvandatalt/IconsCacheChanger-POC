#import "RootHelper.h"
#import <spawn.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <sys/wait.h>
#import <signal.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

extern char **environ;

#define POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE 1
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t * __restrict, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t * __restrict, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t * __restrict, gid_t);

static int copyFileRaw(const char *srcPath, const char *dstPath, BOOL preserveDstMeta) {
    struct stat origStat;
    BOOL hasOrigStat = (preserveDstMeta && stat(dstPath, &origStat) == 0);

    FILE *inFile = fopen(srcPath, "rb");
    if (!inFile) {
        fprintf(stderr, "Failed to open src %s: %s\n", srcPath, strerror(errno));
        return 1;
    }

    // Write to a temporary sibling file, then atomically rename over dstPath
    NSString *dstStr = [NSString stringWithUTF8String:dstPath];
    NSString *tmpStr = [dstStr stringByAppendingFormat:@".poc_%d.tmp", getpid()];
    const char *tmpPath = [tmpStr UTF8String];

    FILE *outFile = fopen(tmpPath, "wb");
    if (!outFile) {
        fprintf(stderr, "Failed to open tmp %s: %s\n", tmpPath, strerror(errno));
        fclose(inFile);
        return 2;
    }

    uint8_t buf[65536];
    size_t n = 0;
    while ((n = fread(buf, 1, sizeof(buf), inFile)) > 0) {
        if (fwrite(buf, 1, n, outFile) != n) {
            fprintf(stderr, "Write error to %s: %s\n", tmpPath, strerror(errno));
            fclose(inFile);
            fclose(outFile);
            unlink(tmpPath);
            return 3;
        }
    }

    fflush(outFile);
    fsync(fileno(outFile));
    fclose(inFile);
    fclose(outFile);

    if (hasOrigStat) {
        chown(tmpPath, origStat.st_uid, origStat.st_gid);
        chmod(tmpPath, origStat.st_mode & 07777);
    } else {
        chmod(tmpPath, 0644);
    }

    if (rename(tmpPath, dstPath) != 0) {
        fprintf(stderr, "rename %s -> %s failed: %s\n", tmpPath, dstPath, strerror(errno));
        unlink(tmpPath);
        return 4;
    }

    printf("OK: %s -> %s\n", srcPath, dstPath);
    return 0;
}

static int killProcessByName(const char *targetName, int sig) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0) {
        return -1;
    }
    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(size);
    if (!procs) return -1;

    int killed = 0;
    if (sysctl(mib, 4, procs, &size, NULL, 0) == 0) {
        size_t count = size / sizeof(struct kinfo_proc);
        for (size_t i = 0; i < count; i++) {
            const char *name = procs[i].kp_proc.p_comm;
            if (strcmp(name, targetName) == 0) {
                pid_t pid = procs[i].kp_proc.p_pid;
                if (pid > 1) {
                    if (kill(pid, sig) == 0) {
                        printf("Killed %s (pid %d) with sig %d\n", name, pid, sig);
                        killed++;
                    } else {
                        fprintf(stderr, "Failed to kill %s (pid %d): %s\n", name, pid, strerror(errno));
                    }
                }
            }
        }
    }
    free(procs);
    return killed;
}

int runRootHelper(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "Usage: --root-helper <copy-out|write-in|respring> [args...]\n");
            return 10;
        }
        const char *cmd = argv[2];
        if (strcmp(cmd, "copy-out") == 0 && argc >= 5) {
            return copyFileRaw(argv[3], argv[4], NO);
        } else if (strcmp(cmd, "write-in") == 0 && argc >= 5) {
            return copyFileRaw(argv[3], argv[4], YES);
        } else if (strcmp(cmd, "respring") == 0) {
            killProcessByName("iconservicesagent", SIGKILL);
            killProcessByName("com.apple.iconservices", SIGKILL);
            usleep(150000);
            int k = killProcessByName("SpringBoard", SIGKILL);
            return (k > 0) ? 0 : 1;
        } else if (strcmp(cmd, "whoami") == 0) {
            printf("uid=%u euid=%u gid=%u egid=%u\n", getuid(), geteuid(), getgid(), getegid());
            return 0;
        }
        fprintf(stderr, "Unknown root-helper command: %s\n", cmd);
        return 11;
    }
}

int spawnRootHelper(NSArray<NSString *> *args, NSString * _Nullable * _Nullable outputOut) {
    NSString *execPath = [[NSBundle mainBundle] executablePath];
    if (!execPath) return -1;

    NSMutableArray<NSString *> *fullArgs = [NSMutableArray arrayWithObject:execPath];
    [fullArgs addObject:@"--root-helper"];
    [fullArgs addObjectsFromArray:args];

    size_t count = fullArgs.count;
    char **cArgs = (char **)calloc(count + 1, sizeof(char *));
    for (size_t i = 0; i < count; i++) {
        cArgs[i] = strdup([fullArgs[i] UTF8String]);
    }

    int pipefd[2];
    BOOL hasPipe = (pipe(pipefd) == 0);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    if (hasPipe) {
        posix_spawn_file_actions_addclose(&actions, pipefd[0]);
        posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDOUT_FILENO);
        posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDERR_FILENO);
        posix_spawn_file_actions_addclose(&actions, pipefd[1]);
    }

    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE);
    posix_spawnattr_set_persona_uid_np(&attr, 0);
    posix_spawnattr_set_persona_gid_np(&attr, 0);

    pid_t pid = 0;
    int spawnErr = posix_spawn(&pid, [execPath UTF8String], &actions, &attr, cArgs, environ);

    posix_spawnattr_destroy(&attr);
    posix_spawn_file_actions_destroy(&actions);
    for (size_t i = 0; i < count; i++) free(cArgs[i]);
    free(cArgs);

    NSMutableData *outData = [NSMutableData data];
    if (hasPipe) {
        close(pipefd[1]);
        if (spawnErr == 0) {
            uint8_t buf[1024];
            ssize_t r = 0;
            while ((r = read(pipefd[0], buf, sizeof(buf))) > 0) {
                [outData appendBytes:buf length:(NSUInteger)r];
            }
        }
        close(pipefd[0]);
    }

    if (outputOut) {
        *outputOut = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] ?: @"";
    }

    if (spawnErr != 0) {
        if (outputOut) {
            *outputOut = [NSString stringWithFormat:@"posix_spawn failed: %d (%s)", spawnErr, strerror(spawnErr)];
        }
        return spawnErr;
    }

    int status = 0;
    waitpid(pid, &status, 0);
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    return -2;
}
