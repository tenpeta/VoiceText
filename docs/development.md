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

### 语音连接内存回归

在出现问题的 macOS 上，独立程序即使调用了 `cancel` 和 `invalidateAndCancel`，CFNetwork 仍会持有已结束的 WebSocket 任务。复用 URLSession 也未消除这种现象。语音识别和使用 WebSocket 的云朗读现在每条连接启动一个短时 `--speech-socket` 子进程，沿用系统代理、TLS 和禁止重定向的配置。请求头、音频和结果仅经继承的本地 socket 传递。连接结束或父进程退出后，子进程随通道关闭而退出。录音期间会多一个进程，比较常驻内存时请在结束后采样。

以下测试只连接本机回显服务，不调用麦克风或云端 API。分别运行 500 次连接，比较同一轮内第 25、100、250、500 次的主进程内存趋势。回显服务独立运行，测试进程不包含输入法 UI、Rime 或音频引擎。新版还检查 ping、文本、二进制回显、取消等待中的接收和连接失败。两组耗时不能直接当作启动延迟。

```sh
mkdir -p build
swiftc -O Sources/Core/SpeechSocket.swift Sources/Core/NetworkSession.swift Scripts/SocketSmoke.swift -o build/socket-smoke
build/socket-smoke --baseline
build/socket-smoke
build/socket-smoke --extended
```

`--extended` 将当前实现的本地回显测试延长到 3000 次。重点比较预热后每 500 次连接结束时的占用。上面的 `--baseline` 直接在主进程中连接，不能代替旧版子进程的对照。

本机在相同回显负载下测得以下主进程 `phys_footprint`（MiB）。每行都是独立启动的一轮。

| 启动方式 | 500 次 | 1000 次 | 1500 次 | 2000 次 | 2500 次 | 3000 次 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Foundation Process（旧版） | 3.72 | 3.94 | 4.09 | 4.23 | 4.41 | 4.48 |
| Foundation Process（复测） | 3.70 | 3.91 | 4.05 | 4.19 | 4.34 | 4.50 |
| posix_spawn + waitpid | 3.36 | 3.45 | 3.48 | 3.55 | 3.55 | 3.55 |

两种方式都为每条连接启动短时子进程。新版只将本地通道映射到子进程标准输入，由后台读线程在通道关闭后回收子进程。数据表明启动和回收方式影响了连接层的长期占用，无法据此判断具体的 Foundation 对象是否泄漏。

语音输入取得最终结果后即关闭识别连接，后续润色不再占用该子进程。系统朗读只使用系统合成器，云朗读按供应商创建所需的连接。两项功能关闭时都不应因后台待机启动语音子进程。

整体验收时固定输入法主进程 PID，先预热，再分组重复普通输入、录音、朗读、暂停与取消。每组结束后等子进程退出并静置相同时间再运行 `swift Scripts/measure.swift`。同时核对录音首字、实时预览、朗读首音、暂停恢复和设置开关。若实际使用继续增长，按组对比 Instruments 的存活分配和 VM 区域。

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
