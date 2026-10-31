#!/usr/bin/env python3
"""生成 Kikoe 全平台应用图标。

用法（无需额外参数）::

    python tool/generate_icons.py

依赖: Pillow（DSH 内置 Python 已包含；其它环境 ``pip install Pillow``）。

产物::

    assets/icon/app_icon.png                                     1024x1024 主图标
    android/app/src/main/res/mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher.png
                                                                 48 / 72 / 96 / 144 / 192（Android 7.x 旧版图标）
    android/app/src/main/res/mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher_foreground.png
                                                                 108 / 162 / 216 / 324 / 432（Android 8+ 自适应图标前景）
    ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png          iOS AppIcon 全尺寸
    windows/runner/resources/app_icon.ico                        Windows 多尺寸 ICO

设计：品牌色 #E05A7A → #B8438C 渐变圆角底 + 白色耳机 / 音符图形。
所有尺寸都由 1024 主图高质量缩放而来，保证视觉一致。
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Windows 控制台默认使用 GBK，避免非 ASCII 字符导致 UnicodeEncodeError。
try:  # pragma: no cover - 仅影响命令行输出
    sys.stdout.reconfigure(errors='replace')
except Exception:  # pragma: no cover
    pass

ROOT = Path(__file__).resolve().parents[1]

# 品牌渐变：#E05A7A（莓红） → #B8438C（玫瑰紫）
BRAND_START = (224, 90, 122)
BRAND_END = (184, 67, 140)
WHITE = (255, 255, 255, 255)
BASE_SIZE = 1024

# Android 旧版启动图标（mipmap-*dpi）
ANDROID_LEGACY_SIZES = {
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
}

# Android 自适应图标前景（108dp 画布）
ANDROID_FOREGROUND_SIZES = {
    'mdpi': 108,
    'hdpi': 162,
    'xhdpi': 216,
    'xxhdpi': 324,
    'xxxhdpi': 432,
}

# iOS AppIcon 各尺寸（与 Contents.json 中的 filename 一一对应）
IOS_ICON_SIZES = {
    'Icon-App-20x20@1x.png': 20,
    'Icon-App-20x20@2x.png': 40,
    'Icon-App-20x20@3x.png': 60,
    'Icon-App-29x29@1x.png': 29,
    'Icon-App-29x29@2x.png': 58,
    'Icon-App-29x29@3x.png': 87,
    'Icon-App-40x40@1x.png': 40,
    'Icon-App-40x40@2x.png': 80,
    'Icon-App-40x40@3x.png': 120,
    'Icon-App-60x60@2x.png': 120,
    'Icon-App-60x60@3x.png': 180,
    'Icon-App-76x76@1x.png': 76,
    'Icon-App-76x76@2x.png': 152,
    'Icon-App-83.5x83.5@2x.png': 167,
    'Icon-App-1024x1024@1x.png': 1024,
}

WINDOWS_ICO_SIZES = [
    (16, 16),
    (24, 24),
    (32, 32),
    (48, 48),
    (64, 64),
    (128, 128),
    (256, 256),
]


# ---------------------------------------------------------------------------
# 绘制
# ---------------------------------------------------------------------------


def _gradient(size: int) -> Image.Image:
    """对角线品牌渐变背景。"""
    image = Image.new('RGB', (size, size))
    pixels = image.load()
    span = 2 * (size - 1)
    for y in range(size):
        for x in range(size):
            t = (x + y) / span
            pixels[x, y] = (
                round(BRAND_START[0] + (BRAND_END[0] - BRAND_START[0]) * t),
                round(BRAND_START[1] + (BRAND_END[1] - BRAND_START[1]) * t),
                round(BRAND_START[2] + (BRAND_END[2] - BRAND_START[2]) * t),
            )
    return image


def _decorations(size: int) -> Image.Image:
    """品牌渐变上的柔和光斑，增加层次感。"""
    layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    s = size / BASE_SIZE
    # 右上 / 左下两个大号半透明白色圆，营造柔光。
    draw.ellipse(
        [700 * s, -260 * s, 1340 * s, 380 * s],
        fill=(255, 255, 255, 18),
    )
    draw.ellipse(
        [-280 * s, 700 * s, 420 * s, 1400 * s],
        fill=(255, 255, 255, 14),
    )
    return layer


def _quad(p0: tuple[float, float], p1: tuple[float, float],
          p2: tuple[float, float], steps: int = 16) -> list[tuple[float, float]]:
    """二次贝塞尔曲线采样，用于绘制平滑的符尾。"""
    points: list[tuple[float, float]] = []
    for index in range(steps + 1):
        t = index / steps
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
        points.append((x, y))
    return points


def _symbol(size: int, scale: float = 1.0) -> Image.Image:
    """白色耳机 + 音符图形（透明背景，居中）。

    ``scale`` < 1 时整体缩小并居中，用于自适应图标的安全区。
    """
    layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    factor = size / BASE_SIZE * scale
    offset = (size - BASE_SIZE * factor) / 2.0

    def points(*xy: float) -> list[float]:
        result: list[float] = []
        for index in range(0, len(xy), 2):
            result.append(offset + xy[index] * factor)
            result.append(offset + xy[index + 1] * factor)
        return result

    def box(x0: float, y0: float, x1: float, y1: float) -> list[float]:
        return points(x0, y0, x1, y1)

    # 头梁：圆环上半部分（约 130° 的弧），描边构成粗头梁。
    draw.arc(
        box(222, 290, 802, 870),
        start=205,
        end=335,
        fill=WHITE,
        width=max(2, round(62 * factor)),
    )

    # 耳罩：左右两个圆角矩形。
    cup_radius = max(2, round(80 * factor))
    draw.rounded_rectangle(box(168, 458, 344, 728), radius=cup_radius, fill=WHITE)
    draw.rounded_rectangle(box(680, 458, 856, 728), radius=cup_radius, fill=WHITE)

    # 音符：单独绘制后轻微旋转（符头向左下倾斜），更有律动感。
    # 绘制顺序：符尾 → 符干 → 符头，保证衔接处没有缝隙。
    note = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    note_draw = ImageDraw.Draw(note)
    # 符尾：外沿 + 内沿两条贝塞尔曲线围成的填充区域（小尺寸时用简化三角）。
    # 内沿收在符干右侧，保证符尾与符干是实心连接而不是"尖角"。
    if factor >= 1.0:
        outer = [
            (offset + x * factor, offset + y * factor)
            for x, y in _quad((522, 430), (676, 470), (616, 570))
        ]
        inner = [
            (offset + x * factor, offset + y * factor)
            for x, y in _quad((616, 570), (566, 512), (536, 500))
        ]
        note_draw.polygon(outer + inner, fill=WHITE)
    else:
        note_draw.polygon(points(520, 430, 642, 474, 604, 560, 528, 500), fill=WHITE)
    # 符干（覆盖符尾根部，形成整体）。
    note_draw.rounded_rectangle(
        box(500, 426, 528, 636),
        radius=max(2, round(13 * factor)),
        fill=WHITE,
    )
    # 符头
    note_draw.ellipse(box(404, 596, 532, 680), fill=WHITE)
    note = note.rotate(-12, center=(size / 2, size / 2), resample=Image.Resampling.BICUBIC)
    layer.alpha_composite(note)

    return layer


def _round_corners(icon: Image.Image, radius_ratio: float = 0.2) -> Image.Image:
    """给图标烘焙圆角（透明外部），用于 Android 旧版方形图标。"""
    size = icon.size[0]
    mask = Image.new('L', (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle(
        [0, 0, size - 1, size - 1],
        radius=round(size * radius_ratio),
        fill=255,
    )
    output = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    output.paste(icon, (0, 0), mask)
    return output


def render_icon(
    size: int = BASE_SIZE,
    *,
    scale: float = 1.0,
    with_background: bool = True,
    rounded: bool = False,
) -> Image.Image:
    """渲染一张图标（RGBA）。"""
    if with_background:
        base = _gradient(size).convert('RGBA')
        base.alpha_composite(_decorations(size))
    else:
        base = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    base.alpha_composite(_symbol(size, scale=scale))
    if rounded:
        base = _round_corners(base)
    return base


# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------


def _save(image: Image.Image, path: Path, *, rgb: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    target = image.convert('RGB') if rgb else image
    target.save(path, 'PNG')
    print(f'  ✓ {path.relative_to(ROOT)}  ({path.stat().st_size:,} bytes)')


def main() -> None:
    print('生成 Kikoe 应用图标…')

    # 圆角版：主图标与 Android 旧版方形图标共用（品牌色圆角底 + 白色耳机/音符）。
    rounded_master = render_icon(rounded=True)
    # 全出血方形版：iOS / Windows 系统会自动裁切圆角，保留方形可以避免二次裁切出白边。
    square_master = render_icon()

    # 1) 主图标（1024，品牌渐变圆角底）
    _save(rounded_master, ROOT / 'assets/icon/app_icon.png')

    # 2) Android 旧版启动图标（48~192，圆角烘焙）
    for density, size in ANDROID_LEGACY_SIZES.items():
        resized = rounded_master.resize((size, size), Image.Resampling.LANCZOS)
        _save(
            resized,
            ROOT / 'android/app/src/main/res' / f'mipmap-{density}' / 'ic_launcher.png',
        )

    # 3) Android 自适应图标前景（108~432，透明底 + 白色图形，位于安全区内）
    foreground = render_icon(scale=0.85, with_background=False)
    for density, size in ANDROID_FOREGROUND_SIZES.items():
        resized = foreground.resize((size, size), Image.Resampling.LANCZOS)
        _save(
            resized,
            ROOT
            / 'android/app/src/main/res'
            / f'mipmap-{density}'
            / 'ic_launcher_foreground.png',
        )

    # 4) iOS AppIcon（全尺寸，无 alpha → RGB）
    ios_dir = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for filename, size in IOS_ICON_SIZES.items():
        resized = square_master.resize((size, size), Image.Resampling.LANCZOS)
        _save(resized, ios_dir / filename, rgb=True)

    # 5) Windows ICO（多尺寸，含 256 大图标）
    ico_path = ROOT / 'windows/runner/resources/app_icon.ico'
    ico_path.parent.mkdir(parents=True, exist_ok=True)
    square_master.save(ico_path, format='ICO', sizes=WINDOWS_ICO_SIZES)
    print(f'  ✓ {ico_path.relative_to(ROOT)}  ({ico_path.stat().st_size:,} bytes)')

    print('完成：Android / iOS / Windows / assets 图标已全部生成。')


if __name__ == '__main__':
    main()
