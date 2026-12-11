from __future__ import annotations

import io
import math
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path

import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent
WIDTH, HEIGHT, FPS, SECONDS = 1080, 1440, 30, 3
ICON = Image.open(ROOT / "docs/icon.png").convert("RGBA")
SONG = "/System/Library/Fonts/Supplemental/Songti.ttc"
SANS = "/System/Library/Fonts/Hiragino Sans GB.ttc"
LATIN = "/System/Library/Fonts/Supplemental/Baskerville.ttc"
FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
SOURCE_CROPS = {
    "live/01-capsule-edit.mp4": (40, 235, 1490, 720),
    "live/02-dictation-live.mp4": (28, 215, 1510, 735),
    "live/03-formatting-menu.mp4": (0, 700, 1190, 1430),
    "live/06-correction-memory.mp4": (40, 340, 1530, 1040),
    "live/07-personal-dictionary.mp4": (0, 720, 1330, 1510),
    "live/10-enhanced-recognition.mp4": (0, 720, 1510, 1510),
    "live/12-privacy-settings.mp4": (0, 720, 1510, 1510),
}


@dataclass(frozen=True)
class Scene:
    number: str
    name: str
    label: str
    title: tuple[str, str]
    subtitle: str
    screenshot: str
    background: str
    layout: str
    notes: tuple[str, ...]
    footnote: str


SCENES = (
    Scene("01", "如流概览", "PRODUCT OVERVIEW", ("开口说，文字就落在", "正在输入的位置"), "Mac 与 Windows · 中英文离线语音输入", "Windows/docs/studio-light.png", "green", "overview", ("按快捷键开始", "听写 · 整理 · 修改"), "语音识别与文字整理在本机完成"),
    Scene("02", "Windows 版", "WINDOWS RELEASE", ("如流 Windows 版", "现已上线"), "Windows 11 · x64 · 中英文离线听写", "Windows/docs/studio-dark.png", "blue", "windows", ("短按开始 / 结束", "Ctrl + Shift + F8"), "下载便携版 ZIP，解压后运行"),
    Scene("03", "快捷键听写", "VOICE TO TEXT", ("一个快捷键，", "听写不用来回切换"), "在当前输入框开始，让文字跟着你写", "live/02-dictation-live.mp4", "graphite", "dictation", ("开始听写", "确认后输入"), "Mac 使用右 ⌘ · Windows 默认 Ctrl + Shift + F8"),
    Scene("04", "四种整理方式", "FOUR FORMATTING LEVELS", ("从原样记录，", "到分点整理"), "根据表达需要，选择合适的整理强度", "live/03-formatting-menu.mp4", "paper", "levels", ("原样记录", "轻度整理", "精简口语", "分点整理"), "Mac 与 Windows 均提供这四种整理方式"),
    Scene("05", "两种听写方式", "TWO DICTATION MODES", ("短按直接输入，", "按住再审阅"), "听写方式不同，确认步骤也跟着变", "live/01-capsule-edit.mp4", "ice", "modes", ("短按 · 开始 / 再按结束", "按住 · 说话 / 松开审阅"), "可按使用习惯调整快捷键与悬浮窗"),
    Scene("06", "候选与编辑", "EDIT AND CONFIRM", ("选词、编辑、撤销，", "确认后再写回"), "修正识别结果，完成后收起悬浮窗", "docs/history-review.png", "mist", "edit", ("识别原文", "替换写法"), "可核实原输入内容时，才会原位替换"),
    Scene("07", "历史记录", "HISTORY AND REPLAY", ("说过的话，", "之后还能继续整理"), "搜索、编辑、重新整理或从录音重新识别", "live/10-enhanced-recognition.mp4", "green", "history", ("重整文字", "重新识别", "确认后保存"), "重新识别需要保留过这段录音"),
    Scene("08", "个人词库", "PERSONAL VOCABULARY", ("专有名词，", "也能慢慢用顺"), "记住改词习惯 · 添加读音 · 导入词表", "live/07-personal-dictionary.mp4", "teal", "dictionary", ("人名 · 地名", "项目 · 专业词"), "个人词库与改词记忆均可自行管理"),
    Scene("09", "语意与表达", "CONTEXT AWARE WRITING", ("断句跟着语意，", "中英数字更自然"), "优化语义断句、数字识别与英文空格", "", "mist", "language", (), "标点结合表达语境整理"),
    Scene("10", "离线识别模型", "ON-DEVICE MODELS", ("按内容和设备，", "切换本地识别模型"), "均衡、快速、长句与全精度中英模型", "docs/models.png", "slate", "models", ("中英文", "长句", "普通话"), "日常听写无需云端语音识别账户"),
    Scene("11", "隐私与记录", "PRIVACY CONTROLS", ("听写记录，", "保留方式由你决定"), "文字与录音可分别设置保存和保留数量", "live/12-privacy-settings.mp4", "paper", "privacy", ("保留文字", "保留录音"), "设置随时可调整 · 历史内容可分别删除"),
)

