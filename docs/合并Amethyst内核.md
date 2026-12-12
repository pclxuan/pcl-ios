# 合并 Amethyst 内核：这套补丁做了什么

目标：让你拿到的是**能进游戏的 ipa**，不是一个只会管实例的空壳。

思路：不重写 JVM，直接借用 Amethyst 的启动链，把我们写的 PCL 界面和业务逻辑塞进去。

---

## 一、我改了他工程的哪几处

| 文件 | 改动 | 为什么 |
|---|---|---|
| `Natives/SceneDelegate.m` | `launchInitialViewController(self.window)` → `PCL_launchInitialViewController(self.window)` | 把根视图换成我们的 SwiftUI 界面 |
| `Natives/CMakeLists.txt` | 加 `enable_language(Swift)` + Swift 编译参数 + 把所有 `.swift` 和 `pcl_bridge.m` 加进 `AngelAuraAmethyst` 目标 | 它是 CMake 手工列源文件的工程，不登记就编不到 |
| `Natives/PCL/`（新增） | 我们的全部源码 + `pcl_bridge.h/.m` + `PCLBootstrap.swift` | 界面与业务逻辑 |

补丁脚本：`overlay/apply.sh`，幂等，重复跑不会翻倍。

## 二、启动游戏是怎么接上的

Amethyst 内部真实的启动入口（我从源码里扒的签名）：

```objc
extern void UIKit_launchMinecraftSurfaceVC(UIWindow *window, NSDictionary *metadata);
```

它内部会创建 `SurfaceViewController`，再调
`launchJVM(username, metadata, width, height, minVersion)`，
由 `JavaLauncher` 完成 JVM 拉起、Metal 渲染、触屏 HUD。

所以我们的桥接只做两件事：

1. 把当前实例的版本号写进 `PLProfiles` 的 `selectedProfile.lastVersionId`
   （它内部按这个去 `GAME_DIR/versions/<id>` 找文件）
2. 把版本 JSON 原样传给 `UIKit_launchMinecraftSurfaceVC`

对应代码：`pcl_bridge.m` 的 `PCL_startMinecraft`、`PCLBootstrap.swift` 的 `AmethystGLHost`。

## 三、文件放哪：GAME_DIR

Amethyst 用环境变量 `GAME_DIR` 当游戏根目录。我们把 `Paths.mcRoot` 指向它，于是安装器写文件的位置变成：

```
GAME_DIR/
├── versions/<版本号>/<版本号>.jar      ← client.jar
├── versions/<版本号>/<版本号>.json     ← 版本 JSON
├── libraries/                          ← 依赖库
├── assets/                             ← 资源
└── natives/                            ← 解压出来的 natives
```

这正好是 Amethyst 认识的布局，所以他不用改代码就能找得到。

## 四、你只需要两步

1. 把本仓库推到 GitHub（Public）
2. Actions → 左侧 **Build PCL-iOS on Amethyst core (完整版 IPA)** → Run workflow

产物在 Artifacts：`PCL-iOS-ipa`（自签用）、`PCL-iOS-tipa`（TrollStore 用）。

## 五、我预判会挂的地方（第一次跑八成要修）

我这边是 Windows，没有 Xcode，**整套合并没编译验证过**。按概率排：

| 报错关键词 | 原因 | 修法 |
|---|---|---|
| `enable_language(Swift)` / `CMAKE_Swift_COMPILER not set` | CMake 交叉编译时 Swift 编译器探测失败 | 在 `CMAKE_Swift_FLAGS` 里补 `-sdk $(xcrun --sdk iphoneos --show-sdk-path)`，或改用 `CMAKE_Swift_COMPILER_WORKS=1` |
| `cannot find 'PCL_gameDir' in scope` | 桥接头路径没生效 | 检查 `-import-objc-header` 的绝对路径 |
| `mainWindow` / `UIKit_launchMinecraftSurfaceVC` 未声明 | 符号名与当前分支不一致 | 去 `Natives/` 里搜真实名字，改 `pcl_bridge.m` 的 extern |
| `@main` 重复定义 | 删掉了 `PCLiOSApp.swift` 但仍被别的文件引用 | 确认 `App/RootView.swift` 是独立文件 |
| `submodule` / 大文件 404 | Amethyst 子模块很大，深度拉取可能失败 | 去掉 `--depth 1` 重拉 |
| JRE 下载失败 | `assets.angelauramc.dev` 抽风 | 重跑一次，或在 Makefile 的 `METHOD_JAVA_UNPACK` 换镜像 |

**跑挂了就把 Actions 红色日志从第一行报错开始贴给我**，我按真实报错改，不用你猜。

## 六、还差的一点（不影响第一次出包）

账号体系是两套：我们的微软登录写在 PCL 这边，Amethyst 用的是它自己的 `BaseAuthenticator`。
第一次启动游戏前，需要在 Amethyst 的账号页登录一次微软账号；之后两边都用得上。

这个后续可以合并成一套，代价是要把 `BaseAuthenticator` 的 token 读写接管过来。