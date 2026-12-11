from PIL import Image, ImageDraw, ImageFont, ImageFilter
from pathlib import Path
import math
import subprocess

import numpy as np
import imageio_ffmpeg


ROOT = Path(__file__).resolve().parents[1]
OUT = Path(__file__).resolve().parent
WIDTH, HEIGHT, FPS, FRAMES = 1080, 1440, 30, 90
SCREEN = Image.open(ROOT / "Windows/docs/studio-dark.png").convert("RGB")
ICON = Image.open(ROOT / "docs/icon.png").convert("RGBA")
SONG = "/System/Library/Fonts/Supplemental/Songti.ttc"
SANS = "/System/Library/Fonts/Hiragino Sans GB.ttc"
SANS_LATIN = "/System/Library/Fonts/SFNS.ttf"
BASKERVILLE = "/System/Library/Fonts/Supplemental/Baskerville.ttc"


def font(path, size, index=0):
    return ImageFont.truetype(path, size, index=index)


def centered(draw, text, y, typeface, color):
    bounds = draw.multiline_textbbox(
        (0, 0), text, font=typeface, spacing=10, align="center"
    )
    x = (WIDTH - bounds[2] + bounds[0]) / 2
    draw.multiline_text(
        (x, y), text, font=typeface, fill=color, spacing=10, align="center"
    )


def background(phase):
    y, x = np.mgrid[0:HEIGHT, 0:WIDTH].astype(np.float32)
    fraction = y[:, :, None] / HEIGHT
    top = np.array([6, 19, 17], dtype=np.float32)
    bottom = np.array([14, 37, 31], dtype=np.float32)
    pixels = top[None, None, :] * (1 - fraction) + bottom[None, None, :] * fraction

    glow_one = np.exp(
        -(((x - 890 - 7 * math.sin(phase)) ** 2) / (2 * 420**2)
          + ((y - 205) ** 2) / (2 * 360**2))
    ) * 0.12
    glow_two = np.exp(
        -(((x - 120) ** 2) / (2 * 320**2)
          + ((y - 1080 - 10 * math.cos(phase)) ** 2) / (2 * 420**2))
    ) * 0.075
    glow = (glow_one + glow_two)[:, :, None] * np.array(
        [60, 195, 153], dtype=np.float32
    )[None, None, :]
    image = Image.fromarray(np.clip(pixels + glow, 0, 255).astype(np.uint8), "RGB")
    draw = ImageDraw.Draw(image, "RGBA")

    for row in range(11):
        points = [
            (
                x_pos,
                118 + 24 * row
                + 30 * math.sin(x_pos / 180 + row * 0.47 + phase)
                + 12 * math.sin(x_pos / 83 - row * 0.31 - phase * 0.42),
            )
            for x_pos in range(-60, WIDTH + 61, 10)
        ]
        alpha = 15 + int(5 * (1 + math.sin(phase + row * 0.7)))
        draw.line(points, fill=(103, 222, 185, alpha), width=1)

    for row in range(8):
        points = [
            (
                x_pos,
                1200 + 20 * row
                + 23 * math.sin(x_pos / 210 - row * 0.55 - phase * 0.35)
                + 10 * math.sin(x_pos / 91 + row * 0.42 + phase),
            )
            for x_pos in range(-50, WIDTH + 51, 12)
        ]
        draw.line(points, fill=(103, 222, 185, 10), width=1)
    return image


def paste_rounded(canvas, source, box, radius):
    x, y, width, height = box
    image = source.resize((width, height), Image.Resampling.LANCZOS)
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, width - 1, height - 1), radius=radius, fill=255
    )
    canvas.paste(image, (x, y), mask)