PALETTES = {
    "green": ((8, 29, 27), (14, 65, 53), (154, 228, 196), (241, 247, 239), (181, 217, 197)),
    "blue": ((12, 22, 40), (30, 56, 83), (133, 205, 218), (240, 246, 249), (188, 210, 224)),
    "graphite": ((20, 27, 30), (34, 61, 56), (151, 226, 201), (241, 247, 241), (196, 216, 207)),
    "paper": ((243, 239, 225), (231, 229, 209), (35, 106, 82), (28, 49, 42), (77, 92, 80)),
    "ice": ((223, 236, 235), (193, 220, 220), (45, 127, 115), (26, 48, 48), (67, 91, 91)),
    "mist": ((210, 225, 229), (236, 241, 239), (36, 118, 106), (24, 44, 48), (67, 88, 91)),
    "teal": ((8, 35, 37), (18, 76, 72), (139, 226, 205), (239, 248, 242), (178, 219, 210)),
    "slate": ((19, 29, 46), (42, 60, 84), (143, 195, 220), (244, 247, 250), (193, 211, 228)),
}


def font(path: str, size: int, index: int = 0) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, size, index=index)


def text_width(draw: ImageDraw.ImageDraw, text: str, face: ImageFont.FreeTypeFont) -> int:
    left, _, right, _ = draw.textbbox((0, 0), text, font=face)
    return right - left


def mix_color(first: tuple[int, int, int], second: tuple[int, int, int], amount: float) -> tuple[int, int, int]:
    return tuple(round(a * (1 - amount) + b * amount) for a, b in zip(first, second))


def fit_font(text: str, path: str, start: int, minimum: int, index: int = 0) -> ImageFont.FreeTypeFont:
    size = start
    while size > minimum and text_width(ImageDraw.Draw(Image.new("RGB", (1, 1))), text, font(path, size, index)) > WIDTH - 148:
        size -= 1
    return font(path, size, index)


def gradient_background(scene: Scene, time: float) -> Image.Image:
    start, end, accent, _, _ = PALETTES[scene.background]
    y = np.linspace(0, 1, HEIGHT, dtype=np.float32)[:, None, None]
    top = np.array(start, dtype=np.float32).reshape((1, 1, 3))
    bottom = np.array(end, dtype=np.float32).reshape((1, 1, 3))
    colors = top * (1 - y) + bottom * y
    yy, xx = np.mgrid[0:HEIGHT:4, 0:WIDTH:4].astype(np.float32)
    light_x = WIDTH * (0.12 + 0.76 * time / SECONDS)
    glow = np.exp(-(((xx - light_x) / 380) ** 2 + ((yy - 560) / 530) ** 2) / 2) * 0.12
    glow_rgb = np.array(accent, dtype=np.float32)
    low = colors[::4, 0:WIDTH:4] + glow[:, :, None] * glow_rgb[None, None, :]
    full_glow = Image.fromarray(np.uint8(np.clip(low, 0, 255)), "RGB").resize((WIDTH, HEIGHT), Image.Resampling.BICUBIC)
    base = np.broadcast_to(colors, (HEIGHT, WIDTH, 3)).copy()
    # Keep the code-drawn reflections quiet enough to leave the product text readable.
    blended = base * 0.86 + np.asarray(full_glow, dtype=np.float32) * 0.14
    return Image.fromarray(np.uint8(np.clip(blended, 0, 255)), "RGB")


