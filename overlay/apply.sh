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

# ---------- 2.5 修 Amethyst 在新 Xcode / Clang 17 下的编译问题 ----------
echo "==> 打补丁 JavaLauncher.m（补 mach 头文件）"
JL="$NATIVES/JavaLauncher.m"
if [ -f "$JL" ] && ! grep -q "mach/mach.h" "$JL"; then
  python3 - "$JL" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = "#include <mach/mach.h>\n#include <mach/mach_init.h>\n" + s
open(p, 'w', encoding='utf-8').write(s)
print('已插入 mach 头')
PY
fi
grep -n "mach/mach" "$JL" | head -n 3

# ---------- 3. 改 CMakeLists ----------
# 注意：Amethyst 用 Unix Makefiles(gmake) 构建，CMake 在该生成器下不支持 Swift 语言。
# 所以 Swift 界面层由 workflow 先用 swiftc 单独编成静态库 libPCLUI.a，
# 这里只把它链进主程序，并保证 Swift 运行库可被链接器找到。
echo "==> 打补丁 Natives/CMakeLists.txt"
python3 - "$NATIVES/CMakeLists.txt" "$NATIVES" <<'PY'
import sys

cmake = sys.argv[1]
natives = sys.argv[2]
src = open(cmake, encoding='utf-8').read()

if 'PCL_SWIFT_LINK' in src:
    print('CMakeLists 已打过补丁，跳过')
    sys.exit(0)

# 兜底：清掉早期版本写入的 Swift 语言配置（enable_language(Swift) 必然报错）
keep = []
for line in src.splitlines():
    if 'enable_language(Swift)' in line:
        continue
    if 'CMAKE_Swift' in line:
        continue
    if line.strip().endswith('.swift'):
        continue
    keep.append(line)
src = '\n'.join(keep)

block = '''
# ---- PCL_SWIFT_LINK ----
target_sources(AngelAuraAmethyst PRIVATE PCL/pcl_bridge.m)
set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wno-implicit-function-declaration -Wno-implicit-int")
set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -L${CMAKE_OSX_SYSROOT}/usr/lib/swift -Wl,-rpath,/usr/lib/swift")
# iOS15 部署目标下 Swift 静态库会引用 __swift_FORCE_LOAD_$_swiftCompatibility56，
# 必须把工具链里的 back-deployment 兼容库一起链接，否则链接阶段报 Undefined symbols。
execute_process(COMMAND xcrun --find swiftc OUTPUT_VARIABLE PCL_SWIFTC OUTPUT_STRIP_TRAILING_WHITESPACE)
get_filename_component(PCL_SWIFT_BIN "${PCL_SWIFTC}" DIRECTORY)
get_filename_component(PCL_SWIFT_TC "${PCL_SWIFT_BIN}" DIRECTORY)
file(GLOB PCL_SWIFT_COMPAT "${PCL_SWIFT_TC}/lib/swift/iphoneos/libswiftCompatibility*.a")
message(STATUS "PCL swift compat libs: ${PCL_SWIFT_COMPAT}")
target_link_libraries(AngelAuraAmethyst PUBLIC "${CMAKE_CURRENT_LIST_DIR}/build-pcl/libPCLUI.a" ${PCL_SWIFT_COMPAT})
'''

open(cmake, 'w', encoding='utf-8').write(src.rstrip() + '\n' + block)
print('CMakeLists 已改为静态库链接方式')
PY

echo "==> 完成。接下来在 Amethyst 仓库根目录执行："
echo "    gmake -j\$(sysctl -n hw.ncpu) dsym package PLATFORM=2 BOOTJDK=\$JAVA_HOME/bin"
