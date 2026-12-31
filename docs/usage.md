# VoiceText 使用指南

[安装与快捷键](../README.md) · [开发与发布](development.md)

## 语音听写

听写需要选中 VoiceText，中英文模式均可使用。切换到其他输入法后，选区朗读仍可使用。

在「设置 → 语音」选择服务商。开通服务时，请确认凭据有权调用对应模型。

| 服务商 | 模型 | 配置 |
| --- | --- | --- |
| 火山引擎 | 豆包流式语音识别2.0 | 填写 API Key，使用小时版，按语音时长计费 |
| 阿里云百炼 | `qwen-audio-4-asr-streaming` | 华北2（北京）的业务空间 ID 和 API Key |
| 腾讯云 | `Hy-ASR` | 开通语音识别服务，填写 AppID、SecretId 和 SecretKey |
| 科大讯飞 | `Spark-ASR-2.0` | 开通语音听写大模型（中英）V2.0，填写 AppID、APISecret 和 APIKey |
| 百度智能云 | `qianfan-asr-v1` | 开通千帆实时语音识别大模型，填写千帆 API Key |
| Soniox | `stt-rt-v6` | 填写 Soniox API Key |

在「设置 → 语音 → 热词」添加人名或专业术语，可提高识别准确率。支持的热词会随听写请求发送。腾讯混元会忽略含空格的词条，百度智能云暂不支持热词。

千问开启「文本润色」后可选模型默认、等级 1～4 或自定义指令。自定义指令留空时使用内置的轻度整理指令。断句静音阈值固定为 1.2 秒。单独开启「文本整理」还会把整段识别结果发给配置的整理模型。

讯飞的流式预览需要动态修正权限。如果能正常听写但看不到实时文字，请检查该权限和「流式预览」开关。

## 云端朗读

使用 macOS 系统声音无需密钥。使用云端服务时，请在「设置 → 朗读」单独配置凭据。

| 服务商 | 需开通的服务 | 所需凭据 |
| --- | --- | --- |
| 火山引擎 | [豆包语音合成 3.0](https://docs.volcengine.com/docs/doubao-voice/seed-tts-3-0-http-streaming?lang=zh) | API Key |
| 阿里云百炼 | `qwen-audio-4-tts` | 北京地域业务空间 ID、API Key |
| 腾讯云 | [实时语音合成](https://cloud.tencent.com/document/product/1073/92668) | AppID、SecretId、SecretKey |

云端朗读会把选中文字发送给服务商。测试连接、试听和已提交的朗读内容都可能计费。

## 权限与常见问题

- **无法录音** — 在「系统设置 → 隐私与安全性 → 麦克风」中允许 VoiceText。
- **选区朗读无响应** — 检查「隐私与安全性 → 辅助功能」中的授权。重新构建安装后可能需要再次授权。
- **文字没有自动填入** — 从浮窗复制结果。部分应用需要借助剪贴板填入或读取选区，剪贴板历史工具可能记录这些文字。

## 更新与卸载

更新时，在仓库根目录重新构建，再运行 `bash Scripts/install.sh`。脚本会备份旧应用，保留词典和历史。

卸载时，切换到 ABC，退出 VoiceText，从系统设置移除输入源，再将 `~/Library/Input Methods/VoiceText.app` 移到废纸篓。

## 数据与隐私

卸载不会删除 `~/Library/Application Support/VoiceText/` 下的本地数据。

- `Credentials/credentials.json` 保存服务密钥，未使用钥匙串加密。请勿分享此文件。
- `Rime/` 保存用户词典。
- `history.sqlite` 保存原始转写和整理后的文本，直到手动删除。
