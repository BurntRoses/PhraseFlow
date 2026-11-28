<img src="docs/icon.png" width="72" height="72" alt="如流的声波图标">

# 如流 · PhraseFlow

Mac 上的本地中英文听写。把光标放进输入框，按住**右 ⌘** 说话，松开完成听写。要连续说一段，短按开始，再按结束。不用打开主窗口。

[下载 PhraseFlow.dmg](https://github.com/BurntRoses/shengru/releases/download/v1.0.0-build.27/PhraseFlow.dmg) · [版本说明](https://github.com/BurntRoses/shengru/releases/tag/v1.0.0-build.27) · [English](#english)

<img src="docs/frost.png" width="570" alt="如流听写悬浮窗，当前行清晰显示，上一行稍淡">

## 听写与改词

- **原位输入**：光标留在聊天草稿里，按住右 ⌘ 说话。如流把定稿交给原输入框，不按发送键。原应用没有回执时，只显示「已交给原应用」，不再粘贴第二次。中途切换窗口，文字留在如流里。
- **同音纠偏**：结合本句用词、相邻分句和词库核对写法。证据一致时直接用在首次定稿；读音有歧义时保留候选。
- **长段听写**：悬浮窗正文最多两行。上翻时保持阅读位置，回到底部再跟随新字。停顿只影响标点，换话题或明确列举时才分段。
- **原声复听**：对某个词不满意？保留录音后点「增强识别」，再听一遍原声。点一个候选就换一处；有几处要改，点「多选」，选好后一起替换，也可以一次撤销。浮窗已收起时，可从菜单栏打开上次听写。
- **整理与词库**：四档整理从保留原话到分点行文。手动添加的姓名参与首次定稿，无需再填同音错字。保存修改或选定候选后，确认的词会进入个人词库；同一段反复改不累加次数。近期常用的排在前面，同音且难以区分时，在悬浮窗点选。
- **文字与录音**：各自选择是否保存、保留多少条。长录音分节写入，历史里仍是一段，可编辑或回听。

<details><summary>查看定稿与删改对照</summary>

<img src="docs/review.png" width="780" alt="长文定稿：正文和删改对照分区显示，保存按钮固定在右上角">

</details>

## 悬浮窗

默认青瓷磨砂。拖动顶部横条可改变位置，松开即记住。普通桌面避开程序坞，全屏时可贴近底边。「设置 → 悬浮窗」可调整宽度、通透度、动效和停留时间，或还原位置。没有修改建议时，输入后直接收起。有建议时，浮窗一直保留：点写法改词，点铅笔修改或追加文字，点「完成」收起。开始下一段听写也可以直接说。能核对原输入位置时，修改会同步到原处；原应用不提供回执时，面板会标明「仅改定稿」，不会重复粘贴。也可在「设置 → 听写」开启「输入前审阅」，在浮窗选好写法后点「确认并输入」。

<img src="docs/suggestions.png" width="472" alt="听写浮窗：两行正文下方可直接改词，点完成后收起">

| 磨砂（默认） | 液态玻璃（macOS 26+） | 不透明 |
| :---: | :---: | :---: |
| <img src="docs/frost.png" alt="磨砂悬浮窗"> | <img src="docs/glass.png" alt="液态玻璃悬浮窗"> | <img src="docs/solid.png" alt="不透明悬浮窗"> |

<details><summary>查看外观设置</summary>

<img src="docs/appearance.png" width="780" alt="外观设置：选择配色、着色、材质和通透度">

</details>

## 安装与模型

1. 打开 **PhraseFlow.dmg**，双击镜像里唯一的「如流」，点 **安装并打开**。安装完成会自动进入首次引导，无需再去访达找。支持 macOS 14 及以上，兼容 Apple 芯片和 Intel。
2. 在首次引导中设置麦克风、辅助功能、输入监控，选择是否保存文字和录音。还没允许输入监控时，可用 **Control + Shift + 空格** 听写。
3. 周围较吵时，可以在录音期间点按菜单栏的麦克风图标，在支持的设备上选择「麦克风模式 → 语音突显」。
4. 安装包只含「均衡听写」，首次使用不用下载。需要更快出字、更长听写窗口或更大模型时，在「设置 → 模型」点「下载」，装好后点「使用」。听写和复听均可离线进行。

| 初次引导 | 模型设置 |
| :---: | :---: |
| <img src="docs/welcome.png" alt="欢迎使用如流本地语音输入，下一步设置权限"> | <img src="docs/models.png" alt="均衡听写使用中，其余四款模型可按需下载"> |

**当前下载：1.0.0 候选版，尚未获 Apple 公证。** 首次打开可能出现系统提示，更新后可能需要重新授权。见 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)。

