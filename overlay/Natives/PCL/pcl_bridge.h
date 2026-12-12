#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Amethyst 的 GAME_DIR（version 文件、libraries、assets 都在这下面）
NSString *PCL_gameDir(void);

/// 用 Amethyst 既有的启动链拉起指定版本。返回 0 表示已排入主队列。
/// metadata 就是该版本的 version JSON（NSDictionary 形式）
int PCL_startMinecraft(NSString *versionId, NSDictionary *metadata);

/// 由 Swift 实现（@_cdecl），把 PCL 的 SwiftUI 界面挂到 window 上
void PCL_launchInitialViewController(UIWindow *window);

NS_ASSUME_NONNULL_END