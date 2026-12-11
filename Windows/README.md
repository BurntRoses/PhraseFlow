# 如流 · PhraseFlow for Windows

Windows 11 x64 离线中英文听写。自带识别模型，无需账号；语音、词库和历史留在本机。

[**下载 Windows 便携版（ZIP）**](https://github.com/BurntRoses/PhraseFlow/releases/download/windows-v1.2.3/PhraseFlow-Windows-x64-portable.zip) · [SHA-256 校验清单](https://github.com/BurntRoses/PhraseFlow/releases/download/windows-v1.2.3/SHA256SUMS) · [1.2.3 版本说明](https://github.com/BurntRoses/PhraseFlow/releases/tag/windows-v1.2.3)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/studio-dark.png">
  <img src="docs/studio-light.png" width="720" alt="如流 Windows 听写台：全局快捷键、在此试说和最近定稿">
</picture>

## 启动与使用

1. 将 ZIP 完整解压到有写入权限的文件夹，双击 `PhraseFlow.exe`。不要在压缩包内启动，也不要只复制 EXE。
2. 首次打开可分别选择保留文字、录音。想不出声地体验，点「听写 → 最近定稿」右上角的 **导入录音**，选择 16 kHz、单声道、16 位 PCM WAV。导入不开麦、不播放。
3. 在输入框中，默认 **Ctrl + Shift + F8** 短按开始、再次短按结束；按住说话，松开进入审阅。「设置 → 听写」可更改快捷键和短按／长按行为。听写台左下是「在此试说」，右下是整理方式。
4. 预览悬浮窗不会抢焦点。拖动顶边的小把手可以定位，双击复位。点击正文或铅笔进入编辑，**Ctrl + Z** 撤销。确认后保存定稿，并在能核对原文时替换输入框里的文字。成功后悬浮窗自动收起。
5. 在历史页修改原条目：左下是复制和 **···**（撤销、整理方式、增强识别）；右下是取消和保存。有改动才出现对照按钮。主窗口编辑框 **Ctrl + Enter** 或 **Ctrl + S** 保存，单独 Enter 换行；悬浮窗使用同样的确认快捷键。
6. 关闭主窗口会收进托盘；右击托盘图标选「退出」。应用不改系统音量、不自动播放录音；只有主动点历史中的播放按钮才会回放。

[macOS／Windows 历史页实图对照](docs/历史界面对照.png) · [验证记录](docs/验证记录.md) · [迁移矩阵](docs/迁移矩阵.md) · [界面规范](docs/界面规范.md)

## 数据与写入边界

- 默认数据目录是 `%LOCALAPPDATA%\PhraseFlow`：`settings.json` 保存设置，`library.json` 保存历史索引、词条和学习记录；`Audio/` 是已确认的分节，`Spool/` 是暂存，`Models/` 是选装模型。未确认的录音不进入历史。数据使用当前账户目录，**不是应用层加密存储**。
- 「设置 → 权限与记录」分别控制今后保存的文字与录音、数量上限和学习开关；已有记录可在历史中按文字或录音分别删除。隐私开关不等于清除既有记录。
- 在可核验的原生 Edit 控件按光标／选区写入。UI Automation 可写入可核验的空白纯文本控件，也可替换如流上次写入的完整原文。焦点、选区或原文变化时保留定稿供复制。不自动粘贴，不模拟 Enter，不提权。
- 「设置 → 模型」提供均衡、快速、长句、全精度中英及普通话大模型。选装模型可以下载，也可从相应模型「下载」右侧的下拉菜单选「从本地安装…」，选择[清单](assets/models.json)对应的**原始 `.tar.bz2`**。两种安装方式均校验整包和各模型文件；安装后点「使用」。

## 从源码构建

已实测组合：Windows 11 x64；.NET SDK 11.0.100、`Microsoft.WindowsAppSDK.WinUI` 2.7.0、`NAudio.Wasapi` 2.3.0、Swift for Windows 6.4.3、Visual Studio C++ x64 构建工具及 Windows SDK。Python 3.11+ 用于生成共享源码、校验和打包。版本固定在 `global.json`、两个 NuGet 锁文件和模型清单；[微软稳定频道](https://learn.microsoft.com/windows/apps/windows-app-sdk/downloads)与 [.NET 支持表](https://dotnet.microsoft.com/platform/support/policy/dotnet-core)供升级时核对。

从完整的仓库检出目录开始，依次在 PowerShell 执行：

```powershell
cd Windows
python -X utf8 tools/prepare_assets.py --examples
python -X utf8 tools/build_core.py
dotnet restore App/PhraseFlow.csproj --locked-mode -r win-x64 -p:Platform=x64 -p:SelfContained=true
dotnet publish App/PhraseFlow.csproj -c Release -p:Platform=x64 -r win-x64 --self-contained true --no-restore -p:DebugType=None -p:DebugSymbols=false -o artifacts/portable
python -X utf8 tools/package.py
python -X utf8 tools/verify_ui.py --zip artifacts/dist/PhraseFlow-Windows-x64-portable.zip
```

构建时需要 NuGet 包及上游识别资源；已有经校验的归档可用 `--cache <目录>`。`build_core.py` 只在 `artifacts/` 生成适配后的 Swift/C 文件和本地 DLL，不重写 `源码/`。发行 ZIP 和校验清单生成在 `artifacts/dist/`。`artifacts/` 不进 Git。需要给发行方签名的 MSIX 时，运行 `python -X utf8 tools/package.py --msix`；本次公开下载只提供便携版和它的校验清单。

[识别模型、运行引擎与语料许可](../源码/Resources/Licenses/) · [Swift 与 NAudio 许可](assets/Licenses/)。发行包的 `Licenses/` 也包含所用 NuGet 组件的声明。
