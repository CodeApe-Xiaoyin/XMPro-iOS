# XMPro for iOS

原生 SwiftUI 开发的喜马拉雅第三方 iOS 客户端，基于 [angusdevgo/XMPro](https://github.com/angusdevgo/XMPro) 完整协议与功能移植，视觉与交互参考 [missuo/kumone](https://github.com/missuo/kumone) 的 Apple Music / 液态玻璃风格设计，零第三方依赖，支持 **iOS 16.0+** 自签安装。

## 主要特性

- **双轨原生导航与界面**
  - **iOS 26+**：原生 `TabView` + Liquid Glass + `.tabViewBottomAccessory` + `.tabBarMinimizeBehavior(.onScrollDown)`
  - **iOS 16–25**：可拖拽 LiquidLens 玻璃胶囊底栏 `GlassTabBar` + 可上滑呼出的悬浮播控胶囊
  - **iOS 18+**：播放页原生 `.navigationTransition(.zoom)` 缩放转场
- **封面取色氛围全屏播控**
  - `ArtworkPalette` 实时提取封面主色调生成 3 层动态渐变背景（支持 OLED 纯黑模式）
  - 4.5pt 极简进度条 `NowPlayingScrubber`、零 CPU `CALayer` 跑马灯与三柱均衡器、单次 Pass Metal 弹幕层
  - 后台锁屏播控、倍速（0.5×–3.0×）、定时关闭、智能/手动跳过头尾、多档音效预设
  - 待播列表默认定位当前播放集向后展示 100 集，下滑到底部自动续载后续 50 集
- **完整账号与内容体验**
  - 手机号短信 + 极验 v4 登录、Cookie 导入/导出、多账号无缝切换
  - 首页频道/分类发现/搜索、点击主播名称分页查看 TA 的全部公开专辑
  - 合并“订阅更新”页、云端历史同步与删除、本地书签、声音收藏、评论与离线下载
  - 本机听时查询、单次/自动领取与诊断、7 套主题色 + OLED 纯黑、与 Android 版 XMPro 100% 互通的 JSON 备份恢复
- **低内存与后台长稳优化**
  - 连续 1 小时真场景前后台循环压测零崩溃、新增内存泄漏 `0 B`、后台播放 CPU 均值约 `1.5%`

## 自签安装

1. 前往 [Releases](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/releases) 下载最新的 `XMPro-*-ios-unsigned.ipa`。
2. 使用 AltStore / SideStore / Sideloadly / TrollStore / 轻松签等工具签名并安装到 iPhone / iPad（要求 iOS 16.0 及以上）。

## 本地构建与测试

```bash
# 运行核心加密、协议与线上公开接口测试
swift test

# 修改或增删 Swift 文件后重新生成 Xcode 工程
python3 scripts/gen_xcodeproj.py

# 构建真机 arm64 Release 无签名产物
xcodebuild \
  -project XMPro.xcodeproj \
  -scheme XMPro \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedDevice \
  build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO
```

## 开源致谢与许可

- 上游协议与功能参考：[angusdevgo/XMPro](https://github.com/angusdevgo/XMPro)（AGPL-3.0-or-later）
- 界面美学与 iOS 交互参考：[missuo/kumone](https://github.com/missuo/kumone)
- 本项目遵循 **GNU Affero General Public License v3.0 (AGPL-3.0)** 开源，详见 [LICENSE](LICENSE)。
