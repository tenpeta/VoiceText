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

- **选区朗读**：在「设置 → 朗读」中开启。默认按 ⌥R 开始、暂停或继续，按 ⌥⇧R 终止。终止快捷键仅在朗读和暂停期间生效，空闲时可供其他应用使用。两个快捷键均可自定义。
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

在设置的「语音」页选择服务商，填写对应凭据并保存密钥，然后启用麦克风试录。麦克风由后台 VoiceText 申请和使用，设置窗口显示后台的授权状态。首次按听写键若出现系统授权请求，允许后再按一次开始录音。若已拒绝，请在「系统设置 → 隐私与安全性 → 麦克风」中允许 VoiceText。讯飞单次录音最长 60 秒，其余服务商最长三分钟。调用云服务可能产生费用。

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

使用 VoiceText 输入法时，识别完成后，文本会发送到当时的活动文本框；等待期间可以移动光标或切换应用。如果没有可靠的活动输入目标、已切换到其他输入法或正在应用设置中，结果会显示在可复制的面板中。输入法无法通用地确认目标应用是否接收了文字，因此界面显示「已发送」。密码框和特殊编辑器等场景需要实际验证。

## 全局语音输入

在「设置 → 语音」打开「启用语音输入」，可在所有输入法下使用同一个快捷键。关闭后，VoiceText 输入法内也不会触发听写。可选左右 Command、Option、Control、Fn 或 F1–F20，按 Esc 取消。全局听写与选区朗读共用辅助功能权限，在「设置 → 输入 → 系统设置」查看授权状态或打开系统设置。

全局录音优先写入原来仍有焦点的控件。应用只提供窗口信息时，仅在原窗口仍处于前台、期间没有点击或按普通键时尝试粘贴。部分文本框需要临时使用剪贴板粘贴，内容可能被剪贴板历史工具记录。若无法确认焦点，结果保留在悬浮条中供复制。

## 关闭设置窗口

后台输入法进程名为 `VoiceText`，设置窗口按需在 `VoiceText Settings` 进程中打开。点击红色关闭按钮或按 ⌘W 即可退出设置进程，保留后台输入法、听写和朗读。设置窗口处于前台时，⌘Q 也只退出设置进程。最小化窗口不会释放该进程。需要调整选项时，从输入法菜单重新打开「设置…」。

可用 `swift Scripts/measure.swift` 分别在打开设置前、打开后和关闭后采样。打开时有两个进程，关闭后应只剩原来的输入法 PID。比较时使用同一列的 `phys_footprint`，不要将它与 `resident` 相加。

## 选区朗读

在「设置 → 朗读」开启功能。首次使用默认选择「macOS 系统」，也可切换到火山引擎、阿里云百炼或腾讯云。点击当前服务商卡片修改配置，或点击「更多...」选择其他服务商，再点「使用此服务商」。云端服务商的「测试连接」会合成并播放“你好”，可能产生费用。清空密钥后点「保存密钥」并确认才会删除。在 macOS「隐私与安全性 → 辅助功能」允许 VoiceText。选中文字后按 ⌥R，朗读时再次按下可暂停或继续，按 ⌥⇧R 终止。终止快捷键仅在朗读和暂停期间生效，空闲时可供其他应用使用。也可以使用悬浮条上的按钮，进度按已播放的文字占比估算。在「设置 → 朗读 → 快捷键」可修改两组朗读快捷键或恢复默认值。支持单按左右 ⌘、⌥、⌃、Fn 或 F1–F20，也可以使用包含 ⌘、⌥ 或 ⌃ 的组合键。请避开听写键与系统已占用的快捷键。

默认本地构建使用临时签名。重新构建并安装后，macOS 可能要求重新授予辅助功能权限。需要在更新间沿用授权时，请用同一个 Developer ID Application 签名身份通过 `Scripts/package.sh` 签署每个版本，再安装签署后的应用。首次换用证书签名时可能需要重新授权一次。

