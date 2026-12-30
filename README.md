<p align="center">
  <img src="docs/images/app-icon.png" width="128" height="128" alt="VoiceText 应用图标">
</p>

<h1 align="center">VoiceText</h1>

<p align="center"><strong>把云端语音听写直接融入 macOS 中文输入法</strong></p>

VoiceText 是一款原生 macOS 中文输入法。平时用拼音打字，轻按右 Option 开始听写，再按一次将文字填入当前文本框。

## 预览

<p align="center"><strong>语音听写</strong></p>

<p align="center">
  <img src="docs/images/voice-dictation.gif" width="400" alt="浅色和深色模式下的语音听写演示，浮窗实时显示识别文字，结束录音后将文字插入备忘录">
</p>

<p align="center"><strong>拼音输入</strong></p>

<p align="center">
  <img src="docs/images/pinyin-candidates.png" width="400" alt="在 macOS 备忘录输入 ni hao 时显示的 VoiceText 拼音候选窗">
</p>

## 功能

- **拼音输入** — 基于 Rime 和白霜词库，支持全拼、简拼、纠错、词频学习和简繁切换。
- **语音听写** — 支持六家云端识别服务，实时预览文字，在 VoiceText 中英文模式下均可听写。
- **选区朗读** — 选中文字即可朗读，可用 macOS 系统声音或云端语音。
- **文本整理** — 可接入文本模型整理听写内容，默认关闭，整理失败时保留原文。
- **个性化外观** — 支持横排、竖排和深浅色模式，可调整字体、圆角和间距。
- **语音历史** — 在本机查看、复制和删除听写记录。

## 安装

需要 Apple Silicon Mac、macOS 14 或更高版本、Xcode 15 或更高版本和 Python 3。首次构建需联网下载依赖。

在仓库根目录运行以下命令，构建并打开应用。

```sh
bash Scripts/build.sh
open build/DerivedData/Build/Products/Release/VoiceText.app
```

1. 在 VoiceText 的「输入」页点击「注册输入法」。
2. 前往「系统设置 → 键盘 → 输入法」，添加并切换到 VoiceText。

<p align="center">
  <img src="docs/images/settings.png" width="720" alt="VoiceText 设置的输入页，显示简繁切换、快捷键和注册输入法入口">
</p>

如果找不到 VoiceText，先重新打开系统设置，仍未出现时重新登录 macOS。[更新与卸载](docs/usage.md#更新与卸载)

## 使用

### 语音听写

在「设置 → 语音」开启「语音输入」，选择一家服务商并保存凭据。首次使用时允许麦克风访问，授权后再按一次听写键。

| 服务商 | 所需凭据 |
| --- | --- |
| 火山引擎、百度智能云、Soniox | 对应服务的 API Key |
| 阿里云百炼 | 华北 2（北京）业务空间 ID、API Key |
| 腾讯云 | AppID、SecretId、SecretKey |
| 科大讯飞 | AppID、APISecret、APIKey |

单次听写最长 3 分钟，科大讯飞为 60 秒。无法自动填入时，可从浮窗复制结果。[模型与配置详情](docs/usage.md#语音听写)

### 选区朗读

在「设置 → 朗读」开启功能，选中文字后按 ⌥R。默认使用 macOS 系统声音，无需密钥。也可配置火山引擎、阿里云百炼或腾讯云。[云端朗读配置](docs/usage.md#云端朗读)

### 默认快捷键

| 操作 | 快捷键 |
| --- | --- |
| 切换中英文 | 轻按 Shift，光标旁短暂显示「中」或「A」 |
| 开始或结束听写 | 轻按右 Option |
| 取消听写 | Esc |
| 开始、暂停或继续朗读 | ⌥R |
| 终止朗读 | ⌥⇧R |

## 数据与隐私

- **权限** — 听写需要麦克风权限。选区朗读需要辅助功能权限，部分应用中会临时使用剪贴板，内容可能被剪贴板历史工具记录。
- **云端服务** — 听写音频和支持的热词会发送给识别服务。启用文本整理或云端朗读时，相关文本会发送给对应服务。云端调用和试听可能产生费用。
- **本地存储** — 密钥保存在本地文件中，未使用钥匙串加密。听写历史保留至手动删除，卸载应用默认保留数据和密钥。[本地数据位置](docs/usage.md#数据与隐私)

## 开发与贡献

VoiceText 使用 Swift、InputMethodKit 和 AppKit 开发。构建、测试、签名与公证步骤见[开发与发布指南](docs/development.md)。

## 第三方组件与许可证

项目使用 librime、白霜、`melt_eng` 等组件和资源，详见[第三方组件与资源声明](ThirdPartyNotices/README.md)。
