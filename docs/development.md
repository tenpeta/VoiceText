# VoiceText 开发与发布

[返回首页](../README.md) · [使用指南](usage.md)

## 构建

按[安装说明](../README.md#安装)准备环境并运行 `bash Scripts/build.sh`。首次构建会下载依赖和词库，并校验 librime 发布包、模型和英文降权脚本的 SHA-256。

## 在 Xcode 中开发

直接打开已提交的 `VoiceText.xcodeproj`。首次在 Xcode 中构建前，先运行 `python3 Scripts/bootstrap.py` 和 `python3 Scripts/prepare_resources.py`。增加源文件后运行 `python3 Scripts/generate_project.py` 更新工程。

## 输入方案

VoiceText 使用 Swift、InputMethodKit 和 AppKit 开发。

中文词库选用白霜的 `8105`、`base`、`ext` 和 `others`，整句候选使用随包提供的 `zh-moqi` 模型。中文模式下可直接选择 `melt_eng` 提供的英文单词。

## 内存测量

设置窗口由独立进程 `VoiceText Settings` 运行。关闭窗口后，后台输入法 `VoiceText` 继续运行。

可用 `swift Scripts/measure.swift` 分别在打开设置前、打开后和关闭后采样。打开时有两个进程，关闭后应只剩原来的输入法 PID。比较时使用同一列的 `phys_footprint`，不要将它与 `resident` 相加。

## 测试与发布

```sh
bash Scripts/test.sh
```

测试包括 Swift 核心测试和真实 librime 的 1000 次会话测试，不需要 API Key，也不会修改系统输入源。自动测试通过不代表云端识别、目标应用焦点或日常使用兼容性已经完成验收。

### 签名与公证

本地构建使用临时签名。为减少更新后重新授权的情况，请使用同一 Developer ID Application 证书签名。公开分发前，检查第三方许可证，完成签名与公证，并在最终安装路径验证麦克风权限。

```sh
SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE='your-profile' bash Scripts/package.sh
```

打包脚本生成 `build/Distribution/VoiceText.zip`。未配置 Developer ID 签名和公证时，ZIP 仅供开发测试。

## 第三方依赖

项目使用 librime、librime-lua、librime-octagram、白霜和 `melt_eng` 等组件与资源。白霜全拼规则、英文降权脚本和 `zh-moqi` 模型固定于上游提交 `af22941`。构建脚本会下载对应的上游资源及许可证。各组件的来源、版本和许可证见[第三方组件与资源声明](../ThirdPartyNotices/README.md)。
