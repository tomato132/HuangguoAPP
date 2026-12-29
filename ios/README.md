# 黄果短剧 iOS 网页套壳版

这是一个原生 SwiftUI + WKWebView 的轻量 iPhone 工程，不是 Android 版全部功能的移植。它提供年龄确认、网页加载、前进/后退、首页、刷新/停止、加载进度和失败重试。

## 配置

- 最低系统：iOS 16.0
- 工程：`Huangguo.xcodeproj`
- Scheme：`Huangguo`
- Bundle ID：`com.huangguo.mobile.ios`
- 版本：`0.1.0`（构建号 `1`）
- 默认首页：`https://d2f1636icqru0f.cloudfront.net/`

默认首页集中定义在 `Huangguo/AppConfiguration.swift`。修改时应保留 HTTPS 地址，并使用 `validatedHomeURL(from:)` 做配置校验。

## 在 Mac 上构建

需要 Xcode 16 或更新版本。

```bash
# 运行九个核心逻辑测试
swift test

# 通用模拟器目标编译，不签名
xcodebuild -project Huangguo.xcodeproj \
  -scheme Huangguo \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

工程使用 Xcode 自动生成 Info.plist，不要另外添加 `Huangguo/Info.plist`。

## 安装到你的 iPhone

1. 用 Xcode 打开 `Huangguo.xcodeproj`。
2. 选择项目中的 `Huangguo` Target，打开 **Signing & Capabilities**。
3. 勾选 **Automatically manage signing**，在 **Team** 中选择你自己的 Apple ID/开发者团队。
4. 如果 `com.huangguo.mobile.ios` 已被占用或无法注册，把 **Bundle Identifier** 改成你账户下唯一的值，例如加入你的名字缩写。
5. 用数据线连接并解锁 iPhone，在手机上信任这台电脑。
6. 在 Xcode 顶部选择你的 iPhone 和 `Huangguo` Scheme，点击 **Run**。
7. 首次按免费开发者证书安装时，如系统提示开发者不受信任，请在 iPhone 的 **设置 → 通用 → VPN 与设备管理** 中信任你的开发者证书，再打开应用。

不要把 Apple ID 密码、私钥或描述文件发送到聊天中。

## 功能边界

本版本不包含 Android 项目的六导航原生界面、JS Bridge、推荐流双播放器、收藏历史云同步、站点测速优选、封面解密、视频缓存或热更新。网站自身提供的功能仍取决于站点及 WebKit 的兼容性。

## GitHub 云端构建

仓库包含 `.github/workflows/ios-build.yml`，在 macOS 构建机上运行核心测试并生成未签名设备 IPA。若克隆后的 `AppIcon.png` 尚未恢复，先执行 `bash scripts/restore_ios_icon.sh`。

云端产物 `Huangguo-unsigned.ipa` 没有开发者签名，不能直接安装。可在 Windows 上用 Sideloadly 等工具选择自己的 Apple ID 签名后安装；账号密码只在签名工具中输入。

## 验证状态

源码和测试随工程提供。只有实际执行上述命令或完成真机 Run 后，才能分别认定核心测试、编译或设备安装通过；源代码本身不代表已经验证运行。
