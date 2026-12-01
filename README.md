<p align="center">
  <img src="docs/images/app-icon.png" width="128" height="128" alt="VoiceText 应用图标">
</p>

<h1 align="center">VoiceText</h1>

<p align="center"><strong>把云端语音听写直接融入 macOS 中文输入法</strong></p>

VoiceText 是一款轻量的原生 macOS 输入法。平时用 Rime 打拼音，想用语音时轻按右 Option 即可开始听写，再按一次结束。识别结果可以直接输入到当前文本框。

## 预览

<p align="center"><strong>语音听写</strong></p>

<p align="center">
  <img src="docs/images/voice-dictation.gif" width="400" alt="语音听写演示，结束录音后备忘录插入「欢迎使用 Voice Text。」">
</p>

<p align="center"><strong>拼音输入</strong></p>

<p align="center">
  <img src="docs/images/pinyin-candidates.png" width="400" alt="在 macOS 备忘录输入 ni hao 时显示的 VoiceText 拼音候选窗">
</p>

## 功能

- **语音听写**：支持火山引擎、阿里云百炼和腾讯云，默认轻按右 Option 开始，再按一次结束，Esc 取消；快捷键可更改。
- **中文输入**：支持白霜方案中的全拼、简拼、`u/v` 兼容和手滑纠错。连续输入可生成最多 3 条整句候选，支持词频学习、简繁转换和中英文标点。
- **候选窗口**：支持横排或竖排、浅色或深色，以及字体、字号、圆角和间距设置；可展开多行候选。
- **中英文切换**：轻按左侧或右侧 Shift；用 Shift 输入大写、按组合键或配合鼠标选中文字时不会切换。
- **文本整理**：可选地用单独配置的文本模型整理转写结果，默认关闭；整理失败时保留原始转写。
- **语音历史**：在本机保存原始转写和最终文本，支持复制、删除和清空。

## 环境要求

- Apple Silicon Mac，macOS 14 或更高版本
- Xcode 15 或更高版本
- Python 3 和构建时的网络连接，用于下载依赖和准备资源

不需要 Homebrew 或第三方 Swift 包；应用运行时不需要 Python。

## 构建和安装

在仓库目录运行：

```sh
bash Scripts/build.sh
```

首次构建会下载固定版本的 librime、词库、`zh-moqi` 模型和英文降权脚本，并准备 Xcode 工程。librime 发布包、模型和英文降权脚本均校验 SHA-256。默认构建使用 Release 配置，应用输出到以下路径。

```text
build/DerivedData/Build/Products/Release/VoiceText.app
```

双击应用，在「输入」页点击「注册输入法」，然后在系统设置 → 键盘 → 输入法中添加 VoiceText。也可以在构建后运行 `bash Scripts/install.sh`。应用安装在 `~/Library/Input Methods/VoiceText.app`，无需管理员权限。

<p align="center">
  <img src="docs/images/settings.png" width="720" alt="VoiceText 设置的输入页，显示简繁切换、快捷键和注册输入法入口">
</p>

如果系统设置中没有出现 VoiceText，请关闭并重新打开系统设置；仍未出现时，重新登录 macOS 后再试。注册成功后仍需手动添加、切换并测试输入法。

更新已安装的版本请使用 `Scripts/install.sh`：当前输入源是 VoiceText 时，脚本会先切换到 ABC。随后退出旧实例并备份旧应用，再替换和注册。用户词典和历史会保留。卸载时先切换到 ABC、退出 VoiceText，从系统设置中移除输入源，再将安装的应用移到废纸篓；用户数据和本地密钥默认保留。

也可直接打开已提交的 `VoiceText.xcodeproj`。首次在 Xcode 中构建前，先运行 `python3 Scripts/bootstrap.py` 和 `python3 Scripts/prepare_resources.py`。增加源文件后运行 `python3 Scripts/generate_project.py` 更新工程。

## 使用语音听写

在设置的「语音」页选择服务商，填写对应凭据并保存密钥，然后启用麦克风试录。讯飞单次录音最长 60 秒，其余服务商最长三分钟。调用云服务可能产生费用。

