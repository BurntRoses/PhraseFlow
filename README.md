<img src="docs/icon.png" width="64" height="64" alt="如流图标">

# 如流 · PhraseFlow

Mac 上的离线中英文听写。点进输入框，用右 ⌘ 说话。可以说完直接输入，也可以先在悬浮窗改几个字，再写回原处。

**[下载 Mac 版 · 1.1.5（DMG）](https://github.com/BurntRoses/PhraseFlow/releases/download/v1.1.5/Shengru.dmg)**　·　[版本说明与校验值](https://github.com/BurntRoses/PhraseFlow/releases/tag/v1.1.5)　·　[English](#english)

适用于 macOS 14 及以上，支持 Apple 芯片和 Intel Mac。安装包内含「均衡听写」，第一次听写不用下载模型。

<img src="docs/frost.png" width="472" alt="两行听写悬浮窗：状态旁的箭头指向备忘录，同一行显示再按结束、计时、复制和停止">

## 用右 ⌘ 听写

| 想怎么写 | 默认按法 |
| --- | --- |
| 直接输入 | 短按右 ⌘ 开始，再短按一次结束，文字写入当前输入框。 |
| 先看再输入 | 按住右 ⌘ 说话，松开审阅。点文字可改，再短按右 ⌘ 确认；点 × 放弃这段。 |

不用打开主窗口。悬浮窗里的箭头指向接收文字的应用；在微信里写入的是草稿，不会替你发送。若没写进去，点「重选输入框」，回原窗口点一下输入框，再短按右 ⌘，不用重说。两种按法都可以在「设置 → 听写」更改。

## 改一个词，不必重说一句

想保留口吻，选「原样记录」；只想去掉卡顿和重复，选「轻度整理」。想删去套话，选「精简口语」；口述步骤时，可选「分点整理」。

- **同音词和专名**：如流参考上下文和个人词库校对写法；有歧义时，保留候选让你选。点一个候选就替换，也可以一次选几处。浮窗显示「仅改定稿」时，只改如流里的文字。逐个念的 `P D F` 会写作 `PDF`。
- **回听和审阅**：保存了录音，就能用「增强识别」重新听这一段。点历史正文也能改，红色划去原字，绿色标出新字，点「保存修改」才生效。
- **个人词库**：可以添加姓名、从 TXT 导入术语，也可以让如流记住你确认过的改词。内置词库分为生活与出行、科学与技术、人文与社会。屏蔽词只降低误判机会，不会从正文里删词。

<img src="docs/history-review.png" width="720" alt="历史审阅示例：把周四改成周五，正文下方显示红删绿增对照，右下角可以保存或取消">

## 安装与权限

1. 下载并打开 `Shengru.dmg`，双击「如流」，选「安装并打开」。如果已有旧版，选「更新并打开」，不必先卸载。
2. 跟随引导开启**麦克风**（录音）、**辅助功能**（写入其他应用）和**输入监控**（识别右 ⌘）。若 macOS 提示「退出并重新打开」，点它即可回到刚才的权限页。引导里有练习输入框，不录音，也不会往其他应用写字。
3. 如果系统开关已开，如流仍提示未允许，在「设置 → 权限与记录」点该项的「重新授权」。如流重新打开后只请求这一项，不改其他权限，也不删听写记录。
4. 文字、录音、词库都留在本机。文字和录音可以分别选择是否保存；更多模型在「设置 → 模型」按需下载，安装后同样离线使用。

**首次打开：** 1.1.5 是尚未经过 Apple 公证的候选版。若提示「无法验证开发者」，请先核对[发布页的校验值](https://github.com/BurntRoses/PhraseFlow/releases/tag/v1.1.5)，再按 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)操作。若提示文件已损坏或包含恶意软件，请停止安装。

<details>
<summary>查看权限与模型界面</summary>

**设置 → 权限与记录**

<img src="docs/update-permissions.png" width="720" alt="权限页示例：麦克风和辅助功能已允许；输入监控旁可以直接点重新授权">

**设置 → 模型**

<img src="docs/models.png" width="670" alt="本地识别模型列表：均衡听写使用中，其余四款分别标明下载大小">

</details>

<details>
<summary>命令行安装与后续更新</summary>

```sh
git clone --depth 1 https://github.com/BurntRoses/PhraseFlow.git
bash PhraseFlow/install.sh
```

已安装的用户直接打开「设置 → 更新」，可先看版本说明和下载大小。1.1.4 升到 1.1.5 支持增量下载。

</details>

## English

**PhraseFlow is offline Chinese and English dictation for Mac.** Click a text field, tap **Right Command**, speak, then tap again to insert. To review first, hold the key while speaking and release it to edit the floating draft. Tap once more to insert, or click **×** to discard. In a chat, PhraseFlow fills the draft without sending it.

Add names to your vocabulary, choose between alternate spellings, or recheck a passage against its saved audio. The built-in bilingual model works on first launch. Extra models are optional; recordings, transcripts and vocabulary stay on your Mac.

[Download 1.1.5 for Mac](https://github.com/BurntRoses/PhraseFlow/releases/download/v1.1.5/Shengru.dmg) · [Release notes and SHA-256](https://github.com/BurntRoses/PhraseFlow/releases/tag/v1.1.5). Open the DMG, double-click **如流**, then choose **安装并打开** (Install and Open). For an existing install, choose **更新并打开** (Update and Open). If a permission is enabled in macOS but not working, choose **重新授权** next to it in PhraseFlow settings. Requires macOS 14 or later on Apple silicon or Intel. The interface is in Simplified Chinese. This pre-release is not notarized by Apple; see [Apple’s guide to first-launch alerts](https://support.apple.com/en-us/102445).

[构建脚本 / Build script](源码/构建.command) · [第三方许可 / Third-party notices](源码/Resources/Licenses)
