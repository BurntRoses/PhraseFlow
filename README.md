<img src="docs/icon.png" width="72" height="72" alt="如流的声波图标">

# 如流 · PhraseFlow

Mac 上的本地中英文听写。点一下要写字的输入框，短按**右 ⌘** 开始听写，再按一次就输入。想先看一眼，按住说话，松开后改字，再短按确认。两种按法都能单独设置。

[下载与版本说明](https://github.com/BurntRoses/PhraseFlow/releases) · [English](#english)

> **首次打开：** 如流 1.1.4 候选版尚未经过 Apple 公证。即使弹窗有「移到废纸篓」按钮，也要看提示正文：
> - **无法验证开发者，或无法检查是否包含恶意软件**：如果你信任本项目，且确认下载的是发布页提供的原文件，可在尝试打开后前往「系统设置 → 隐私与安全性」，为「如流」点「仍要打开」。
> - **已损坏、将损坏你的电脑，或检测到恶意软件**：请停止安装，不要强行打开。[查看 Apple 对各类提示的说明](https://support.apple.com/zh-cn/102445)

<img src="docs/frost.png" width="570" alt="如流听写悬浮窗，当前行清晰显示，上一行稍淡">

## 听写与改词

- **原位输入**：听写和审阅时，浮窗的箭头标出接收文字的应用。在微信里只写入聊天草稿，不会发送消息。点浮窗改字仍保留原输入框。能确认还是同一输入框时，听写跟随新的光标位置；换到另一个输入框时，定稿留在如流。
- **快捷审阅**：在「设置 → 听写」分别选短按或按住结束时直接输入，还是先审阅。待审阅时，短按听写键确认；点浮窗右上角的 × 放弃本段，不写入、不留记录。已经输入的文字不会因为收起浮窗而撤回。
- **逐字母听写**：说 `G P T`、`P D F`，定稿写作 `GPT`、`PDF`。`Chat G P T` 写作 `ChatGPT`，普通英文句子保留词间空格。
- **同音纠偏**：结合本句用词、相邻分句和词库核对写法。证据一致时直接用在首次定稿；读音有歧义时保留候选。
- **长段听写**：悬浮窗正文最多两行。上翻时保持阅读位置，回到底部再跟随新字。停顿只影响标点，换话题或明确列举时才分段。
- **原声复听**：对某个词不满意？保留录音后点「增强识别」，再听一遍原声。点候选词直接替换。不要的写法，把鼠标移到那个词上，点它右边的 ×。有几处要改，可以多选后一起替换。浮窗已收起时，可从菜单栏打开上次听写。
- **整理与词库**：四档整理从保留原话到分点行文。手动添加的姓名参与首次定稿，无需再填同音错字。保存修改或选定候选后，确认的词会进入个人词库；同一段反复改不累加次数。近期常用的排在前面，同音且难以区分时，在悬浮窗点选。
- **文字与录音**：各自选择是否保存、保留多少条。长录音分节写入，历史里仍是一段，可编辑或回听。点历史正文就能修改，红色划去原字，绿色标出新字；保存才记住更正。

| 第一次听写 | 编辑历史记录 |
| :---: | :---: |
| <img src="docs/first-dictation.png" alt="第一次听写：首页显示右 Command 和在此试说按钮"> | <img src="docs/history-review.png" alt="历史记录中同时显示可编辑正文、红删绿增对照和保存按钮"> |

<details><summary>查看最近定稿与单次听写的删改对照</summary>

<img src="docs/dictation.png" width="780" alt="听写首页：上方为快捷键和声波，下方是最近定稿和候选词">

<img src="docs/review.png" width="780" alt="编辑定稿时，删改对照紧跟在正文下方">

</details>

## 悬浮窗

拖动顶部横条，松开就记住位置。普通桌面避开菜单栏和程序坞；全屏时保持在应用上方，可贴近屏幕上下边缘，避开摄像头。默认青瓷磨砂，可在「设置 → 悬浮窗」调整宽度、通透度和动效。

有其他写法时，点「查看建议」挑词，或点「完成」保留原文。首次引导和「设置 → 听写」均可改为直接收起。有把握核对原文时，改词会同步回原输入框；显示「仅改定稿」时，只改如流里的文字。也可将对应按法设为「先审阅」，选好再输入。

在浮窗点文字即可改稿。选拼音候选时，只会改动草稿；选词后，再短按听写键确认。

<img src="docs/panel-edit.png" width="504" alt="全屏应用上方的编辑浮窗：系统拼音候选条位于光标旁，尚未确认输入">

| 候选建议 | 移到某个候选词上 |
| :---: | :---: |
| <img src="docs/suggestions-rest.png" width="472" alt="候选写法旁平时不显示移除按钮"> | <img src="docs/suggestions.png" width="472" alt="鼠标移到候选词后，右侧显示小叉"> |

| 磨砂（默认） | 液态玻璃（macOS 26+） | 不透明 |
| :---: | :---: | :---: |
| <img src="docs/frost.png" alt="磨砂悬浮窗"> | <img src="docs/glass.png" alt="液态玻璃悬浮窗"> | <img src="docs/solid.png" alt="不透明悬浮窗"> |

<details><summary>查看外观设置</summary>

<img src="docs/appearance.png" width="780" alt="外观设置：选择配色、着色、材质和通透度">

</details>

## 安装与模型

1. 打开下载的 **DMG 安装镜像**，双击镜像里唯一的「如流」，点 **安装并打开**。安装完成会自动进入首次引导，无需再去访达找。支持 macOS 14 及以上，兼容 Apple 芯片和 Intel。
2. 在引导中按需开启麦克风、辅助功能和输入监控。选好听写键的用法后，可以在练习对话里试一次输入、改字或放弃。练习不录音，也不写进其他应用。随后选择是否保存文字与录音，点「进入听写」。首页显示当前可用的快捷键，也可以点「在此试说」。还没允许输入监控时，可用 **Control + Shift + 空格** 听写。
3. 周围较吵时，可以在录音期间点按菜单栏的麦克风图标，在支持的设备上选择「麦克风模式 → 语音突显」。
4. 安装包只含「均衡听写」，首次使用不用下载。需要更快出字、更长听写窗口或更大模型时，在「设置 → 模型」点「下载」，装好后点「使用」。听写和复听均可离线进行。

| 初次引导 | 模型设置 |
| :---: | :---: |
| <img src="docs/welcome.png" alt="欢迎使用如流本地语音输入，下一步设置权限"> | <img src="docs/models.png" alt="均衡听写使用中，其余四款模型可按需下载"> |

| 两种按法，分别设置 | 在练习对话里试用 |
| :---: | :---: |
| <img src="docs/welcome-gestures.png" alt="为按住和短按分别选择直接输入或先审阅"> | <img src="docs/welcome-practice.png" alt="练习浮窗显示输入去向、确认和放弃，下方是对话输入框"> |

<details><summary>查看权限和记录偏好</summary>

| 听写权限 | 记录与偏好 |
| :---: | :---: |
| <img src="docs/welcome-permissions.png" alt="听写权限页，可逐项允许麦克风、辅助功能和输入监控"> | <img src="docs/welcome-preferences.png" alt="记录与偏好页，可分别设置文字、录音、改词记忆和连续听写"> |

</details>

开启权限后，如果 macOS 提示「退出并重新打开」，直接点它。如流会回到刚才的权限页，重新检查。若选了「稍后」，返回如流后仍未生效，也可在该页点「退出并重新打开」。不用重装，记录和词库会保留。

也可以用终端安装。源码目录里已有匹配的 `PhraseFlow.dmg` 时会直接使用，无需下载。首次安装后自动打开；已安装时只打开原应用：

```sh
git clone --depth 1 https://github.com/BurntRoses/PhraseFlow.git PhraseFlow
bash PhraseFlow/install.sh
```

更新时打开「设置 → 更新」查看下载大小、说明和进度。1.1.1 及更早版本需要先下载一次完整包；从 1.1.2 起，后续更新有匹配的增量包时只下载差异。同一页可以卸载，选择保留或删除本机资料。手动从旧版「语音输入」升级时，只替换「应用程序」里的旧应用即可保留资料。

<details><summary>更新后补开权限</summary>

<img src="docs/update-permissions.png" width="580" alt="更新说明后打开权限与记录；已允许的项目会显示已允许。">

</details>

## 和其他听写方式有什么不同？

| 如果你更在意… | 可以怎样选 |
| --- | --- |
| 不安装软件，光标在哪就在哪说 | [macOS 听写](https://support.apple.com/zh-cn/guide/mac-help/mh40584/mac)直接使用系统输入；中文是否在本机处理，可在「键盘」设置里查看。 |
| 在本机模型和云端模型之间切换 | [Superwhisper](https://superwhisper.com/models)提供两种选择。如流只做本机中英文听写，不提供云端模型。 |
| 断网后继续处理一段录音 | [Wispr Flow 的重试流程](https://docs.wisprflow.ai/articles/2503460374)可在恢复连接后重试。如流的复听直接读本机录音，能只换听错的词，保留句子其他部分。 |
| 经常口述姓名、术语或古诗文 | 如流先看这句话和个人词库；有把握的写法直接进定稿，拿不准的留给你点选。词库和录音不跨设备同步。 |

## English

**PhraseFlow is offline Chinese and English dictation for Mac.** Click a text field. Tap **Right Command** to start and tap again to insert. To review first, hold the key while speaking, release it, then tap to confirm. Both gestures are configurable. In WeChat, PhraseFlow writes a draft; it never sends the message.

[Download for Mac](https://github.com/BurntRoses/PhraseFlow/releases). Choose **Shengru.dmg**, open the disk image, double-click **如流**, then choose **安装并打开** (Install and Open).

> **First launch:** The 1.1.4 pre-release is not notarized by Apple. Read the alert itself, even if it offers **Move to Trash**:
> - **Unverified developer, or Apple cannot check for malware:** If you trust this project and have the unmodified file from its release page, go to **System Settings → Privacy & Security** after the first attempt and choose **Open Anyway** for **如流**.
> - **App is damaged, will damage your computer, or malware was detected:** Stop. Do not open the app. [Apple’s guide to these alerts](https://support.apple.com/en-us/102445)

The first-run guide includes a practice conversation. Use the actual shortcut or an on-screen button, edit a draft, then insert it into the practice field or discard it with **×**. The exercise uses no microphone and saves nothing. During real dictation, an arrow shows which app will receive your words. Spell out **G P T** or **P D F** to get **GPT** or **PDF** in the first transcript. Ordinary English words keep their spaces.

The floating transcript shows two lines at a time and stays above full-screen apps. Drag it to the top or bottom edge. Moving the caret within a field PhraseFlow can identify keeps dictation in that field. Clicking the panel does not redirect the text.

When alternate spellings are available, open the suggestions or choose Done to keep the original. Click a word to use it; hover over one and click its **×** to dismiss just that suggestion. You can also apply several changes at once. Verified edits update the original passage; otherwise only the local draft changes. Choose automatic dismissal in onboarding or Settings if you prefer.

Click a past transcript to edit it. Removed text appears in red and new text in green, just as it does in a fresh transcript. Choose Save to keep the changes, or Cancel to leave the record and your vocabulary untouched.

One balanced model is bundled; four others are optional downloads. Replay saved audio to check a word, or add names and terms to your personal vocabulary. Dictation, recordings and vocabulary stay on your Mac.

Requires macOS 14 or later on Apple silicon or Intel. The interface is in Simplified Chinese. Both the disk image and terminal installer open the first-run guide after installation. Versions through 1.1.1 need one full download to update; from 1.1.2, smaller patches can be used when available. If macOS asks you to **Quit & Reopen** after a permission change, choose it to return to the same permission screen. If you chose **Later** and the permission has not taken effect, reopen PhraseFlow from that screen. Your drafts in review, history and vocabulary are not cleared by reauthorization.

[构建脚本 / Build script](源码/构建.command) · [第三方许可 / Notices](源码/Resources/Licenses)
