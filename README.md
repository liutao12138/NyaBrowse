# Nya / 喵览

一个鸿蒙（HarmonyOS）浏览器 —— 单页架构、原生质感、可嗅探页面视频，支持手机 / 平板 / 2in1。

![图标](home/src/main/resources/base/media/startIcon.png)

[中文](README.md) | [English](README_EN.md)

## 特性

- **原生质感 UI**：单行标题栏、卡片式标签页、滚动自动隐藏顶栏；新标签页为大搜索框 + 圆形图标磁贴。
- **视频嗅探**：DOM / XHR / fetch 钩子嗅探页面视频，`MeowVideoPlayer` 浮层内直接播放，不跳第三方页面。
- **异常跳转守卫**：`redirectGuard` 拦截循环重定向（3 秒内重复 URL）、长链跳转（12 秒内超 6 次）与外部 scheme（mailto / tel / intent 等），弹出「网页尝试跳转！」对话框由用户决定，不再静默劫持标签页。
- **无痕模式**：首个 `onPageBegin` 即生效；无痕标签不记录嗅探视频、存在无痕标签时禁用第三方 Cookie、关闭时清理 webstate 残留。
- **书签 / 历史 / 下载**：本地持久化，走 TaskPool + fastbuffer 读写，不阻塞主线程。
- **折叠屏与多窗口**：折叠 / 展开两种状态保持一致的单行顶栏；支持 2in1 与自由窗口多实例。
- **可定制**：地址栏聚焦 / 常驻可配置，按钮槽位系统可重排标题栏、MORE 面板等控件。

## 技术栈

- **ArkTS + ArkUI**（状态管理 V2：`@ObservedV2` / `@Trace` / `AppStorageV2`）
- 单页架构：全部功能通过对话框（`Woof*`）与标签页（`meowTabsBunch`）实现，无路由页面
- 内部框架 `CatsTypicalFramework`：生命周期编排、状态接线、工具集
- 多模块形态：`hosts/app`（标签页 / 下载 / 草稿板）、`hosts/system`（对话框 / 性能 / 窗口）、`hosts/userdata`（书签 / 历史 / 快捷键 / 设置）

目录职责、状态接线规则与开发约定见 [AGENTS.md](AGENTS.md)。

## 构建

环境：DevEco Studio + HarmonyOS SDK（targetSdk 26.0.1 / compatibleSdk 26.0.0）。

```bash
# 需要设置环境变量
DEVECO_SDK_HOME=<SDK 路径>
JAVA_HOME=<DevEco Studio>/jbr   # jbr/bin 加入 PATH

# 构建 debug HAP（产物 home/build/default/outputs/default/home-default-signed.hap）
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

> ⚠️ 两个产品形态：`default`（HarmonyOS）与 `ohos`（OpenHarmony），单模块 `home`。
> 改包名或首次构建需在 DevEco 重新生成自动签名 profile。

## 安装运行

```bash
# 真机 / 模拟器（hdc 在 SDK toolchains 下）
hdc tconn <设备 IP>:<无线调试端口>
hdc -t <设备> app install -r home-default-signed.hap
hdc -t <设备> shell aa start -a EntryAbility -b meow.liny.browser.nya
```

## 版本与许可

- 包名 `meow.liny.browser.nya`，当前版本 **2.2.0**（`AppScope/app.json5`）。
- 支持设备：phone、tablet、2in1。

## 致谢

基于 [awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT)（Liny 的喵览 2.0）重构而来 —— 原项目的架构与代码是这一切的基础，上游性能基准见 [BENCHMARKS](previews/BENCHMARKS.md)。