也可以用终端安装，完成后会自动打开。已经安装时，只打开已有的如流：

```sh
git clone --depth 1 --branch v1.0.0-build.27 https://github.com/BurntRoses/shengru.git PhraseFlow
bash PhraseFlow/install.sh
```

更新时打开「设置 → 更新」查看大小、说明和进度。同一页可以卸载，选择保留或删除本机资料。手动从旧版「语音输入」升级时，只替换「应用程序」里的旧应用即可保留资料。

## 和其他听写方式有什么不同？

| 如果你更在意… | 可以怎样选 |
| --- | --- |
| 不安装软件，光标在哪就在哪说 | [macOS 听写](https://support.apple.com/zh-cn/guide/mac-help/mh40584/mac)直接使用系统输入；中文是否在本机处理，可在「键盘」设置里查看。 |
| 在本机模型和云端模型之间切换 | [Superwhisper](https://superwhisper.com/models)提供两种选择。如流只做本机中英文听写，不提供云端模型。 |
| 断网后继续处理一段录音 | [Wispr Flow 的重试流程](https://docs.wisprflow.ai/articles/2503460374)可在恢复连接后重试。如流的复听直接读本机录音，能只换听错的词，保留句子其他部分。 |
| 经常口述姓名、术语或古诗文 | 如流先看这句话和个人词库；有把握的写法直接进定稿，拿不准的留给你点选。词库和录音不跨设备同步。 |

## English

**PhraseFlow is offline Chinese and English dictation for Mac.** Hold **Right Command** to dictate; releasing it inserts the text into the focused input field. Messages are never sent automatically. For a longer passage, tap once to start and again to finish. The menu bar and floating transcript work without the main window.

Long passages use a two-line panel; scroll up to read without losing your place. A pause alone does not start a new paragraph. Edit a finished passage from the menu bar or history. The first transcript uses local sentence context to resolve well-supported homophones. Replay the audio to check uncertain words, then click one spelling or select several changes and apply them together. When there are suggestions, the panel stays open until you choose Done or start the next dictation. Click a spelling to replace it, or use the pencil to edit and append text. Changes sync back only when the original passage can be verified; otherwise they stay in PhraseFlow without a second paste. Manually added names inform the first transcript. Confirmed edits enter your local vocabulary, and frequently used words rise to the top. The frosted panel remembers its position and can sit near the bottom edge in full screen. One balanced model is bundled; four others are optional downloads. Dictation, recordings and personal vocabulary stay on your Mac.

[Download PhraseFlow 1.0.0](https://github.com/BurntRoses/shengru/releases/download/v1.0.0-build.27/PhraseFlow.dmg). Open the disk image, double-click **如流**, then choose **安装并打开** (Install and Open). The installed app opens the first-run guide. The terminal installer also opens the app when it finishes. For macOS 14+ on Apple silicon and Intel; interface in Simplified Chinese. **This pre-release is not Apple-notarized.** See [Apple’s first-launch guidance](https://support.apple.com/en-us/102445).

[构建脚本 / Build script](源码/构建.command) · [第三方许可 / Notices](源码/Resources/Licenses)