| 服务商 | 模型 | 配置 |
| --- | --- | --- |
| 火山引擎 | 豆包流式语音识别2.0 | 选择新版 API Key 或旧版 App ID / Access Token，使用小时版，按语音时长计费 |
| 阿里云百炼 | `qwen-audio-3.1-asr-flash-message` | 华北2（北京）的业务空间 ID 和 API Key |
| 腾讯云 | `Hy-ASR-3.0-preview` | 开通语音识别服务，填写 AppID、SecretId 和 SecretKey |
| 科大讯飞 | `Spark-ASR-2.0` | 开通语音听写大模型（中英）V2.0，填写 AppID、APISecret 和 APIKey |
| 百度智能云 | `qianfan-asr-v1` | 开通千帆实时语音识别大模型，填写千帆 API Key |
| Soniox | `stt-rt-v6` | 填写 Soniox API Key |

所有服务商都在录音时通过 WebSocket 分段发送音频。设置里的「测试连接」无需打开麦克风，讯飞、百度智能云和 Soniox 会发送一小段程序生成的静音来验证服务。火山引擎的「语义顺滑」和阿里云百炼的「文本润色」默认关闭。开启后由识别服务整理语气词和口语重复。

可以在「设置 → 语音 → 热词」添加英文术语、人名或项目名。词条以标签显示，可拖动排序、点击编辑或删除，也可批量粘贴（每行一个词条）。热词自动保存在本机，每次听写会发送当前服务商支持的词条。混元会跳过含空格的词条，讯飞的单次热词上下文最多 2 KB。百度智能云的 `qianfan-asr-v1` 暂无热词参数。

识别完成后，文本会发送到当时的活动文本框；等待期间可以移动光标或切换应用。如果没有可靠的活动输入目标、已切换到其他输入法或正在应用设置中，结果会显示在可复制的面板中。输入法无法通用地确认目标应用是否接收了文字，因此界面显示「已发送」。密码框和特殊编辑器等场景需要实际验证。

## 输入方案

VoiceText 使用 Swift、InputMethodKit 和 AppKit 开发。

中文词库选用白霜的 `8105`、`base`、`ext` 和 `others`，整句候选使用随包提供的 `zh-moqi` 模型。中文模式下可直接选择 `melt_eng` 提供的英文单词。中文和英文候选的初始权重分别为 1.2 和 0.7。降权名单中的英文候选排得过靠前时会按白霜规则后移。

## 数据与隐私

- **音频与文本**：音频发送至用户配置的 ASR 服务；启用文本整理时，识别文本也会发送至配置的文本服务。应用启动时会清理旧版留下的临时录音文件。
- **密钥**：保存在 `~/Library/Application Support/VoiceText/Credentials/credentials.json`，目录权限为 0700、文件权限为 0600；不使用钥匙串加密。请勿将密钥提交到仓库。
- **词典和历史**：分别保存在 `~/Library/Application Support/VoiceText/Rime` 和 `~/Library/Application Support/VoiceText/history.sqlite`。历史长期保留，直到用户手动删除。
- **权限**：语音功能需要麦克风权限；应用不申请辅助功能、屏幕录制或输入监控权限，不记录键盘输入正文、API 请求正文或鉴权头。

## 测试与发布

```sh
bash Scripts/test.sh
```

测试包括 Swift 核心测试和真实 librime 的 1000 次会话测试，不需要 API Key，也不会修改系统输入源。自动测试通过不代表云端识别、目标应用焦点或日常使用兼容性已经完成验收。

本地构建使用 ad hoc 签名，适合开发测试。准备公开分发时，需要检查第三方许可证、使用 Developer ID 签名并完成公证，同时在最终安装路径重新验证麦克风权限：

```sh
SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE='your-profile' bash Scripts/package.sh
```

打包脚本生成 `build/Distribution/VoiceText.zip`。未配置 Developer ID 签名和公证时，ZIP 仅供开发测试。

## 第三方组件与许可证

项目使用 librime、librime-lua、librime-octagram、白霜和 `melt_eng` 等组件与资源。白霜全拼规则、英文降权脚本和 `zh-moqi` 模型固定于上游提交 `af22941`。构建脚本会下载对应的上游资源及许可证。各组件的来源、版本和许可证见[第三方组件与资源声明](ThirdPartyNotices/README.md)。