def frame(phase):
    image = background(phase)
    draw = ImageDraw.Draw(image)

    icon = ICON.resize((54, 54), Image.Resampling.LANCZOS)
    image.paste(icon, (70, 48), icon)
    draw.text((139, 47), "如流", font=font(SANS, 31, 2), fill=(236, 249, 244))
    draw.text((140, 84), "PHRASEFLOW", font=font(SANS_LATIN, 13), fill=(132, 180, 164))
    draw.text((849, 67), "VERSION 1.2.3", font=font(SANS_LATIN, 16), fill=(164, 211, 191))
    draw.line((70, 125, 1010, 125), fill=(175, 223, 201, 57), width=1)

    centered(draw, "如流，现在也支持", 176, font(SONG, 76, 6), (240, 246, 240))
    centered(draw, "Windows", 264, font(BASKERVILLE, 92, 1), (120, 232, 190))
    centered(draw, "离线中英文听写，开口就能直接输入", 389, font(SANS, 25), (191, 218, 207))

    draw.rounded_rectangle((397, 446, 683, 488), radius=21,
                           fill=(34, 72, 59), outline=(112, 226, 185), width=1)
    draw.ellipse((420, 461, 431, 472), fill=(120, 234, 190))
    draw.text((445, 454), "WINDOWS 11  ·  x64",
              font=font(SANS_LATIN, 16), fill=(208, 243, 228))

    card_x, card_y, card_width, card_height = 64, 523, 952, 646
    glow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    glow_draw.rounded_rectangle(
        (card_x - 6, card_y - 6, card_x + card_width + 6, card_y + card_height + 6),
        radius=34, outline=(74, 220, 172, 80), width=2
    )
    image = Image.alpha_composite(
        image.convert("RGBA"), glow.filter(ImageFilter.GaussianBlur(16))
    ).convert("RGB")
    ImageDraw.Draw(image).rounded_rectangle(
        (card_x, card_y, card_x + card_width, card_y + card_height),
        radius=30, fill=(25, 40, 35), outline=(141, 211, 184), width=1
    )
    inset = 14
    paste_rounded(
        image, SCREEN,
        (card_x + inset, card_y + inset, card_width - inset * 2, card_height - inset * 2),
        23
    )

    draw = ImageDraw.Draw(image)
    draw.line((70, 1202, 1010, 1202), fill=(175, 223, 201, 57), width=1)
    draw.text((77, 1231), "一个快捷键", font=font(SONG, 34, 6), fill=(240, 246, 240))
    draw.text((77, 1281), "开始听写 · 结束后可直接输入或审阅",
              font=font(SANS, 21), fill=(186, 216, 203))

    center_x, center_y = 935, 1294
    for index in range(9):
        height = 9 + int(24 * (0.5 + 0.5 * math.sin(phase + index * 0.72)))
        x = center_x + (index - 4) * 13
        draw.rounded_rectangle(
            (x - 2, center_y - height // 2, x + 2, center_y + height // 2),
            radius=2, fill=(112, 232, 190)
        )

    draw.text((77, 1377), "macOS  ·  Windows",
              font=font(SANS_LATIN, 14), fill=(137, 183, 166))
    draw.text((858, 1377), "OFFLINE VOICE TYPING",
              font=font(SANS_LATIN, 13), fill=(137, 183, 166))
    return image.convert("RGB")


def main():
    cover = frame(0)
    cover.save(OUT / "如流-1.2.3-小红书封面.png", optimize=True)

    movie = OUT / "如流-1.2.3-小红书-3秒无声.mp4"
    command = [
        imageio_ffmpeg.get_ffmpeg_exe(), "-y",
        "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{WIDTH}x{HEIGHT}", "-r", str(FPS), "-i", "-",
        "-an", "-c:v", "libx264", "-preset", "slow", "-crf", "17",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-t", "3",
        str(movie),
    ]
    process = subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE
    )
    try:
        for index in range(FRAMES):
            phase = 2 * math.pi * index / FRAMES
            process.stdin.write(frame(phase).tobytes())
    finally:
        process.stdin.close()
        errors = process.stderr.read().decode("utf-8", "replace")
        status = process.wait()
    if status:
        raise RuntimeError(errors[-3000:])


if __name__ == "__main__":
    main()
