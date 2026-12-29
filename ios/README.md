# 黄果短剧 iOS 原生桥接版

方案 A：复用 Android 项目的 HTML/CSS/JS 六导航界面，以 Swift 提供内容、账号、播放、封面和缓存能力。它不是简单网页套壳。

## 配置

- 最低系统：iOS 16.0
- 工程：`Huangguo.xcodeproj`
- Scheme：`Huangguo`
- Bundle ID：`com.huangguo.mobile.ios`
- 版本：`0.2.0`（构建号 `2`）
- 默认站点：`https://d2f1636icqru0f.cloudfront.net/`

站点配置位于 `Huangguo/WebAssets/site-default.json`，Swift 使用 `SiteProfile.validatedOrigin(_:)` 校验手动地址。

## 已实现的核心源码

- `WKScriptMessageHandler` 兼容 `AndroidHost.request` 和 `NativeCallbacks`。
- 首页、分类、推荐、最新、专题、榜单、原创、搜索、详情、剧集和推荐池。
- 离屏 WKWebView + `native-parser.js` 解析站点 DOM，Swift 直接调用播放 API。
- 收藏、历史、进度、用户隔离和 16 MiB 有界目录缓存。
- Back4app 登录、注册、退出和收藏历史同步，会话保存在钥匙串。
- AVPlayer 独立播放、推荐队列上下切换、倍速、选集、全屏和续播。
- 封面下载、AES/CBC 解密、64 MiB 磁盘缓存和 `huangguo://` 资源协议。
- 手动站点、站点状态、缓存统计和一键清理。

暂不包含三播放器预热、视频分段缓存、完整测速矩阵、头像上传或热更新。上述能力没有源码验证前不应视为完成。

## 在 Mac 上验证

需要 Xcode 16 或更新版本。

```bash
# 运行 14 个核心逻辑测试
swift test

# 通用模拟器目标编译，不签名
xcodebuild -project Huangguo.xcodeproj \
  -scheme Huangguo \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

工程使用自动生成 Info.plist，不要另外添加 `Huangguo/Info.plist`。`AESDecryptor.m` 通过 `Huangguo-Bridging-Header.h` 调用 CommonCrypto，无第三方包依赖。

## GitHub 云端构建

`.github/workflows/ios-build.yml` 使用 `macos-26-intel` 运行测试和 Release 设备构建，并上传未签名 IPA 与完整日志。若克隆后的图标尚未恢复，先执行：

```bash
bash scripts/restore_ios_icon.sh
```

IPA 采用 `Payload/Huangguo.app/` 标准结构，仍需自己的 Apple ID 或开发者证书签名后才能安装。

## 安装到 iPhone

1. 用 Xcode 打开 `Huangguo.xcodeproj`。
2. 在 **Signing & Capabilities** 选择自己的 Team，必要时把 Bundle ID 改为账户下唯一值。
3. 连接并解锁 iPhone，选择设备和 `Huangguo` Scheme，点击 **Run**。
4. 也可把云端未签名 IPA 拖入 Sideloadly，亲自输入 Apple ID 后点击 **Start**。
5. 如系统提示开发者不受信任，在 **设置 → 通用 → VPN 与设备管理** 中信任证书。

不要把 Apple ID 密码、私钥或描述文件发送到聊天中。

## 验证边界

只有测试日志才能证明测试通过，只有编译日志才能证明编译通过，只有真机结果才能证明安装和播放正常。当前源码不替代模拟器、实际站点或设备验证。
