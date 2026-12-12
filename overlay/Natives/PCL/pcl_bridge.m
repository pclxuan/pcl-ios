#import "pcl_bridge.h"
#import "PLProfiles.h"

// Amethyst 工程里的全局窗口与启动入口
extern UIWindow *mainWindow;
extern void UIKit_launchMinecraftSurfaceVC(UIWindow *window, NSDictionary *metadata);

NSString *PCL_gameDir(void) {
    const char *dir = getenv("GAME_DIR");
    if (dir == NULL || strlen(dir) == 0) {
        return NSTemporaryDirectory();
    }
    return @(dir);
}

int PCL_startMinecraft(NSString *versionId, NSDictionary *metadata) {
    if (metadata == nil) {
        NSLog(@"[PCL] 启动参数不完整：metadata=nil");
        return -1;
    }
    // Swift 侧没给出版本目录名时，退回 JSON 里的 id
    if (versionId.length == 0) {
        id rawId = metadata[@"id"];
        versionId = [rawId isKindOfClass:[NSString class]] ? rawId : nil;
    }
    if (versionId.length == 0) {
        NSLog(@"[PCL] 版本号为空，metadata keys=%@", metadata.allKeys);
        return -1;
    }

    // 把当前 PCL 实例对齐到 Amethyst 的 profile，它内部的 JavaLauncher 会按
    // selectedProfile.lastVersionId 去 GAME_DIR/versions/<id> 找文件
    PLProfiles *profiles = [PLProfiles current];
    NSMutableDictionary *all = profiles.profiles;
    NSString *name = profiles.selectedProfileName;
    if (name.length == 0 || all[name] == nil) {
        name = @"(Default)";
        all[name] = [@{@"name": name, @"lastVersionId": versionId} mutableCopy];
        profiles.profileDict[@"selectedProfile"] = name;
    }
    NSMutableDictionary *profile = all[name];
    profile[@"lastVersionId"] = versionId;
    if (metadata[@"id"]) {
        profile[@"name"] = profile[@"name"] ?: metadata[@"id"];
    }
    [profiles save];
    NSLog(@"[PCL] profile %@ -> lastVersionId=%@", name, versionId);

    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = mainWindow;
        if (window == nil) {
            window = UIApplication.sharedApplication.windows.firstObject;
        }
        if (window == nil) {
            NSLog(@"[PCL] 找不到可用窗口，放弃启动");
            return;
        }
        NSLog(@"[PCL] 交给 Amethyst 内核：version=%@", versionId);
        UIKit_launchMinecraftSurfaceVC(window, metadata);
    });
    return 0;
}
