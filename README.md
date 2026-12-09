<div align="center">

<img width="128" height="128" src="docs/images/icon.png" alt="XMPro for iOS" style="border-radius: 28px;">

# XMPro for iOS

### 原生 SwiftUI 喜马拉雅第三方收听客户端

**零第三方依赖 · iOS 16.0+ 全系适配 · iOS 26 Liquid Glass · 1 小时压测 0 字节泄漏**<br>
基于 [angusdevgo/XMPro](https://github.com/angusdevgo/XMPro) 完整协议与功能移植，与 Android 版备份及凭据 100% 互通。

[![Build IPA](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/actions/workflows/build-ipa.yml)
[![GitHub release](https://img.shields.io/github/v/release/CodeApe-Xiaoyin/XMPro-iOS?color=e57373)](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/CodeApe-Xiaoyin/XMPro-iOS/total?color=111111)](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/releases)
[![iOS](https://img.shields.io/badge/iOS-16.0%2B-000000?logo=apple&logoColor=white)](#安装)
[![Swift](https://img.shields.io/badge/Swift-5%20%2F%206-F05138?logo=swift&logoColor=white)](#技术栈与架构)
[![License](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](LICENSE)

**[功能总览](#功能)** &nbsp;·&nbsp; **[平台演进](#相对上游-android-版的演进与取舍)** &nbsp;·&nbsp; **[性能与压测](#性能与-1-小时压测实录)** &nbsp;·&nbsp; **[技术栈与架构](#技术栈与架构)** &nbsp;·&nbsp; **[自签安装](#安装)** &nbsp;·&nbsp; **[构建与调试](#构建与调试)**

<br>

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/images/shot-home.png" alt="首页发现与继续收听卡片" width="100%">
      <br><sub><b>首页发现 · 继续收听</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/shot-album.png" alt="专辑详情与作者主页入口" width="100%">
      <br><sub><b>专辑详情 · 作者直达</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/shot-player.png" alt="封面取色氛围全屏播放页" width="100%">
      <br><sub><b>封面取色 · 弹幕播控</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/images/shot-queue.png" alt="待播列表自动定位与续载" width="100%">
      <br><sub><b>待播队列 · 上拉续载</b></sub>
    </td>
  </tr>
</table>

</div>

<br>

## 项目说明

**XMPro for iOS** 是基于喜马拉雅极速版内容接口的第三方原生 iOS 收听客户端，完全使用 **Swift + SwiftUI + AVFoundation + CoreAnimation + Metal Canvas** 编写，**不引入任何 CocoaPods / SPM 第三方依赖**，仅构建原生 `arm64` 架构，支持从 **iOS 16.0** 一路平滑演进至 **iOS 26+ Liquid Glass**。

核心设计原则：

- **纯原生、极轻量化**：核心协议层 `XMProCore` 与 UI 完全解耦，可在 macOS 上直接 `swift test` 独立验证加解密与线上接口；最终打包无签名 `.ipa` 体积仅约 **2.3 MB**。
- **双轨渐进式交互**：在 iOS 26+ 上启用系统原生 `TabView` 液态玻璃底栏、滚动自动收缩与 `.tabViewBottomAccessory`；在 iOS 16–25 上自动降级为可拖拽的 LiquidLens 玻璃胶囊底栏与悬浮可上滑播控条；iOS 18+ 播放页支持原生 `.navigationTransition(.zoom)` 缩放转场。
- **面向长篇有声书深度打磨**：从 100 集分段选集网格、底部继续滑动自动续载 +50 集、待播队列自动锚定当前集向后展示，到后台切回绝不丢失列表滚动位置，一切围绕真实长时听书场景设计。
- **与 Android 版 XMPro 无缝互通**：沿用相同的接口协议、签名算法与 JSON 备份格式，可在 Android 与 iOS 间直接导出/导入账号凭据、本地书签与偏好设置。

---

## 功能

### 播放与队列

| 能力 | 说明 |
| :--- | :--- |
| **选集区间与无限续载** | 长篇专辑默认展示 `1-100` 集，既支持点击区间胶囊以每 100 集网格瞬时跳段，也支持下滑至列表底部自动续载后续 **50 集** |
| **智能待播列表** | 打开自动定位到**当前播放集**并向后展示 100 集（保留一键回到当前集按钮），下滑至底部自动向接口续载后续 **50 集** |
| **封面氛围全屏播控** | `ArtworkPalette` 实时从封面提取主色调生成 3 层动态渐变舞台（OLED 深色下保持纯黑），配 4.5pt Apple Music 风格极简进度条 |
| **零 CPU 动效与弹幕** | 标题跑马灯（`CATextLayer`）与三柱播放均衡器（`CALayer`）完全交由 CoreAnimation 渲染；封面评论弹幕由单次 Pass Metal `Canvas` 承载 |
| **后台与锁屏播放** | 基于 `AVAudioSession (.playback)`、`MPNowPlayingInfoCenter` 与 `MPRemoteCommandCenter`，锁屏与灵动岛完整展示封面、进度与切集控制 |
| **跳过头尾** | 支持智能（优先采用专辑官方片头片尾推荐值）与手动秒数两种模式，长按播放页剪刀图标可一键开关 |
| **倍速、定时与音效** | `0.5×–3.0×` 精细倍速记忆、快捷/自定义/播完本集暂停定时，内置助眠、人声、混响等多档音效预设与强度调节 |
| **音质与离线下载** | 默认自动择优（最高 AAC 128k），支持手动锁定档位；支持单集与整段批量离线下载，已下载音频自动优先本地播放 |

### 内容与发现

| 能力 | 说明 |
| :--- | :--- |
| **沉浸式发现首页** | 顶部双渐变功能卡片（含完整方形封面“继续收听”）、横向推荐书架、热播榜单与双列分类发现网格，频道支持自定义排序与隐藏 |
| **主播主页与作品分页** | 专辑详情页与全屏播放页点击作者名称即可直达主播主页，接入 `/revision/user/pub` 完整分页浏览该作者全部公开专辑 |
| **合并“订阅更新”页** | 将常听订阅横条、最近更新剧集与全部订阅专辑整合至单一视图，搭配历史、收藏、书签四标签页与自定义排序 |
| **云端与本地双轨续播** | 播放进度定时同步至云端历史，同时记录同专辑多个本地收听位置与任意时间点书签，支持云端历史批量管理删除 |

### 听时账本

| 能力 | 说明 |
| :--- | :--- |
| **余额核验** | 实时查询当前设备可用听时与上次核验时间（与极速版一致按设备维度计算） |
| **自动与手动领取** | 支持单次手动领取与后台阈值自动补充；领取被拒或受限时暂停自动重试并支持一键恢复 |
| **福利与接口诊断** | 展示各福利听时档位与到账时间，提供脱敏后的服务端原始返回诊断信息便于排查异常 |

### 账号、外观与备份

| 能力 | 说明 |
| :--- | :--- |
| **多种登录方式** | 支持手机号短信验证码登录（内置 `WKWebView` 极验 v4 交互验证）以及直接粘贴 Cookie / 凭据 JSON 导入 |
| **多账号与 Keychain** | 多账号一键免重登切换、设为主账号、修改本地备注名与复制 Cookie；敏感令牌全部加密落盘至系统 Keychain |
| **7 套主题与 OLED 纯黑** | 跟随系统 / 浅色 / 深色三模式，内置珊瑚、樱粉、琥珀、森绿、青瓷、静谧蓝、紫罗兰 7 套动态 HSL 色板及 OLED 纯黑背景 |
| **跨平台 JSON 备份** | 导出配置、书签与可选账号凭据为标准 `.json`，与 Android 版 XMPro 备份文件 100% 互通 |

---

## 相对上游 Android 版的演进与取舍

| 类别 | 具体变化 |
| :--- | :--- |
| **保留与互通** | 完整复刻核心加解密（AES-CBC / RSA-1024 / 历史与活动签名）、极速版听时体系、选集网格、跳过头尾、评论弹幕、多账号切换及 JSON 备份格式 |
| **iOS 专属新增** | 恢复**离线下载**与本地优先播放；支持**点击作者名直达分页主播主页**；专辑详情封面多源回退 + `seed` 零延迟渲染；待播列表与专辑列表底部自动 **+50 集无限续载** |
| **UI 与交互重构** | 参考 [missuo/kumone](https://github.com/missuo/kumone) 重构视觉体系：iOS 26+ 原生 Liquid Glass 与 iOS 16–25 玻璃胶囊双轨适配、封面动态取色全屏播放页、iOS 18+ `.zoom` 原生缩放转场、合并“订阅更新”标签 |
| **架构与性能** | 移除单页全局共享详情状态，改用每页独立 `AlbumDetailLoader` 支持多级钻取与原生左滑返回；后台切换不销毁滚动视图树，彻底保留声音列表浏览位置 |

---

## 性能与 1 小时压测实录

长篇有声书 App 最容易在长时间后台播放和频繁浏览专辑时出现内存暴涨与被系统 Jetsam 强杀。XMPro for iOS 在 Build 28–31 进行了系统级底层优化，并进行了 **1 小时（3603 秒）真实流媒体播放 + 14 轮前后台循环**自动化长稳压测：

| 测试维度 | 实测结果 | 说明 |
| :--- | :--- | :--- |
| **独立冷启动 / 前台稳态** | **`40 MB` / `43 MB`** · CPU **`0.0%`** | 首页完整加载多张封面后进入零 CPU 空闲态 |
| **1 小时压测稳态内存** | 中位数 **`95.0 MB`** · 峰值锁定 **`102.0 MB`** | 含 XCUITest 无障碍驱动附加约 `20–25 MB`；独立日常使用约 `43–72 MB` |
| **稳态内存漂移（10m → 60m）** | **`+1.23 MB / 小时`** | 第 15 分钟达峰后连续 45 分钟水平收敛 |
| **`leaks` 泄漏校验（30s → 30m → 60m）** | 净新增 **`0 字节`**（活跃节点反降） | 30s / 30m / 60m 均为系统启动期固定 1.6 KB，零业务泄漏 |
| **后台持续音频播放功耗** | CPU 均值 **`1.52%`** · 线程数 **`9–11`** | 真实流媒体连续跨 14 集播放，无线程堆积 |
| **图片缓存 (`CG Raster Data`)** | 均值 **`4.32 MB`**（上限 `4.55 MB`） | 降采样解码 + 8 MB 内存红线硬限制 |

<details>
<summary><b>展开查看 6 项核心低内存与高流畅度工程优化细节</b></summary>

<br>

1. **高频进度状态隔离（`PlaybackProgressStore`）**：将每秒多次刷新的播放进度、总时长与定时倒计时从主 `MainViewModel` 抽离到独立 `ObservableObject`，仅最小叶子视图订阅，避免播放时引发整个页面树重建。
2. **零 CPU CoreAnimation 动效**：长标题跑马灯与三柱均衡器直接基于 `CATextLayer` / `CALayer` 动画跑在 Render Server，主线程 0% 轮询开销；封面弹幕采用单次 Pass Metal `Canvas` 并随暂停自动休眠。
3. **后台非破坏性位图回收**：切入后台时不销毁 `NavigationStack` / `ScrollView`（100% 保留滚动位置），而是通过 `.xmproPurgeCoverBitmaps` 仅释放已解码 `UIImage` 位图并调用 `malloc_zone_pressure_relief(nil, 0)` 归还空闲堆页，回前台时毫秒级从磁盘缓存恢复。
4. **音频预缓冲与队列按需分页**：`AVPlayerItem.preferredForwardBufferDuration` 在前台限制 20s、后台收紧至 12s，切集立即取消旧缓冲；长专辑队列按需分页拉取，避免启动时一口气展开上万条模型。
5. **精简数据模型与异步防抖落盘**：移除 `Track` / `Album` 中冗余的原始 `raw` JSON 字典；`AppStorage` 状态写入合并防抖至后台串行队列，杜绝主线程 I/O 卡顿。
6. **全局网络缓存限流**：启动时收敛 `URLCache.shared` 内存上限至 `512 KB`，图片请求带 `inflight` 并发去重与 `CGImageSource` 按目标像素降采样解码。

</details>

---

## 技术栈与架构

| 项目 | 说明 |
| :--- | :--- |
| **语言与最低系统** | Swift 5 / 6（兼容 Xcode 16.x 与 Xcode 26/27）· `iOS 16.0+` |
| **界面与动效** | SwiftUI + CoreAnimation (`CALayer` / `CATextLayer`) + Metal `Canvas` |
| **音频与系统集成** | `AVFoundation` (`AVPlayer` / `AVAudioSession`) + `MediaPlayer` + `WebKit`（极验验证） |
| **安全与存储** | `CommonCrypto` / `Security` (Keychain) + 轻量 JSON 状态持久化 |
| **第三方依赖** | **0**（纯 Apple 系统框架，免去依赖冲突与包体积膨胀） |
| **产物架构** | `arm64`（无签名 `.ipa`，适配自签与巨魔安装） |

源码组织：

```text
Sources/
├── Core/                      # 零 UIKit 依赖的核心层（独立 SPM Target，支持 macOS swift test）
│   ├── API/                   # 接口客户端、RSA/AES 加解密、服务端时钟、登录、听时与历史同步
│   ├── Data/                  # Keychain 凭据库、防抖持久化容器、Android 互通 JSON 备份恢复
│   ├── Download/              # 离线下载队列管理器与本地文件路由
│   └── Models/                # Track / Album / Credentials / Identifiers 轻量数据模型
└── App/                       # iOS SwiftUI 应用层
    ├── Player/                # AVPlayer 音频引擎、锁屏控制、后台缓冲策略与音效预设
    ├── Theme/                 # HSL 动态色板、ArtworkPalette 封面取色器、降采样 ImageCache
    ├── ViewModel/             # MainViewModel 与隔离高频刷新的 PlaybackProgressStore
    └── Views/                 # 首页、专辑页、合并听书页、封面氛围播放页、LiquidLens 底栏与设置页
Tests/
└── XMProCoreTests/            # 核心算法向量单元测试 + 线上公开接口冒烟与回归测试
scripts/
└── gen_xcodeproj.py           # 从 Sources/**/*.swift 自动生成 XMPro.xcodeproj
```

---

## 安装

从 [Releases](https://github.com/CodeApe-Xiaoyin/XMPro-iOS/releases) 下载最新版本与校验文件：

```text
XMPro-<版本>-b<构建号>-ios-unsigned.ipa
XMPro-<版本>-b<构建号>-ios-unsigned.ipa.sha256
```

1. **校验文件完整性（可选）**：
   ```sh
   shasum -a 256 -c XMPro-0.1.24-b31-ios-unsigned.ipa.sha256
   ```
2. **导入自签工具安装**：
   - 支持 **TrollStore（巨魔）**、**SideStore**、**AltStore**、**Sideloadly**、**轻松签 / 全能签** 等工具直接安装；
   - 要求设备系统版本为 **iOS 16.0 及以上**；
   - 后续更新只要保持同一签名工具与 Bundle ID（`com.teikengstudio.xmpro`）直接覆盖安装，登录态、本地书签、配置与已下载音频均会完整保留。

---

## 构建与调试

### 快速测试与本地打包

```sh
# 1. 运行核心加解密单测与线上公开接口回归测试（无需 Xcode 工程，macOS 直接跑）
swift test

# 2. 增删 Swift 源文件或修改版本号后重新生成 Xcode 工程
XMPRO_VERSION=0.1.24 XMPRO_BUILD=31 python3 scripts/gen_xcodeproj.py

# 3. 编译真机 arm64 Release 无签名 App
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

<details>
<summary><b>展开查看：无签名 IPA 打包脚本、模拟器调试与内存分析命令、GitHub Actions 发版流程</b></summary>

<br>

#### 打包无签名 `.ipa`

```sh
APP_SRC="build/DerivedDevice/Build/Products/Release-iphoneos/XMPro.app"
rm -rf build/stage XMPro-ios-unsigned.ipa
mkdir -p build/stage/Payload
ditto "$APP_SRC" build/stage/Payload/XMPro.app
rm -rf build/stage/Payload/XMPro.app/_CodeSignature build/stage/Payload/XMPro.app/embedded.mobileprovision
find build/stage -name ".DS_Store" -delete
(cd build/stage && zip -qry ../../XMPro-ios-unsigned.ipa Payload)
shasum -a 256 XMPro-ios-unsigned.ipa
```

#### 模拟器构建、截图与内存/泄漏诊断

```sh
# 编译模拟器 Release
xcodebuild -project XMPro.xcodeproj -scheme XMPro -configuration Release \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedSim build CODE_SIGNING_ALLOWED=NO

# 安装、启动并抓取物理内存与泄漏
UDID=$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -n 1)
xcrun simctl install "$UDID" build/DerivedSim/Build/Products/Release-iphonesimulator/XMPro.app
PID=$(xcrun simctl launch "$UDID" com.teikengstudio.xmpro | awk '{print $2}')

footprint "$PID"          # 查看物理内存与分类明细 (Malloc / CG Raster / CoreAnimation)
leaks "$PID"              # 检测内存泄漏
heap -s "$PID" | head -40 # 查看堆对象占用排行
```

#### GitHub Actions 自动化构建与发版

仓库内置 [.github/workflows/build-ipa.yml](.github/workflows/build-ipa.yml)：
- 推送代码至 `main` 分支：自动运行 `XMProCore` 单元测试、编译真机 `arm64` Release 并上传无签名 `.ipa` 至 Actions Artifacts；
- 推送 `v*` 标签（例如 `git tag v0.1.25 && git push origin v0.1.25`）：在构建完成后自动创建 GitHub Release 并附带 `.ipa` 与 `.sha256` 校验文件；
- iOS 26 专属 API 均以 `#if compiler(>=6.2)` 条件保护，同时兼容 Xcode 16.x（CI `macos-15`）与 Xcode 26/27（本地完整启用 Liquid Glass）。

</details>

---

## 致谢与许可

本项目遵循 **[GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)](LICENSE)** 开源。

- [angusdevgo/XMPro](https://github.com/angusdevgo/XMPro)：上游 Android 客户端，提供核心功能设计与协议参考。
- [missuo/kumone](https://github.com/missuo/kumone)：iOS 视觉语言、Liquid Glass 双轨适配与播控交互灵感参考。
- [teikengstudio/XMPlus](https://github.com/teikengstudio/XMPlus) & [sld272/Ximalaya-Downloader-Next](https://github.com/sld272/Ximalaya-Downloader-Next)：上游接口与登录签名算法参考。

> 本项目与喜马拉雅官方无任何关联，仅供个人学习与自用研究，请使用自有合法账号并遵守相关服务条款。
