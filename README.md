# trashfly

trashfly 是一个 macOS 菜单栏小应用。废纸篓里的项目越多，Dock 桶口附近飞舞的像素苍蝇就越多。

## 安装

适用于 macOS 13 及以上版本，支持 Apple 芯片和 Intel Mac。

[下载安装包](https://github.com/yuki-node/trashfly/releases/latest/download/trashfly.dmg)，双击打开 DMG，把左侧的 **trashfly** 拖到右侧的 **Applications（应用程序）** 即可。

### 启动与使用

从「应用程序」打开 trashfly。点击菜单栏的小苍蝇可以查看项目数、暂停或继续飞行，也可以退出。

当前发布版未经 Apple 公证。如果首次打开时 macOS 提示无法验证开发者，请确认下载来源，点「完成」，再到「系统设置 → 隐私与安全性」为 trashfly 选择「仍要打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

每次启动时，trashfly 会检查辅助功能权限。如果尚未授权，点引导窗口里的「打开辅助功能设置」，然后打开 trashfly 的开关。选「稍后」可以暂时收起引导，之后从菜单栏的小苍蝇选择「允许定位废纸篓…」即可再次打开。授权生效后，应用会自动继续。首次查询废纸篓数量时，请允许 trashfly 访问 Finder。若 macOS 要求重新打开应用，请退出后再次双击。

**覆盖安装新版时**，先从菜单栏退出旧版，再把 DMG 中的 trashfly 拖到「应用程序」，选「替换」，从「应用程序」打开新版。当前安装包使用临时签名，换版本后 macOS 可能要求重新授权。

如果「辅助功能」里的 trashfly 已经打开，新版仍提示需要授权，请对照引导窗口里的版本和路径。选中旧的 trashfly，点「−」移除，再点「+」添加当前运行的应用并打开开关。点引导里的「在 Finder 中显示当前应用」可以定位这份副本。

苍蝇会绕着桶口飞，也会掠过桶身，在桶沿收起翅膀歇一会儿。慢慢靠近可以观察它们。快速扫过，或把文件拖向桶口，最近的一两只会让开。鼠标离开后，它们会飞回来。

应用定期向 Finder 查询废纸篓的顶层项目总数。启动时，已有的苍蝇直接在桶边活动。运行中每次升档，新增的苍蝇会从 Dock 外侧飞来，绕桶一圈再落下。空篓时没有苍蝇。项目数达到 1、2、4、8、16、32、64、128 时各增加一只，最多八只。清空废纸篓会触发一次飞散动画。Dock 隐藏时动画暂停显示，恢复后继续。

## 卸载

在 Finder 的「应用程序」中将 trashfly 移到废纸篓。如果 Finder 提示它正在运行，请先从菜单栏的小苍蝇选择「退出 trashfly」。

从 Finder 直接移到废纸篓时，运行中的 trashfly 也会尝试清理。如果 macOS 已经注销了应用，或你在删除前已退出，开关可能会保留。此时请前往「系统设置 → 隐私与安全性 → 辅助功能」，选中 trashfly，点列表下方的减号（−）移除。启动台图标由 macOS 刷新。

## 本地构建

需要 macOS 13 或更新版本，以及 Xcode Command Line Tools。

```sh
./scripts/build.sh
```

构建在临时目录生成应用，打包后只保留拖拽安装盘 `build/trashfly-<版本>.dmg`。默认使用本地临时签名，安装包未经 Developer ID 签名或 Apple 公证。下载后 macOS 可能会提示无法验证开发者。

发布新版本时，把已验证的 DMG 复制为 `dist/trashfly.dmg`，运行 `(cd dist && shasum -a 256 trashfly.dmg > SHA256SUMS)`，一起提交到 `main`。GitHub Actions 会校验文件，再按应用版本创建 Release 并上传安装包。

如有 Developer ID 证书，可在构建前将 `APP_SIGNING_IDENTITY` 设为 Developer ID Application 签名身份。设置 `NOTARYTOOL_PROFILE` 后，脚本也会为 DMG 提交公证并附加票据。

## 验证

以下检查使用模拟数量和屏幕坐标，可以在未授予系统权限时运行。

```sh
mkdir -p build/ModuleCache
xcrun swiftc -module-cache-path build/ModuleCache Sources/{AppRemovalMonitor,Dock,Swarm,Trash}.swift Tests/Checks.swift -o build/checks
build/checks
```

## 支持项目

[![Buy me a coffee，点击查看微信收款码](media/support/buy-me-a-coffee.svg)](media/support/wechat-pay.jpg)
