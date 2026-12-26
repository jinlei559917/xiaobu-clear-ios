# 小步 · 清透版 (v2.0) · iPhone Xcode 工程

面向 iOS 16.4 及以上的 iPhone（iOS 17+ 额外支持桌面小组件一键完成当前步）。工程零 CocoaPods / SwiftPM 外部依赖，内置完整清透版 V5C 离线界面、2.5D 小步鸭、本地通知与 WidgetKit 桌面小组件。

## 从 Mac 运行

1. 解压后使用 Xcode 打开 `Xiaobu.xcodeproj`，选择顶部 `Xiaobu` 方案。
2. **模拟器直接运行（无需 Apple 开发者账号）**：选任意 iPhone 模拟器，按 `⌘R` 即可体验主 App 与桌面小组件。
3. **真机安装**：
   - 在 Xcode 登录你的 Apple 账户；
   - 分别选中 `Xiaobu` 与 `XiaobuWidget` 两个 Target，在 **Signing & Capabilities** 中勾选自己的 Team，保持自动签名；
   - 如 `app.xiaobu.clear` / `group.app.xiaobu.clear` 已被占用，将两个 Target 的 Bundle ID 与 App Group 同步改为你的专属前缀，并同步更新 `LocalStore.swift` 中的 `appGroupId`；
   - 连接 iPhone 并启用开发者模式，按 `⌘R` 安装。

## 自动化验证与云端编译

- **Mac 本地一键验证**：终端执行 `/bin/zsh verify.command`，自动检查全部 plist/entitlements/pbxproj、运行 Swift 单元测试（含小组件一键完成幂等测试），并完成双 Target 无签名模拟器构建。
- **GitHub Actions 云端编译**：将本目录推送到任意 GitHub 仓库后，内置的 `.github/workflows/ios-build.yml` 会在 `macos-latest` 自动执行全套校验与编译。

## 数据与隐私

- 完全离线运行，无任何追踪、统计或网络请求；
- 数据保存在 App Group 共享容器内（无签名或模拟器降级时自动落回 `Application Support/Daybook/record.json`）；
- 设置内可随时导出/导入明文 UTF-8 JSON（`v: 1`），与 Windows 清透版、Android 版及手机网页版 100% 互通。
