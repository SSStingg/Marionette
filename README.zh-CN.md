[English](README.md) | **简体中文**

# Marionette

<p align="center">
  <img src="Docs/images/icon.png" width="128" alt="Marionette 应用图标">
</p>

Marionette 是一款适用于 iPhone、iPad 和 iPhone Duo 的远程桌面应用。它首先为每台 Mac 自带的屏幕共享服务器而打造，使用 Apple 自有的协议，包括高性能模式；同时支持任意 VNC 服务器作为后备。

<p align="center">
  <img src="Docs/images/duo-library.jpg" width="49%"
       alt="打开的 iPhone Duo 上的资料库：三台已保存的 Mac，以及在网络上发现的另外两台">
  <img src="Docs/images/duo-session.jpg" width="49%"
       alt="一台 Mac 的桌面铺满打开的 iPhone Duo，控制条位于一侧">
</p>
<p align="center">
  <img src="Docs/images/duo-keyboard.jpg" width="30%"
       alt="竖持 iPhone Duo 时的一次会话，系统键盘及其修饰键栏">
  <img src="Docs/images/duo-laptop-pose.jpg" width="30%"
       alt="半开的 iPhone Duo：折叠线上方是 Mac 的桌面，下方是完整的 Mac 键盘">
</p>
<p align="center">
  <em>在 iPhone Duo 上：资料库、一次会话、系统键盘，以及折叠线下方的 Mac 键盘。</em>
</p>

## 功能

- **Apple 屏幕共享。**使用 Mac 账户登录（SRP），加密整个会话，并支持 Mac 的两种模式：
  - *高性能*：低延迟 HEVC 4:4:4 视频（设备无法解码时使用 H.264）、Mac 的声音、按此设备尺寸或 Mac 自身尺寸调整的视网膜虚拟显示器，最多两台显示器。
  - *标准*：完整或自适应画质、Mac 的任意物理显示器，以及幕布模式。
  - 请求已登录用户授权，或打开属于自己的会话。
- **任意 VNC 服务器**，通过 LibVNCClient，完整画质或自适应画质；网络变慢时先降低 JPEG 画质，再降低色彩。
- **SSH。**通过 SSH 建立会话隧道，并通过 SFTP 浏览、上传和下载电脑上的文件，支持 Ed25519、ECDSA、RSA 和安全隔区密钥，以及已知主机。密码和密钥可以要求面容 ID 或触控 ID，并排除在备份之外；密钥也可以存入 iCloud 钥匙串。
- **文件和剪贴板。**使用 Apple 原生文件传输向 Mac 发送文件，并拖入拖出；按需或自动共享剪贴板。
- **输入。**触摸或 Mac 风格触控板，放大、旋转、智能缩放、轻扫和惯性滚动都作为真实触控板手势传递；硬件键盘、鼠标、触控板或 Apple Pencil；带修饰键和功能键的键盘栏；完整的 Mac 键盘，旁边带触控板，在 iPhone Duo 上位于折叠线下方。
- **显示器。**将远程显示器适配到设备，在 iPad 上把第二台显示器显示在自己的窗口中，并驱动外接显示器（镜像、仅外接，或同时显示）。
- **发现。**通过 Bonjour 发现附近的 Mac 和 SSH 服务器；密码和密钥保留在钥匙串中。
- **恢复能力。**网络不佳时从高性能回落到标准模式，中断后重新连接。

## 本 fork 的新增与改进

本 fork 由 SSStingg 维护，在上游基础上新增：

- **完整简体中文汉化。**自动跟随系统语言，也可在 iOS 设置中为本应用手动切换。
- **画中画。**切换到其他应用时自动缩成小窗并保持连接不断；点小窗回到全屏，关掉小窗则断开。默认开启，可在设置中关闭。
- **IPv6 蜂窝修复**（上游 PR #17）：纯 IPv6 蜂窝网络加 NAT64 时不再丢失 UDP 媒体通道、降级到标准模式。
- **输入法修复**：会话中中文输入法的问题修复。
- **性能浮层**，默认关闭。
- **键盘外置胶囊**：修饰键外置胶囊栏。
- **默认鼠标 / 触控板模式。**
- **默认关闭 HDR。**

## 构建

需要一台装有 Xcode 27.1 或更新版本（含 iOS 平台）的 Mac，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。该应用运行于 iOS 和 iPadOS 26 或更新版本。

```
git clone <repository> && cd <repository>
Scripts/bootstrap.sh          # 拉取 pinned 依赖、构建 OpenSSL（约十分钟）、生成 Xcode 工程
open Marionette.xcodeproj     # 在 Signing & Capabilities 下选择你的团队，然后运行 Marionette scheme
```

Xcode 工程由 `project.yml` 生成，未入库；修改该文件或添加、移动、删除源文件后运行 `xcodegen generate`。要从命令行签名，请将 `MARIONETTE_PROVISIONING_PROFILE=<uuid>` 传给 `xcodebuild`，代替 `PROVISIONING_PROFILE`。

在要连接的 Mac 上，打开**屏幕共享**（系统设置 › 通用 › 共享）。要使用 SSH 隧道和文件浏览，还需打开**远程登录**。

## 文档

- [架构](Docs/architecture.md)：分层、软件包及其背后的决策。
- [测试](Docs/testing.md)：单元测试、UI 测试、截图测试和实时测试，`marionettectl`、持续集成和发布。
- [测试机](Docs/test-machines.md)：搭建实时测试所用的 Mac 和 VNC 服务器。
- [App Store 素材](Docs/app-store-assets.md)：制作截图、宣传图、产品页横幅和搜索结果图。
- [Apple 屏幕共享协议](Docs/protocol/apple-screen-sharing.md)：应用所依赖的内容，以及每一部分的验证方式。
- [编码指南](Docs/coding-guide.md)
- [参与贡献](CONTRIBUTING.md)：拉取请求的要求，以及 AI 辅助的署名方式。

## 许可证

Copyright © 2026 Turing Software, LLC.

Marionette 整体遵循 [GNU 通用公共许可证第 3 版或更新版本](LICENSE)，因为它链接了 LibVNCClient（GPL-2.0 或更新版本）。不含 GPL 代码的源码，包括 `Packages/` 下除 `SwiftVNCClient` 之外的所有软件包，遵循 [Apache 许可证 2.0](LICENSE-APACHE)。每个源文件都在 SPDX 头中注明其许可证。第三方作品列于 [NOTICE](NOTICE)。

## 汉化维护（本 fork）

本仓库是上游 TuringSoftware/Marionette 的 fork，附加简体中文汉化。汉化内容：各 target 的 `Localizable.xcstrings` 与 `App/Marionette/Resources/InfoPlist.xcstrings` 中的 `zh-Hans` 本地化，以及本文件（README 的中文译文）。

上游更新时同步只需三步：

1. `git remote add upstream https://github.com/TuringSoftware/Marionette.git`（只需一次），然后 `git fetch upstream && git merge upstream/main`
2. 用 Xcode 打开工程并构建一次，再运行 `Scripts/sync-string-catalogs.py`，在 `.xcstrings` 里找到新增的待翻译条目（没有 `zh-Hans` 的），逐条补上中文；README 有改动时同步更新本文件
3. 提交并推送到 GitHub 与 Forgejo

注意：不要改动上游的英文原文（源码字符串与 `en` 值），只补 `zh-Hans`；新字符串的英文值就是 key 本身。
