# Plain Craft Launcher (PCL) iOS 版

第三方基于 PCL 源码的独立二创：手机上做出和 PCL 用起来一样的启动器，并且能和电脑版 PCL 启动的世界直接联机。

> 非官方项目。原作者：龙腾猫跃（Meloong）二创作者：**制轩**（PCLXUAN）· 

---

## 一、为什么不能"移植"，以及改成了什么

| 原工程 | 现实 | 本工程的处理 |
|---|---|---|
| VB.NET + WPF，`net48` | iOS 没有 .NET Framework / WPF | 全部用 SwiftUI 重写 |
| 拉起 `java.exe` 子进程、读写 `.minecraft` | iOS 无子进程、无 JVM | 交给 Amethyst 的 iOS 版 OpenJDK |
| Win32 / 注册表 / `Process.Start` | 不存在 | 换成 URLSession、FileManager、POSIX socket |

核心结论：**启动器逻辑（清单、下载、装配、鉴权、参数、联机）可以 100% 用 Swift 实现；只有 JVM 与图形层必须复用现成内核。**

## 二、工程结构

```
Sources/
├─ App/      PCLiOSApp（入口+底栏）、AppState（全局状态）、Theme（PCL 蓝视觉）
├─ Model/    Instance（实例+设置）、VersionManifest（Mojang 清单与规则求值）、
│            VersionInstaller（装配）、InstallManager（进度管理）、
│            ModrinthAPI（资源下载）、MSAuth（微软登录）、Zip（natives 解压）
├─ Net/      Downloader（限并发+SHA1 校验）、LANDiscovery（组播发现）、ServerPing（SLP）
├─ Game/     GameCore（内核桥）、LaunchArgs（参数拼装）、AmethystHost（内核适配层）
└─ UI/       Home / Instance / Download / Multiplayer / Settings
```

## 三、已经完整实现的功能

**游戏文件装配（真下载，不是占位）**
- `version_manifest_v2.json` → 选版本 → 拉版本 JSON
- client.jar、libraries（按 Mojang rules 求值，iOS 按 `osx` 规则匹配）、natives（zip 内 deflate 解压，带 exclude 过滤）
- assets 索引 + 全部 objects（按 SHA1 去重、前缀分目录），支持断点续传式的"存在即跳过"
- 6/8 路并发下载，每个文件 SHA1 校验，失败计数上报
- 自主实现的 ZIP 读取器（EOCD → 中央目录 → 本地头 → raw deflate），不依赖第三方库

**启动参数拼装**
- 完整支持新式 `arguments.jvm/game`（含规则对象、`${}` 占位符替换）与旧式 `minecraftArguments`
- 自动注入 `-Xmx/-Xms`、`java.library.path`、`lwjgl.librarypath`、`file.encoding`、`user.home`
- 联机时自动追加 `--server <host> --port <port>`

**账号**
- 微软设备码登录全链路：device code → 轮询 token → XBL (`user.auth.xboxlive.com`) → XSTS → `login_with_xbox` → `/minecraft/profile`
- 离线模式：UUID 用 Java `UUID.nameUUIDFromBytes("OfflinePlayer:<名字>")` 的完全等价实现（CryptoKit MD5 + v3 标记位），**和电脑版 PCL 同名时服务器里是同一个身份**

**资源**
- Modrinth 搜索（按当前实例的版本号 + 加载器过滤）、版本列表、下载到 mods / shaderpacks / 实例根目录

**联机**
- 组播 224.0.2.60:4445 监听，解析 `[MOTD]…[/MOTD][AD]…[/AD]`，6 秒过期、自动去重
- 完整 SLP 状态协议 ping（VarInt 编解码 / 握手 / JSON），显示版本、在线人数、延迟
- 手动填 IP:端口 + 先测后连

**界面**
- PCL 蓝基调、五页底栏（启动/实例/下载/联机/设置）、安装进度条、内核状态提示

## 四、构建 IPA（不需要 Mac）

1. 把本目录推到一个 GitHub 仓库
2. Actions 自动跑 `.github/workflows/build-ipa.yml`：`brew install xcodegen` → `xcodegen generate` → `xcodebuild`（无签名）→ 打包 `Payload` → 上传 artifact
3. 下载 artifact 里的 `PCL-unsigned.ipa`

## 五、自签与 JIT

1. **签名**：SideStore / AltStore / Sideloadly 签 `PCL-unsigned.ipa`
   - 有 TrollStore 的机器（arm64 14.0–16.6、17.0、16.7–16.7.10 等）可永久安装
2. **开 JIT（必须）**：StikDebug 导入 pairing file → 连 LocalDevVPN → 在列表里选本 App 激活
   - 前提是 IPA 带 `get-task-allow`，`Sources/PCLiOS.entitlements` 已包含，工程也指向了它
3. 首次启动允许「本地网络」权限，否则发现不了局域网世界

## 六、联机

**同一 WiFi**
1. 电脑用 PCL 启动游戏 → ESC → 对局域网开放
2. 手机联机页会自动出现该世界（延迟、版本、人数都有）
3. 点加入 → 直接带 `--server --port` 进服

**跨网络**
电脑和手机各装 EasyTier / Tailscale 加入同一虚拟局域网，手机端「手动连接」填对方内网 IP。PCL 自带的 EasyTier 入口可直接用。

## 七、最后一步：接内核（唯一还需要动手的地方）

`Sources/Game/AmethystHost.swift` 已经写好适配层：只要 `canImport(AmethystCore)` 成立，就会自动注册成真实内核；否则用 `StubHost` 占位，工程照常编译运行（只是点启动会提示"内核未接入"）。

**为什么我不能直接给你二进制**：iOS 版 OpenJDK、LWJGL iOS 移植、Metal 转译层都需要 macOS + Amethyst 的 Makefile 交叉编译，Windows 环境无法产出。

两种接法，任选：

**做法 A（最稳）：fork Amethyst，把本工程的 UI 换进去**
```bash
git clone https://github.com/AngelAuraMC/Amethyst-iOS
cd Amethyst-iOS
# 把本仓库 Sources/ 的内容并入其工程，用 PCLiOSApp 作为入口
# 保留其 Natives / JavaApp / 运行时下载逻辑，删掉它的界面层
```
启动器逻辑直接复用本工程。Amethyst 是 GPL-3.0，本工程也需按 GPL-3.0 开源，与 PCL 的署名要求不冲突。

**做法 B：编成 xcframework 引进来**
1. 在 macOS 上按 Amethyst 的 README 构建其内核目标，导出 `AmethystCore.xcframework`
2. 放到 `Vendor/AmethystCore.xcframework`
3. 打开 `project.yml` 里注释掉的 `dependencies` 段
4. 按它的桥头文件把 `AmethystHost.launchJVM` 的参数对齐（我保留的是 `javaHome / arguments / workingDirectory / environment` 四参数形态）

另外还需要把 iOS 版 JRE 放到 `文件 App/PCL/runtime`（`bin/java` 存在才算就绪）。

## 八、授权合规

依据 PCL《存储库合理使用指南》，做启动器属于**重度使用**，本工程已遵守：

- 名称以 `Plain Craft Launcher (PCL)` 开头，明确标注第三方二创
- 关于页首位署名龙腾猫跃并给出赞助链接
- 开源，继续沿用原指南
- 界面主色相保持蓝色，不做与赞助解锁类似的表现
- **禁止**改名「PCL 手机版」「PCL Pro」「PCL 3」等易混淆名称
- 仅自签个人使用，不上架、不倒卖
