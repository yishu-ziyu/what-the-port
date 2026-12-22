# 清快 Portly

基于 [Tom John 的 WhatThePort](https://github.com/tomjohndesign/what-the-port) 的独立派生版本（MIT 许可），由 [yishu-ziyu](https://github.com/yishu-ziyu) 维护。网站：<https://portly.yishuziyu.cn>（中文）/ <https://portly.yishuziyu.cn/en>（English）。

**当前提供中英双语的 Mac 开发服务监控；后续扩展到应用与开发服务的统一资源视图。** 应用管理扩展仍在规划，本次发行没有实现完整的应用管理功能。

[下载预发行版](https://github.com/yishu-ziyu/what-the-port/releases) · [路线图](ROADMAP.md) · [本地化说明](LOCALIZATION.md) · [原项目说明](UPSTREAM_README.md)

## 当前版本能做什么

- 在菜单栏查看开发服务的端口、项目、分支、内存和 CPU。
- 原生界面支持简体中文和 English，可跟随系统；切换后重启生效。
- 保留上游的会话关联、进程详情和清理功能，以及其他应用的内存汇总。
- 终端 `wtp` 和 JSON 输出保持英文；项目名、路径和命令保持原样。

## 开发中（`main` 分支，尚未发布）

以下改动已在源码中实现，尚未作为新的预发行版发布。源码、构建产物和已安装应用须分别核对；功能验收通过后再发布：

- 服务归属与资源统计：同一启动器下的独立服务分别统计和停止；共享进程监听多个端口时，总资源去重。停止或重启该进程会影响它提供的所有端口。
- 实时字幕：从“设置 → 通用 → 实时字幕”或菜单栏右键打开，采集电脑内部声音。可选本机 SenseVoice-Small 或阶跃 StepAudio 2.5 ASR；英语翻译使用 Step 3.7 Flash，走 Step Plan。原文与译文按段配对。新模型链路的安装版验收尚未通过，不能视为已交付功能。
- 在“设置 → 通用”启用后，按 **⌘X** 拖选屏幕区域，截图直接进入剪贴板；按 Esc 取消。默认关闭，因为启用后会替代其他应用的剪切操作。
- 在“设置 → 通用”启用后，按 **⌥X** 拖选屏幕区域，调用本机配置的 `MiniMax-M3` 原样提取选区文字并写入剪贴板；按 Esc 取消，不覆盖原剪贴板。默认关闭。
- 应用内存页可从“其他应用”进入。顶部显示 macOS 识别为普通应用的运行数量和内存，辅助进程归入所属应用。系统进程、其他后台进程和开发服务器各自显示进程数和内存。点击系统进程或后台进程，可按内存用量从高到低查看每个进程的名称、PID 和内存。
- 内存条的“其他应用”分段中，Claude Code 的 CLI 本体与其负责的工具子进程（含桌面版内嵌 `claude.app` 下运行的会话）统一归入同一个 Claude Code，不再因内层包也叫 `Claude Code` 拆出第二个同名分段；Claude 桌面版及辅助进程仍归入 Claude。进程归属每次按当前责任进程和父进程链解析，不再跨扫描缓存旧归属，避免会话退出或子进程被过继后粘在原分组。该修复已安装到本机 `/Applications/Portly.app`（本地构建 `2.6.0 (33)`），尚未发布到 GitHub Releases。
- 移植上游 [#60](https://github.com/tomjohndesign/what-the-port/pull/60)：菜单栏图标只在数量或提醒状态变化时重绘，不再每 2 秒随扫描刷新场景，减少 WindowServer 无效窗口约束日志开销。网站无对应交互变化。
- 移植上游 [#62](https://github.com/tomjohndesign/what-the-port/pull/62)：增长提醒需增长持续 30 秒才触发（编译/链接子进程一闪而过造成的尖峰不再报警或计入清理原因），列表与通知文案由“泄漏”改为如实的“增长中 / Growing”（设置里开关标题仍为“内存泄漏警告 / Warn about leaks”）。同时运行命令中写明工具名（Bazel、Java、Gradle 等）时框架标签优先取命令工具而非清单猜测，项目缓存按 `cwd + command` 区分，避免同目录的 Vite、Storybook、Bazel 互相覆盖标签。英文站和中文演示、指南已同步，尚未部署网站，已随本地构建 `2.6.0 (33)` 安装到本机 `/Applications/Portly.app`。
- 能识别 Homebrew Python 和带版本号的 Python（如 `python3.13`）启动的服务。
- 服务器列表按“可清理 / 在用 / 后台工具”分组，每组显示数量和内存小计。标题改为项目名，分支以小标签显示在第二行。Hindsight 记忆服务、MCP 连接器和数据库会显示成通俗的名字，并写明“关了会怎样”；它们不会出现在清理建议里，也不会被自动清理停止。后台工具默认只显示内存最大的 2 项，其余可展开。
- 停止 Homebrew 服务（postgres、redis 等）改用 `brew services stop` 并先确认，不会停了又被系统拉起；Homebrew 服务显示服务名，不再显示 Homebrew 自己的分支。
- 停止某个工具启动的预览服务时，不会连带停止启动它的工具。
- 应用自身 CPU 占用从约 5% 降到约 1%，不再每 2 秒启动 `lsof`。

![中文设置](docs/images/settings-zh-Hans.png)

## 安装

从本仓库 [Releases](https://github.com/yishu-ziyu/what-the-port/releases) 下载最新的 `Portly-2.6.0-arm64.zip`，解压后把 `Portly.app` 移入「应用程序」（中文系统里显示为「清快」）。旧的 `WhatThePort 中文版.app` 退出后可以删掉。启动后点击菜单栏图标，或按 **⌥⌘P**。

本次预发行要求 **Apple Silicon、macOS 14+**。应用使用本地 ad-hoc 签名，尚未经过 Developer ID 公证；macOS 可能要求在系统设置中确认来源。当前已在开发者的 Mac 上验证，尚未完成第二台 Mac 的安装验证。

本派生版使用独立应用标识，保留自己的设置，不使用官方自动更新源。暂时通过 Releases 手动更新。下载官方原版请访问 [上游网站](https://whattheport.dev)。

## 从源码构建

```sh
cd WhatThePort
swift test --jobs 4
./build-localized.sh
```

需要 Xcode/Swift 工具链，首次构建会下载 SwiftPM 依赖。产物为 `.build/Portly.app`。发布包带有相关许可文本；本仓库不包含编译缓存或应用二进制。

## 与上游协作

`feature/simplified-chinese` 分支只承载通用中文支持，供上游 PR 审查。`main` 包含本派生版的发行说明、独立应用标识和未来功能。我们会继续同步适合的上游修复，也会将通用改进回馈上游。

## 来源与许可

原项目由 Tom John 创建，上游 README 声明 MIT。原说明完整保留在 [UPSTREAM_README.md](UPSTREAM_README.md)。本仓库保留原作者署名，并在 [NOTICE.md](NOTICE.md) 列出原项目与依赖许可来源。派生修改以 MIT 许可提供；见 [LICENSE](LICENSE)。

## 实时字幕（开发中，尚未发布）

![紧凑字幕条排版示例](docs/images/captions-zh-Hans.png)

上图使用固定文案展示排版，不代表新的识别或翻译结果。

选择识别模型和语音语言，点击“开始字幕”，按系统提示允许屏幕与系统音频录制，然后播放视频或音频。首次授权后可能需要重启应用。字幕按短音频段处理，不是逐字即时显示。紧凑浮窗只显示当前片段：中文译文在上，英语原文在下；翻译尚未返回时先显示原文。点击“回看”查看打开时的最近片段；点击字幕设置调整模型、语言和原文显示。运行中切换模型或语言需先停止。工具集中在顶部一排；回看、设置和关闭在悬停或键盘聚焦时出现。可选浅灰实底或透明字幕。窗口高度跟随当前内容，长段可滚动；可拖动、调整宽度并记住位置；关窗即停止采集与模型请求。

- 云端识别：使用 `stepaudio-2.5-asr`，音频发送至 `https://api.stepfun.com/step_plan/v1/audio/asr/sse`。只使用 Step Plan，不回退到按量接口或其他供应商。
- 本机识别：复用 `~/Downloads/项目与数据/agent_audio_funasr/` 中的 SenseVoice-Small 可执行文件、模型与 VAD。音频不发送给云端识别；临时 WAV 在识别后删除。不随应用分发模型，也不自动下载安装其他模型。
- 英语翻译：使用同一 Step Plan 的 `step-3.7-flash`。即使选择本机识别，英语文字仍会发送到云端翻译。中文原文模式不调用翻译。
- 凭据：从现有 `~/.config/ai-providers/env.local` 读取 `STEPFUN_API_KEY`；环境变量可覆盖。密钥不写入仓库或应用包。

不采集麦克风。云端音频仅保留在应用内存中，本机识别需要临时音频文件；不保存字幕文件。界面在启动前明确显示音频与文字的发送对象。权限、网络、模型和翻译错误会直接显示，不静默切换供应商。识别队列满时停止并提示，不静默丢弃片段。

本地 ad-hoc 签名的新版可能与旧授权签名不匹配。若开关开启仍被拒绝，应核对运行路径与 macOS 权限日志，再重新登记当前安装版的授权；不能仅凭开关状态判断权限可用。

## 本地中文版：AI 用量（构建 21）

AI 用量默认关闭。在“设置 → 通用”开启“显示 AI 用量”后，打开菜单栏里的 AI 用量页即可开始统计和查询。关闭开关会隐藏入口并停止查询。

菜单栏 → AI 用量 → 服务商详情。九个入口：Codex、Claude、Cursor、OpenCode Go、Antigravity、z.ai、MiniMax、Kimi Code、StepFun。只展示各服务商真实返回的业务名称、额度周期、重置时间和明细；节奏与环形共用读数。Codex Pro 本机只返回每周窗口，StepFun 本机返回积分额度，均不虚构其他周期。本地估算不展示真实剩余额度或节奏预测。单个服务商失败不隐藏其他读数；明确登录失效隐藏当前读数，临时失败保留原采集时间。

复用随应用打包的 CodexBar CLI 0.68.0。配置首次复制到 `~/Library/Application Support/com.whattheport.app.local.zh/ai-usage/providers.json`，权限 0600；后续显式使用新配置，原配置不改动。浏览器／外部登录的活动账号不能提前证明，因此除 Codex 外不恢复磁盘缓存，重新查询；旧读数注明采集时账号。完整历史和多账号尚未迁移。

本地中文版构建使用已有稳定证书，`WhatThePort/local-signing.env` 保存本机证书选择（不提交）；不再使用会随每次更新变化的 ad-hoc 签名。截图权限的真实双次操作仍需验收，见 [权限记录](docs/development/2026-10-03-screenshot-permission.md)。本地构建需将查询程序及 `CodexBar_CodexBarCore.bundle` 放入 `WhatThePort/.build/ai-usage-reader/`，运行 `cd WhatThePort && ./build-localized.sh`。运行时使用新应用自身的 `Contents/Helpers/`，不引用旧 GUI 安装目录。源码发现与适配原因见 [CodexBar 阅读记录](docs/development/codexbar-source-notes.md)。官网使用明确标记的示意数据，不读取访问者账号。Claude 官方订阅经用户授权后只读默认 Claude Code 登录项，以 OAuth 查询，Token 不写入配置或缓存，不继承第三方 API 路由；OpenCode Go 当前只有本地估算。本次不卸载 CodexBar、不提交或发布新版。