def draw_glass_wave(image: Image.Image, scene: Scene, time: float) -> None:
    _, _, accent, _, _ = PALETTES[scene.background]
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer, "RGBA")
    phase = time * math.tau / SECONDS

    for row in range(9):
        points = []
        for x in range(-50, WIDTH + 51, 12):
            y = 100 + row * 17 + 19 * math.sin(x / 140 + row * 0.48 + phase) + 8 * math.sin(x / 73 - row * 0.36 - phase)
            points.append((x, y))
        draw.line(points, fill=(*accent, 13 if scene.background in {"paper", "ice", "mist"} else 18), width=2)

    # Individually shaded glass-like columns add the refraction motif from the
    # earlier series without placing text or interface details in the artwork.
    for index, x in enumerate(range(-34, WIDTH + 42, 32)):
        wave = math.sin(index * 0.31 + phase * 0.45)
        height = 50 + 155 * (0.5 + 0.5 * wave)
        center = 1270 + 35 * math.sin(index * 0.22 - phase * 0.35)
        top = center - height
        left = x + 8 * math.sin(index * 0.29 + phase * 0.4)
        draw.rounded_rectangle((left, top, left + 15, center + 12), radius=8, fill=(*accent, 14))
        draw.line((left + 3, top + 9, left + 3, center - 4), fill=(231, 255, 242, 65), width=2)
        draw.line((left + 12, top + 10, left + 12, center - 2), fill=(255, 232, 167, 47), width=1)
        draw.line((left + 5, center + 3, left + 14, center + 3), fill=(222, 250, 239, 85), width=2)

    softened = layer.filter(ImageFilter.GaussianBlur(0.25))
    image.paste(softened, (0, 0), softened.getchannel("A"))


def extract_screenshot(scene: Scene, cache: Path) -> Image.Image:
    source = ROOT / scene.screenshot
    if source.suffix.lower() == ".mp4":
        frame_path = cache / f"{source.stem}.png"
        subprocess.run(
            [FFMPEG, "-hide_banner", "-loglevel", "error", "-ss", "1.5", "-i", str(source), "-frames:v", "1", "-y", str(frame_path)],
            check=True,
        )
        image = Image.open(frame_path).convert("RGB")
        if image.width > 1500:
            image = image.crop(SOURCE_CROPS.get(scene.screenshot, (30, 200, 1515, min(1430, image.height - 700))))
        else:
            image = image.crop((8, 38, image.width - 10, min(245, image.height - 140)))
        return image
    return Image.open(source).convert("RGB")


def crop_cover(source: Image.Image, size: tuple[int, int]) -> Image.Image:
    target_w, target_h = size
    scale = max(target_w / source.width, target_h / source.height)
    source = source.resize((round(source.width * scale), round(source.height * scale)), Image.Resampling.LANCZOS)
    left = (source.width - target_w) // 2
    top = (source.height - target_h) // 2
    return source.crop((left, top, left + target_w, top + target_h))


def rounded_image(canvas: Image.Image, source: Image.Image, box: tuple[int, int, int, int], radius: int, zoom: float = 1) -> None:
    x, y, width, height = box
    inner_w, inner_h = round(width * zoom), round(height * zoom)
    resized = crop_cover(source, (inner_w, inner_h))
    x -= (inner_w - width) // 2
    y -= (inner_h - height) // 2
    mask = Image.new("L", resized.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, inner_w - 1, inner_h - 1), radius=radius, fill=255)
    canvas.paste(resized, (x, y), mask)


