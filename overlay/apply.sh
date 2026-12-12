#!/usr/bin/env bash
# 把 PCL-iOS 的界面与业务逻辑合并进 Amethyst-iOS 的构建。
# 用法： bash overlay/apply.sh <Amethyst 仓库路径> <PCL-iOS 仓库路径>
set -euo pipefail

AM="${1:?缺少 Amethyst 仓库路径}"
PCL="${2:?缺少 PCL-iOS 仓库路径}"

echo "==> Amethyst: $AM"
echo "==> PCL     : $PCL"

NATIVES="$AM/Natives"
[ -d "$NATIVES" ] || { echo "不是 Amethyst 仓库：$NATIVES 不存在"; exit 1; }

# ---------- 1. 放入 Swift 源码 + 桥接层 ----------
echo "==> 拷贝源码到 Natives/PCL"
rm -rf "$NATIVES/PCL"
mkdir -p "$NATIVES/PCL"

cp -R "$PCL/Sources/." "$NATIVES/PCL/"
# @main 会和他的 main.m 打架，删掉入口（RootView 保留）
rm -f "$NATIVES/PCL/App/PCLiOSApp.swift"

cp "$PCL/overlay/Natives/PCL/pcl_bridge.h"          "$NATIVES/PCL/"
cp "$PCL/overlay/Natives/PCL/pcl_bridge.m"          "$NATIVES/PCL/"
cp "$PCL/overlay/Natives/PCL/PCL-Bridging-Header.h" "$NATIVES/PCL/"
cp "$PCL/overlay/Natives/PCL/PCLBootstrap.swift"    "$NATIVES/PCL/"

# ---------- 2. 改 SceneDelegate：把根视图换成 PCL 界面 ----------
echo "==> 打补丁 SceneDelegate.m"
SCENE="$NATIVES/SceneDelegate.m"
[ -f "$SCENE" ] || { echo "缺少 $SCENE"; exit 1; }

# 幂等：已经打过就跳过
if ! grep -q "PCL_launchInitialViewController" "$SCENE"; then
  sed -i '' 's/launchInitialViewController(self.window);/PCL_launchInitialViewController(self.window);/' "$SCENE"
  sed -i '' 's|#import "SceneDelegate.h"|#import "SceneDelegate.h"\
#import "PCL/pcl_bridge.h"|' "$SCENE"
fi
grep -n "PCL_launchInitialViewController\|pcl_bridge.h" "$SCENE" || { echo "SceneDelegate 补丁失败"; exit 1; }

# ---------- 3. 改 CMakeLists：加 Swift 支持与源文件 ----------
echo "==> 打补丁 Natives/CMakeLists.txt"
python3 - "$NATIVES/CMakeLists.txt" "$NATIVES" <<'PY'
import os, sys

cmake = sys.argv[1]
natives = sys.argv[2]
src = open(cmake, encoding='utf-8').read()

if 'PCL_SWIFT_ENABLED' in src:
    print('CMakeLists 已打过补丁，跳过')
    sys.exit(0)

# 3.1 在 project() 之后启用 Swift
anchor = 'project(AngelAuraAmethyst)'
swift_setup = anchor + '''
# ---- PCL_SWIFT_ENABLED ----
enable_language(Swift)
set(CMAKE_Swift_FLAGS "${CMAKE_Swift_FLAGS} -target arm64-apple-ios14.0 -sdk ${CMAKE_OSX_SYSROOT} -swift-version 5 -import-objc-header ${CMAKE_CURRENT_LIST_DIR}/PCL/PCL-Bridging-Header.h")
set(CMAKE_Swift_LANGUAGE_VERSION 5)
'''
if anchor in src:
    src = src.replace(anchor, swift_setup, 1)
else:
    print('找不到 project() 行'); sys.exit(1)

# 3.2 收集要编译的源文件
files = []
pcl = os.path.join(natives, 'PCL')
for root, _, names in os.walk(pcl):
    for n in sorted(names):
        if n.endswith('.swift'):
            rel = os.path.relpath(os.path.join(root, n), natives)
            files.append(rel)
files.append('PCL/pcl_bridge.m')
files.sort()

block = '\n# PCL 界面源文件\ntarget_sources(AngelAuraAmethyst PRIVATE\n'
for f in files:
    block += '  ' + f + '\n'
block += ')\n'

src = src.rstrip() + '\n' + block
open(cmake, 'w', encoding='utf-8').write(src)
print('已加入 %d 个源文件' % len(files))
PY

echo "==> 完成。接下来在 Amethyst 仓库根目录执行："
echo "    gmake -j\$(sysctl -n hw.ncpu) dsym package PLATFORM=2 BOOTJDK=\$JAVA_HOME/bin"