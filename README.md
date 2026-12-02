# CueSpool

![CueSpool 磁带与声波图标](Resources/Icon/icon-128.png)

CueSpool 是一款磁带机外观的 macOS 配乐工具。输入一句话，或在本机分析一段视频，即可生成背景音乐。可以试听两个版本、独立重做音乐或配图，并保存 WAV 和 PNG。

## 安装

需要 Apple Silicon Mac、macOS 14 或更新版本，以及 Xcode 命令行工具（`xcode-select --install`）。

```sh
bash Tools/build-final.sh
```

脚本会签名并输出 `CueSpool.app` 的本机路径。若目标已有同名应用，可用 `CUESPOOL_BUILD_DIR` 指定新的输出目录。要同时生成可传给朋友的 ZIP，使用 `bash Tools/build.sh`。从源码调试可使用 `bash Tools/run-dev.sh`。

## 生成与导出

1. 打开「设置 → 云端生成」，将自己的 [Stability API 密钥](https://platform.stability.ai/account/keys)保存到本机钥匙串。生成会消耗账户额度，可先查看 [服务费率](https://platform.stability.ai/pricing)。
2. 在「一句话」输入描述，按回车生成。点「生成」可按情绪、题材或场景选择风格，也可指定具体或抽象配图。「视频解析」支持拖入 MP4、MOV 或 M4V，再编辑提取的画面要素。
3. 生成时可取消等待。若某一项失败，界面显示原因并提供重试。已成功的音乐可以继续试听和保存，失败的配图可单独重试。
4. 从结果区点「保存」导出 WAV 或 PNG。点「重做」更新音乐、配图，或同时更新两者。进「配乐 → 专业调整」（⌘E）可编辑 BPM、时长、固定种子与视频混音，并管理预设。

「外观」可切换经典黑、透明和鼠尾草绿。使用「配乐 → 热门 BGM 追踪与查找」可保存热门音乐观察，并查找附许可信息的免费替代曲目。平台和字段说明见[热门追踪与免费查找](TRENDS.md)。

## 云端与本机

音乐由 Stable Audio 3.0 生成，配图使用 Stable Image Ultra。生成请求仅发送文字和相关参数，原视频和原声留在本机。生成失败时会保留已有结果。设置里可选择每项生成两个候选，增加等待和额度消耗。技术筛选会检查音轨时长、静音和削波，以及配图尺寸和 OCR 可见文字；风格、主体与审美仍适合试听和目视确认。

可选的 Claude 文案改写需要独立密钥和发送确认。生成媒体的使用条件以服务条款为准。免费查找结果使用曲目页面标出的许可。详见[风格及参数](MUSIC.md)、[Stability 服务条款](https://stability.ai/terms-of-use)。

## 开发与许可

界面使用 SwiftUI，试听和导出使用 AVFoundation。默认图标的可编辑源文件是 [signal.svg](Resources/Icon/signal.svg)，同目录有 PNG 和 ICO。用 `bash Tools/build-icon.sh /绝对路径/Cassette.icns` 重新导出 macOS 图标。

可在不配置密钥的情况下验证云端请求流程。测试使用合成响应，不访问供应商。

```sh
mkdir -p .build
xcrun swiftc -swift-version 5 -O -whole-module-optimization \
  $(find Sources -name '*.swift' ! -name App.swift) Tools/CloudProbe.swift -o .build/cloud-probe
.build/cloud-probe
```

项目代码与原创图标及机身素材使用 [MIT 许可证](LICENSE)。模型、API 服务和第三方曲目依各自条款使用。
