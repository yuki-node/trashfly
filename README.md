# trashfly

trashfly 是一个 macOS 菜单栏小应用。废纸篓里的项目越多，Dock 桶口附近飞舞的像素苍蝇就越多。

## 安装

适用于 macOS 13 及以上版本，支持 Apple 芯片和 Intel Mac。[下载安装包（ZIP，保留 Finder 图标）](https://github.com/yuki-node/trashfly/releases/latest/download/trashfly.pkg.zip) · [直接下载 PKG](https://github.com/yuki-node/trashfly/releases/latest/download/trashfly.pkg)

### 首次安装

1. 如果下载的是 ZIP，先双击解压，再双击 `trashfly.pkg`。
2. 这个安装包未经 Developer ID 签名或 Apple 公证。如果 macOS 提示「未打开“trashfly.pkg”」或无法验证开发者，点 **「完成」** 保留文件。
3. 确认文件来自本项目的 GitHub Release 后，打开 **「系统设置」→「隐私与安全性」**，向下滚动到「安全性」，在 `trashfly.pkg` 旁点 **「仍要打开」**。
4. 按提示确认身份并点 **「打开」**，按安装器指引操作，直到显示「安装成功」。此时可在 Finder 的「应用程序」中找到 `/Applications/trashfly.app`。[Apple 官方操作说明](https://support.apple.com/zh-cn/102445)

### 启动与使用

从「应用程序」打开 trashfly。点击菜单栏的小苍蝇可以查看项目数、暂停或继续飞行，也可以退出。

首次启动时，在「系统设置 → 隐私与安全性 → 辅助功能」中允许「trashfly」定位 Dock 废纸篓。接着在自动化提示中允许查询 Finder。如果跳过任一步，可以从苍蝇菜单重新打开相应设置。若 macOS 要求重新打开应用，请退出后再次双击。

应用每隔约 2.5 秒向 Finder 请求废纸篓的顶层项目总数。空篓时没有苍蝇。项目数达到 1、2、4、8、16、32、64、128 时各增加一只，最多八只。清空废纸篓会触发一次飞散动画。Dock 隐藏时动画暂停显示，恢复后继续。

## 本地构建

需要 macOS 13 或更新版本，以及 Xcode Command Line Tools。

```sh
./scripts/build.sh
```

构建生成 `build/trashfly.app`、`build/trashfly-<版本>.pkg` 和保留文件图标的 `.pkg.zip`。默认使用本地临时签名，安装包未经 Developer ID 签名或 Apple 公证。下载后 macOS 可能会提示无法验证开发者。

发布新版本时，把已验证的 PKG 和 ZIP 分别复制为 `dist/trashfly.pkg` 和 `dist/trashfly.pkg.zip`，运行 `(cd dist && shasum -a 256 trashfly.pkg trashfly.pkg.zip > SHA256SUMS)`，一起提交到 `main`。GitHub Actions 会校验文件，再按应用版本创建 Release 并上传安装包。

如有 Developer ID 证书，可在构建前设置 `APP_SIGNING_IDENTITY` 和 `INSTALLER_SIGNING_IDENTITY`。设置 `NOTARYTOOL_PROFILE` 后，脚本也会提交公证并附加票据。

## 验证

以下检查使用模拟数量和屏幕坐标，可以在未授予系统权限时运行。

```sh
mkdir -p build/ModuleCache
xcrun swiftc -module-cache-path build/ModuleCache Sources/{Dock,Swarm,Trash}.swift Tests/Checks.swift -o build/checks
build/checks
```
