# Folio for Android

基于 [Folio 1.0.5](https://github.com/proclus381/folio) 和本仓库 [ios-performance 的通用优化](https://github.com/Kan9e/folio/tree/0b97a568f8e9ef0b1051f384efbca2c7fbb30c17)。沿用原项目 GPL-3.0 与所含第三方资源许可。非官方测试版。

## 安装和更新

- 支持安装到 Android 8.0（API 26）及以上，要求 OpenGL ES 3.0、WebGL 2 和近期的 Android System WebView。最低安装版本不代表旧系统内置的 WebView 能运行所有功能。
- APK 已签名，可直接安装。应用标识为 `io.github.kan9e.folio`。本地构建时指定同一签名目录才能延续签名。保管好该目录，不要提交或上传。
- GitHub Actions 在每个新运行环境生成独立测试签名。请勿混用不同签名的安装包。换签名前先导出书库 ZIP 并核对备份，卸载会清除本地书库。
- Android、网页与 iOS 分开存储书库，可用 Folio 设置中的 ZIP 备份及恢复迁移。在线目录和词典下载需要网络。

## 实现

Android 外壳使用平台 WebView。通过固定 HTTPS 来源在设备内读取包内静态文件，不需要外部服务器。保留上游的 WebGL、PDF.js、电子书排版、字典、书架及批注实现。仅在打包时向入口页加入 Android 适配脚本，网页与 iOS 版本不加载该脚本。

导入使用系统文件选择器。目录导入保留相对路径，按需读取选定目录的文件，导入结束即释放临时映射。导出 PDF 和 ZIP 使用系统创建文档窗口，每块最多 192 KiB，写完才确认成功。没有申请全盘文件访问权限。

## 复现

使用 JDK 17、Android SDK Platform 35、Build Tools 35.0.0、Node 20+、Python 3、OpenSSL、zip 和 shasum。将 ANDROID_HOME 指向 SDK。无需 Android Studio、Gradle 或第三方运行库。在仓库根目录运行以下命令。

```bash
node android/test.mjs
FOLIO_KEY_DIR="$HOME/.folio-android-signing" bash android/build.sh
```

首次运行会在指定目录生成签名材料。后续继续使用相同目录。未指定目录时使用一次性签名。输出位于 `build/android/Folio-1.0.5-Android.apk`。若仅需一次性安装测试，可以在本分支 [Actions](https://github.com/Kan9e/folio/actions/workflows/android.yml) 成功构建后下载 Folio-Android-test 并解压。

## 测试范围

- 构建时验证分块传输、取消保存、写入失败、中文目录和文件按需读取，并检查 DEX、签名、ZIP 对齐、Web 资源字节。
- [模拟器工作流](https://github.com/Kan9e/folio/actions/workflows/android-smoke.yml) 在独立测试 APK 中检查 WebGL 初始化、合成 TXT 导入和强制重启后的持久化。只在修改模拟器脚本或工作流时自动运行。
- 真机仍需验证系统选择器、多文件与嵌套目录、EPUB、扫描 PDF、手写标注、ZIP 恢复、旋转、系统返回、低内存恢复和不同 GPU 的翻页流畅度。桌面 JavaScript 跑分不能作为安卓整机性能结论。
