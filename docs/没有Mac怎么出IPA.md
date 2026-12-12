# 没有 Mac，怎么把 IPA 弄到手机上

结论先说：**不需要 Mac。** 三条路，从快到慢排。

---

## 路线一：直接下别人编好的 IPA（5 分钟，立刻能玩）

1. 浏览器打开 Amethyst 的 Actions 页：
   `github.com/AngelAuraMC/Amethyst-iOS/actions`
   或 Releases 页：`github.com/AngelAuraMC/Amethyst-iOS/releases`
2. Actions 页随便点一个绿色的构建 → 页面底部 **Artifacts** → 下载 `org.angelauramc.amethyst-ios.ipa`
   （登录 GitHub 账号即可下载，不需要 fork、不需要点编译）
3. 用 SideStore / AltStore 签名安装；有 TrollStore 直接装 `.tipa`
4. StikDebug 里给 Amethyst 开 JIT

**这条路你马上就能进游戏、也能和电脑联机**——进游戏后「多人游戏 → 直接连接」填电脑的内网 IP 和端口就行，不需要我的联机页。

界面是 Amethyst 原生的，不是 PCL 风格。

---

## 路线二：在你自己的仓库里编（有了这份 workflow，也不用 Mac）

1. 把 `AngelAuraMC/Amethyst-iOS` fork 到你自己账号
2. 把本目录的 `.github/workflows/build-amethyst-on-github-mac.yml` 放到 fork 仓库的
   `.github/workflows/` 下（**删掉或改名他们原来的 `development.yml`**，那个跑在自托管 runner 上会一直排队失败）
3. 仓库 Settings → Actions → General → 允许 workflow 运行
4. Actions → `Build Amethyst IPA on GitHub macOS runner` → Run workflow
5. 等 40–90 分钟，产物在 Artifacts 里

第一次大概率会挂在依赖上，常见原因和改法：

| 报错关键词 | 原因 | 改法 |
|---|---|---|
| `runs-on: J316sAP` 一直 waiting | 用的是官方自托管 runner | 改成 `macos-14`（本 workflow 已改） |
| `You need to install ldid` | 缺 ldid | workflow 里已 `brew install ldid` |
| `You need to install JDK 8` | `BOOTJDK` 没指对 | 已用 `setup-java` 的 `$JAVA_HOME/bin` |
| `submodule` 相关报错 | 子模块没拉 | `submodules: recursive` 已加；必要时再跑 `git submodule update --init --recursive` |
| JRE 下载 404 | 他们的 CDN 路径变了 | 按 Makefile 里 `METHOD_JAVA_UNPACK` 的地址更新 |

---

## 路线三：把 PCL 风格界面合并进去（工作量最大）

Amethyst 的 iOS UI 是纯 Objective-C（`Natives/*.m`），由 `Natives/CMakeLists.txt` 里的
`add_executable(AngelAuraAmethyst ...)` 显式列出源文件编译。

要把本仓库的 SwiftUI 界面换进去，需要：

1. `Natives/CMakeLists.txt` 里 `project(...)` 前加 `enable_language(Swift)`，把我们的 `.swift` 加进 `add_executable` 的源文件列表
2. 处理 Swift/ObjC 互操作：用 `@objc` + bridging header 暴露 `JVMHost`，由 `main_hook.m` 调起
3. 删掉或屏蔽他们的 `SceneDelegate.m` / `LauncherMenuViewController.m` 里的根视图控制器
4. 游戏启动那段（`JavaLauncher.m` 的 `launchJVM`）作为 `JVMHost` 的实现，参数接我们的 `LaunchSpec`

这一步是真正的工程活，一次做不完，做完之后你就有"PCL 界面 + 能跑游戏"的成品。

---

## 我的建议

**先走路线一，今天就把游戏玩上**；等确认手机能跑（帧率、内存、JIT 都正常），再决定要不要为界面去啃路线三。

不然顺序反了：界面做得再像 PCL，内核没通也是白搭。