- 阿里云百炼使用 `qwen-audio-3.1-tts-flash`。点击卡片配置北京地域业务空间 ID 和朗读专用 API Key。升级时若此前已启用朗读，将一次性复制听写的百炼配置，之后分别保存。删除朗读密钥不会回退使用听写密钥。
- 选中百炼后，「声音设置」提供 46 个[支持中文的系统音色](https://help.aliyun.com/zh/model-studio/qwen-audio-tts-voice-list)，可调语速、音调、音量和朗读风格。4 个多语种音色还可指定方言。修改自动保存，下次开始朗读时生效。点击「试听」会按当前设置合成中文、中英混读或自定义短句（最多 60 字），会产生百炼用量。切换音色本身不发起请求。
- 火山引擎使用 [豆包语音合成 3.0](https://docs.volcengine.com/docs/doubao-voice/seed-tts-3-0-http-streaming?lang=zh)，请在卡片中保存有对应权限的 API Key。
- 腾讯云使用[超自然大模型 2.0](https://cloud.tencent.com/document/product/1073/92668)。开通实时语音合成后，在朗读卡片中填写 AppID、SecretId 并保存 SecretKey，与听写配置分开。可选 30 个音色，默认云晓芙。语速和音量均以 0 为正常值，可调整断句方式。云晓芙、云小团和云大围还可开启 LaTeX 公式朗读。试听支持中文、中英混读和最多 60 字的自定义文本，按实际合成用量计费。
- 「macOS 系统」仅列出可供选择和试听的中文声音，默认优先使用优质普通话，无需 API Key。
- 云端朗读按自然语句分段，首段最多 60 字，后续每段最多 120 字。上一段接收完且待播放音频不超过 4 秒时才请求下一段。暂停保留本地进度，只接收已提交段落的剩余音频。终止会取消请求并释放缓存，已提交部分仍可能计费。不保存朗读历史或音频。

辅助功能无法直接读取文字时，若明确选区为空，则跳过朗读。若应用不提供选区范围，会尝试通过 ⌘C 取词，仅在剪贴板更新且文字与原文不同时朗读。朗读取词和全局语音粘贴仅在剪贴板为空或只有单项支持的文本格式、备份合计不超过 1 MiB 时执行。图片、文件、多项或未知格式会跳过兜底。复制后仅读取单项纯文本，超过 1 MiB 时跳过朗读并尝试恢复原内容。直接读取选区不受此限制。若系统询问，请允许访问剪贴板。复制的内容可能被剪贴板历史工具记录，朗读触发期间请勿同时复制其他内容。

## 输入方案

VoiceText 使用 Swift、InputMethodKit 和 AppKit 开发。

中文词库选用白霜的 `8105`、`base`、`ext` 和 `others`，整句候选使用随包提供的 `zh-moqi` 模型。中文模式下可直接选择 `melt_eng` 提供的英文单词。中文和英文候选的初始权重分别为 1.2 和 0.7。降权名单中的英文候选排得过靠前时会按白霜规则后移。

## 数据与隐私

- **音频与文本**：音频发送至用户配置的 ASR 服务。使用云端朗读时，选区或试听文本会发送至选定的合成服务，腾讯云通过加密 WebSocket 的请求地址传递文本。启用文本整理时，识别文本也会发送至配置的文本服务。应用启动时会清理旧版留下的临时录音文件。
- **密钥**：保存在 `~/Library/Application Support/VoiceText/Credentials/credentials.json`，目录权限为 0700、文件权限为 0600；不使用钥匙串加密。请勿将密钥提交到仓库。
- **词典和历史**：分别保存在 `~/Library/Application Support/VoiceText/Rime` 和 `~/Library/Application Support/VoiceText/history.sqlite`。历史长期保留，直到用户手动删除。
- **权限**：听写需要麦克风权限；选区朗读和全局语音输入需要辅助功能权限。应用不申请屏幕录制或输入监控权限，不记录键盘输入正文、API 请求正文或鉴权头。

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
