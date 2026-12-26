#!/bin/zsh
# Run with /bin/zsh verify.command on a Mac with Xcode selected.
set -euo pipefail
cd "$(dirname "$0")"
root="$(mktemp -d -t XiaobuClearChecks)"
echo "临时构建目录 $root"
export CLANG_MODULE_CACHE_PATH="$root/ModuleCache"
plutil -lint Xiaobu/Info.plist Xiaobu/PrivacyInfo.xcprivacy Xiaobu/Xiaobu.entitlements XiaobuWidget/Info.plist XiaobuWidget/XiaobuWidget.entitlements Xiaobu.xcodeproj/project.pbxproj
xcrun --sdk macosx swiftc -parse-as-library -swift-version 5 Xiaobu/Timeline.swift Xiaobu/LocalStore.swift Tests/TimelineCheck.swift -o "$root/timeline"
"$root/timeline"
xcrun --sdk macosx swiftc -parse-as-library -swift-version 5 Xiaobu/Timeline.swift Xiaobu/LocalStore.swift Tests/StoreCheck.swift -o "$root/store"
"$root/store"
xcodebuild -project Xiaobu.xcodeproj -scheme Xiaobu -configuration Debug \
  -derivedDataPath "$root/DerivedData" -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
app="$root/DerivedData/Build/Products/Debug-iphonesimulator/Xiaobu.app"
test -f "$app/index.html"
test -f "$app/PrivacyInfo.xcprivacy"
test -d "$app/PlugIns/XiaobuWidget.appex"
echo "双 Target 模拟器构建成功（含 WidgetKit 小组件）：$app"