def draw_brand(image: Image.Image, draw: ImageDraw.ImageDraw, scene: Scene, index: int) -> tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int]]:
    _, _, accent, foreground, secondary = PALETTES[scene.background]
    icon = ICON.resize((48, 48), Image.Resampling.LANCZOS)
    image.paste(icon, (66, 50), icon)
    draw.text((128, 46), "如流", font=font(SANS, 26, 2), fill=foreground)
    draw.text((128, 78), "PHRASEFLOW", font=font(LATIN, 14, 0), fill=secondary)
    draw.text((805, 66), scene.label, font=font(LATIN, 14, 1), fill=secondary)
    draw.line((66, 119, 1014, 119), fill=secondary, width=1)
    draw.text((932, 136), f"{index:02d}/{len(SCENES):02d}", font=font(LATIN, 14), fill=secondary)
    return accent, foreground, secondary


def draw_headline(draw: ImageDraw.ImageDraw, scene: Scene, foreground: tuple[int, int, int], secondary: tuple[int, int, int]) -> None:
    draw.text((76, 167), scene.title[0], font=fit_font(scene.title[0], SONG, 76, 55, 6), fill=foreground)
    draw.text((76, 258), scene.title[1], font=fit_font(scene.title[1], SONG, 76, 55, 6), fill=foreground)
    draw.text((80, 370), scene.subtitle, font=fit_font(scene.subtitle, SANS, 24, 18, 0), fill=secondary)


