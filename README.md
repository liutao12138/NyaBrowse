# Nya / 喵览

一个鸿蒙（HarmonyOS）浏览器，基于 [awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT)（Liny 的喵览 2.0）重构而来。

![图标](home/src/main/resources/base/media/startIcon.png)

[中文](README.md) | [English](README_EN.md)

## 关于本仓库

本仓库是上游 Liny 版喵览的个人分支（fork），在上游 2.0 的基础上做了大量本地化改造：

- **重命名**：App 更名为 **Nya / 喵览**（包名 `meow.liny.browser.nya`）。
- **UI 全面重构**：原生华为浏览器风格——单行标题栏、卡片式标签页、滚动自动隐藏顶栏、新标签页大搜索框 + 圆形图标磁贴。
- **视频嗅探**：DOM/XHR/fetch 钩子嗅探页面视频，`MeowVideoPlayer` 浮层内直接播放；修复 DPlayer 在 ArkWeb 上的 AbortError（play() 自动重试看门狗），并新增播放探测日志便于排查。
- **异常跳转守卫**：`redirectGuard` 拦截循环重定向（3 秒内重复 URL）、长链跳转（12 秒内超 6 次）、外部 scheme（mailto/tel/intent 等），弹出「网页尝试跳转！」对话框由用户决定，不再静默劫持标签页。
- **精简界面**：MORE 面板只保留书签 / 历史 / 下载 / 页内搜索 / 设置五项；标签切换独立弹层；地址栏聚焦/常驻可配置。
- **无痕模式修复**：构造时即打无痕标记（首个 onPageBegin 就生效）、无痕标签不记录嗅探视频、存在无痕标签时禁用第三方 Cookie、关闭时清理 webstate 残留。
- **折叠屏适配**：单行标题栏在折叠/展开两种状态下保持一致，折叠时地址栏弹性布局防止按钮被挤出屏幕。

## 技术栈

- **ArkTS + ArkUI**（状态管理 V2：`@ObservedV2` / `@Trace` / `AppStorageV2`）
- 单页架构：全部功能通过对话框（`Woof*`）与标签页（`meowTabsBunch`）实现，无路由页面
- 内部框架 `CatsTypicalFramework`：生命周期编排、状态接线、工具集
- TaskPool / fastbuffer 承载书签与历史读写，不阻塞主线程
- 多窗口支持（2in1 / 自由窗口）

开发约定与架构细节见 [AGENTS.md](AGENTS.md)。

## 构建

环境：DevEco Studio + HarmonyOS SDK（目标 API 26）。

```bash
# 需要设置环境变量
DEVECO_SDK_HOME=<SDK 路径>
JAVA_HOME=<DevEco Studio>/jbr   # jbr/bin 加入 PATH

# 构建 debug HAP（产物 home/build/default/outputs/default/home-default-signed.hap）
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

> ⚠️ 两个产品形态：`default`（HarmonyOS）与 `ohos`（OpenHarmony），单模块 `home`。
> 改包名或首次构建需在 DevEco 重新生成自动签名 profile。

## 与上游的关系

- 上游主分支：[awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT)（原项目说明、2.0 迁移注意事项与性能基准见其 README）
- 性能对比参考：[BENCHMARKS](previews/BENCHMARKS.md)（上游作者实测）
- 上游最新提交（2026-12-11）之后的本地改动均在本仓库 `master` 分支。

## 致谢

- 原作者 **Liny**（awaLiny2333）及其上游项目——本仓库的一切基础。
- 上游性能数据与基准测试由 Liny 在 MateBook Fold 上产生。