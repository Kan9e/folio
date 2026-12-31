# Folio for iPhone and iPad

基于 [proclus381/folio](https://github.com/proclus381/folio/tree/791256d493a0b40a3f3dea04e787083a612f6a06) 的非官方 iOS 分支。上游提交为 `791256d`。本分支沿用原版 GPL-3.0 许可及第三方资源的原有许可，保留原作者署名和原版界面语言。

## 安装与数据

- 适配 iOS 和 iPadOS 17 及以上的 arm64 设备。生成的 IPA 未签名，需先用自己的签名工具签名。
- 首次安装生成独立书库。要从网页迁移，请在原版设置中先导出 ZIP 备份，再在应用设置中恢复。升级时保持签名身份、应用标识和本机数据，重要书籍与批注请另存备份。
- iOS 外壳使用 WKWebView 和仅在设备本机回环地址工作的静态资源服务。只提供包内 Web 资源，书籍保存在应用的 WebKit 数据库中。无需外部服务器。在线目录和词典下载仍需网络。
- 端口首次启动时由系统分配，之后复用。端口暂时不可用时点击 Retry 重试，保留原书库来源。浏览器和应用各自存储数据。
- 原有 WebGL、翻页几何形状、纹理分辨率、字体、灯光及每帧更新策略均保留。仅复用阅读时已经完全静止的书架几何信息，灯光仍继续更新。

## 可复现构建

在装有 Xcode 的 Mac 上，从仓库根目录执行。使用 Xcode 26.3、iPhoneOS 26.2 SDK 验证了编译。

```sh
bash ios/build.sh
```

默认输出为 `build/Folio-1.0.5-iOS-b4.ipa`。可给脚本传入其他输出目录。无需 npm 依赖、CocoaPods 或开发者账号即可生成未签名包。

### 检查启动资源

构建时生成 FolioWeb.json。设备只提供清单中的资源，启动监听前先读取首页和主脚本。用 macOS 测试程序核对设备包的每个资源与实际返回值。

```sh
unzip -oq build/Folio-1.0.5-iOS-b4.ipa -d build/checked
xcrun swiftc -O -swift-version 5 -parse-as-library ios/LocalAssets.swift ios/check-assets.swift -o build/check-assets
build/check-assets build/checked/Payload/Folio.app
```

## 与上游做对照

使用带有上游提交的完整 Git 克隆。若用 ZIP 源码，将环境变量 `FOLIO_BASE` 设为对应的上游源码目录。测试使用合成书库，不会接触你的书。

```sh
node ios/check-library.mjs
node ios/check.mjs
mkdir -p build
node ios/check.mjs build/bench.js
xcrun swiftc ios/check-jsc.swift -o build/bench
build/bench build/bench.js
```

测试直接提取原版与修改后的函数，比较相同输入的输出。每项预热后交替执行 9 组，取中位数。书架测试替换了 GPU 对象，测量主线程计算耗时，不代表渲染帧率或整机功耗。批注测试替换了数据库，比较读取次数和书库状态，不以读取次数推算耗时。

## 真机验收范围

1. 导入 TXT、EPUB、普通 PDF 和扫描版 PDF，比较页数、书柜和封面。
2. 试翻页、回翻、跳页、双指缩放、灯光和纸张切换，旋转屏幕并进出后台。
3. 创建书签、荧光笔标记和手写批注，重排文字书、关闭后再打开，检查定位。
4. 导出带批注 PDF 和书库 ZIP，在干净安装中恢复测试书库。验证在线目录、词典下载与离线重启。
5. 在同一设备同一亮度下，分别检查首屏时间、翻页帧时间、峰值内存与耗电。当前分支没有真机性能结论。