def draw_screen_card(image: Image.Image, draw: ImageDraw.ImageDraw, screenshot: Image.Image, box: tuple[int, int, int, int], time: float) -> None:
    x, y, width, height = box
    drift = round(3 * math.sin(time * math.tau / SECONDS))
    shadow = Image.new("RGBA", image.size, (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle((x - 9, y + 11 + drift, x + width + 9, y + height + 20 + drift), radius=34, fill=(0, 10, 9, 82))
    softened = shadow.filter(ImageFilter.GaussianBlur(18))
    image.paste(softened, (0, 0), softened.getchannel("A"))
    draw.rounded_rectangle((x, y + drift, x + width, y + height + drift), radius=28, fill=(245, 248, 244), outline=(255, 255, 255), width=2)
    rounded_image(image, screenshot, (x + 11, y + 11 + drift, width - 22, height - 22), 21, zoom=1.009 + 0.007 * math.sin(time * math.tau / SECONDS))


def draw_pills(draw: ImageDraw.ImageDraw, notes: tuple[str, ...], accent: tuple[int, int, int], foreground: tuple[int, int, int], y: int) -> None:
    chip_fill = mix_color(accent, (9, 33, 30), 0.34)
    chip_text = (247, 249, 242)
    count = len(notes)
    if count == 2:
        widths = (430, 430)
        positions = (82, 568)
    elif count == 3:
        widths = (285, 285, 285)
        positions = (82, 397, 712)
    elif count == 4:
        widths = (445, 445, 445, 445)
        positions = (80, 555, 80, 555)
        y_positions = (1000, 1000, 1087, 1087)
        for i, (label, x) in enumerate(zip(notes, positions)):
            row_y = y_positions[i]
            draw.rounded_rectangle((x, row_y, x + widths[i], row_y + 67), radius=24, fill=chip_fill, outline=accent, width=2)
            draw.ellipse((x + 22, row_y + 26, x + 37, row_y + 41), fill=accent)
            draw.text((x + 53, row_y + 12), label, font=font(SANS, 25, 2), fill=chip_text)
        return
    else:
        widths = (850,)
        positions = (115,)
    for label, x, width in zip(notes, positions, widths):
        draw.rounded_rectangle((x, y, x + width, y + 66), radius=25, fill=chip_fill, outline=accent, width=2)
        draw.ellipse((x + 21, y + 26, x + 35, y + 40), fill=accent)
        draw.text((x + 51, y + 12), label, font=font(SANS, 24, 2), fill=chip_text)


def draw_scene(scene: Scene, screenshot: Image.Image, time: float, index: int) -> Image.Image:
    image = gradient_background(scene, time)
    draw_glass_wave(image, scene, time)
    draw = ImageDraw.Draw(image)
    accent, foreground, secondary = draw_brand(image, draw, scene, index)
    draw_headline(draw, scene, foreground, secondary)

    if scene.layout == "overview":
        draw_screen_card(image, draw, screenshot, (76, 474, 928, 594), time)
        draw_pills(draw, scene.notes, accent, foreground, 1110)
        footer_y = 1205
    elif scene.layout == "windows":
        draw.text((77, 420), "WINDOWS 11", font=font(LATIN, 32, 1), fill=accent)
        draw_screen_card(image, draw, screenshot, (82, 480, 916, 550), time)
        for i, character in enumerate(("Ctrl", "Shift", "F8")):
            x = 245 + i * 200
            draw.rounded_rectangle((x, 1070, x + 168, 1138), radius=16, fill=(12, 31, 45), outline=accent, width=2)
            draw.text((x + 15, 1086), character, font=font(SANS, 25, 2), fill=foreground)
        draw.text((77, 1184), "短按开始 · 再按结束", font=font(SANS, 23, 2), fill=secondary)
        footer_y = 1262
    elif scene.layout == "dictation":
        draw_screen_card(image, draw, screenshot, (82, 480, 916, 460), time)
        draw.rounded_rectangle((132, 970, 948, 1088), radius=25, fill=(8, 19, 19), outline=accent, width=2)
        draw.text((164, 988), "“明天下午开会，请带上资料。”", font=font(SONG, 31, 6), fill=foreground)
        draw.line((165, 1044, 912, 1044), fill=secondary, width=1)
        draw_pills(draw, scene.notes, accent, foreground, 1102)
        footer_y = 1224
    elif scene.layout == "levels":
        draw_screen_card(image, draw, screenshot, (115, 465, 850, 520), time)
        draw_pills(draw, scene.notes, accent, foreground, 0)
        footer_y = 1215
    elif scene.layout == "modes":
        draw_screen_card(image, draw, screenshot, (132, 474, 816, 420), time)
        draw.rounded_rectangle((83, 948, 524, 1147), radius=24, fill=(250, 252, 247), outline=accent, width=2)
        draw.rounded_rectangle((556, 948, 997, 1147), radius=24, fill=(250, 252, 247), outline=accent, width=2)
        draw.text((113, 978), scene.notes[0], font=font(SANS, 24, 2), fill=foreground)
        draw.text((113, 1036), "直接写入", font=font(SONG, 33, 6), fill=foreground)
        draw.text((586, 978), scene.notes[1], font=font(SANS, 24, 2), fill=foreground)
        draw.text((586, 1036), "检查后确认", font=font(SONG, 33, 6), fill=foreground)
        footer_y = 1212
    elif scene.layout == "edit":
        draw_screen_card(image, draw, screenshot, (81, 477, 918, 527), time)
        draw.text((93, 1044), "原词", font=font(SANS, 18, 2), fill=secondary)
        draw.text((93, 1086), scene.notes[0], font=font(SONG, 29, 6), fill=foreground)
        draw.text((560, 1044), "修改后", font=font(SANS, 18, 2), fill=secondary)
        draw.text((560, 1086), scene.notes[1], font=font(SONG, 29, 6), fill=accent)
        arrow_fill = mix_color(accent, (16, 41, 45), 0.3)
        draw.rounded_rectangle((434, 1076, 485, 1121), radius=14, fill=arrow_fill, outline=accent, width=2)
        draw.text((448, 1079), "→", font=font(SANS, 27, 2), fill=(248, 250, 249))
        footer_y = 1210
    elif scene.layout == "history":
        draw_screen_card(image, draw, screenshot, (80, 471, 920, 526), time)
        draw.line((160, 1057, 910, 1057), fill=accent, width=3)
        for i, label in enumerate(scene.notes):
            x = 160 + i * 330
            draw.ellipse((x - 11, 1047, x + 11, 1069), fill=accent)
            draw.text((x - 39, 1082), label, font=font(SANS, 20, 2), fill=foreground)
        footer_y = 1212
    elif scene.layout == "dictionary":
        draw_screen_card(image, draw, screenshot, (215, 484, 785, 516), time)
        for i, (label, x, y) in enumerate((("清溪", 98, 1034), ("水华", 356, 1080), ("项目名", 622, 1015), ("专业词", 795, 1095))):
            chip_width = 215 if i in (0, 1) else 180
            chip_fill = mix_color(accent, (8, 35, 37), 0.27)
            draw.rounded_rectangle((x, y, x + chip_width, y + 60), radius=25, fill=chip_fill, outline=accent, width=2)
            draw.text((x + 19, y + 12), label, font=font(SANS, 22, 2), fill=(246, 250, 247))
        footer_y = 1212
    elif scene.layout == "models":
        draw_screen_card(image, draw, screenshot, (82, 471, 916, 540), time)
        labels = ("快速", "均衡", "长句", "全精度")
        for i, label in enumerate(labels):
            x = 86 + i * 235
            chip_fill = mix_color(accent, (15, 30, 45), 0.28)
            draw.rounded_rectangle((x, 1062, x + 211, 1122), radius=23, fill=chip_fill, outline=accent, width=2)
            draw.text((x + 19, 1074), label, font=font(SANS, 22, 2), fill=(248, 250, 249))
        footer_y = 1208
    elif scene.layout == "language":
        x, y, width, height = 80, 480, 920, 600
        draw.rounded_rectangle((x, y, x + width, y + height), radius=28, fill=(22, 38, 42), outline=accent, width=2)
        light_accent = mix_color(accent, (242, 252, 247), 0.55)
        draw.text((x + 34, y + 26), "数字 · 断句", font=font(SANS, 19, 2), fill=(192, 213, 207))
        draw.text((x + 34, y + 68), "一百二十三个人要读十二页", font=font(SANS, 27), fill=(238, 243, 239))
        draw.line((x + 34, y + 120, x + width - 34, y + 120), fill=(78, 102, 99), width=1)
        draw.text((x + 34, y + 137), "123个人要读12页。", font=font(SONG, 37, 6), fill=light_accent)
        draw.text((x + 34, y + 225), "英文空格", font=font(SANS, 19, 2), fill=(192, 213, 207))
        draw.text((x + 34, y + 265), "I ' m ready , we ' re all here .", font=font(LATIN, 28, 0), fill=(238, 243, 239))
        draw.line((x + 34, y + 320, x + width - 34, y + 320), fill=(78, 102, 99), width=1)
        draw.text((x + 34, y + 339), "I'm ready, we're all here.", font=font(LATIN, 33, 0), fill=light_accent)
        draw.rounded_rectangle((x + 34, y + 427, x + 314, y + 480), radius=20, fill=(37, 62, 63), outline=light_accent, width=1)
        draw.text((x + 53, y + 440), "语境 · 数字 · 标点", font=font(SANS, 18, 2), fill=(242, 248, 243))
        footer_y = 1162
    elif scene.layout == "privacy":
        draw_screen_card(image, draw, screenshot, (100, 477, 880, 463), time)
        for i, label in enumerate(scene.notes):
            x = 151 + i * 430
            draw.rounded_rectangle((x, 1006, x + 355, 1087), radius=23, fill=(247, 245, 232), outline=accent, width=2)
            draw.text((x + 24, 1026), label, font=font(SANS, 25, 2), fill=foreground)
            switch_x = x + 279
            draw.rounded_rectangle((switch_x, 1028, switch_x + 56, 1064), radius=19, fill=(*accent, 172))
            draw.ellipse((switch_x + 29, 1032, switch_x + 53, 1058), fill=(250, 253, 245))
        footer_y = 1212
    else:
        raise ValueError(f"Unknown layout: {scene.layout}")

    if scene.background in {"paper", "ice", "mist"}:
        footer_color = (68, 83, 75)
    else:
        footer_color = (184, 213, 199)
    draw.line((77, footer_y - 24, 1002, footer_y - 24), fill=(*footer_color, 70), width=1)
    draw.text((80, footer_y), scene.footnote, font=fit_font(scene.footnote, SANS, 18, 15), fill=footer_color)
    draw.text((80, 1366), "如流 · 中英文离线语音输入", font=font(SANS, 16, 2), fill=footer_color)
    return image.convert("RGB")


def encode_video(scene: Scene, screenshot: Image.Image, index: int, pairer: Path, cache: Path) -> None:
    base = f"{scene.number}-{scene.name}"
    photo = OUT / f"{base}.jpg"
    movie = OUT / f"{base}.mov"
    temp_photo = cache / f"{base}-still.jpg"
    intermediate = cache / f"{base}.mp4"
    draw_scene(scene, screenshot, SECONDS / 2, index).save(temp_photo, quality=97, subsampling=0)

    command = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{WIDTH}x{HEIGHT}", "-r", str(FPS), "-i", "-",
        "-an", "-c:v", "libx264", "-preset", "slow", "-crf", "19",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-t", str(SECONDS), str(intermediate),
    ]
    process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        for frame_index in range(FPS * SECONDS):
            moment = frame_index / FPS
            process.stdin.write(draw_scene(scene, screenshot, moment, index).tobytes())
    finally:
        process.stdin.close()
        errors = process.stderr.read().decode("utf-8", "replace")
        status = process.wait()
    if status:
        raise RuntimeError(f"{scene.name} 视频导出失败：{errors[-2000:]}")

    photo.unlink(missing_ok=True)
    movie.unlink(missing_ok=True)
    result = subprocess.run([str(pairer), str(temp_photo), str(intermediate), str(photo), str(movie)], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"{scene.name} Live Photo 验证失败：\n{result.stdout}\n{result.stderr[-2000:]}")
    print(f"完成 {base} · {result.stdout.strip()}", flush=True)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    swift_script = Path(__file__).with_name("配对并验收LivePhoto.swift")
    with tempfile.TemporaryDirectory(prefix="ruliu-live-") as temporary:
        cache = Path(temporary)
        pairer = cache / "pair-live-photo"
        compilation = subprocess.run(
            ["swiftc", "-suppress-warnings", "-parse-as-library", str(swift_script), "-o", str(pairer)],
            capture_output=True,
            text=True,
        )
        if compilation.returncode:
            raise RuntimeError(f"Live Photo 配对程序编译失败：\n{compilation.stderr[-3000:]}")
        screenshots: dict[str, Image.Image] = {}
        for pattern in ("[0-9][0-9]-*.jpg", "[0-9][0-9]-*.mov"):
            for previous in OUT.glob(pattern):
                previous.unlink()
        for index, scene in enumerate(SCENES, start=1):
            if not scene.screenshot:
                screenshot = Image.new("RGB", (1, 1), (0, 0, 0))
            elif scene.screenshot not in screenshots:
                screenshots[scene.screenshot] = extract_screenshot(scene, cache)
                screenshot = screenshots[scene.screenshot]
            else:
                screenshot = screenshots[scene.screenshot]
            encode_video(scene, screenshot, index, pairer, cache)


if __name__ == "__main__":
    main()
