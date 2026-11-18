#!/usr/bin/env python3
"""生成 Kikoe 全平台应用图标（Material You）。

用法（无需额外参数）::

    python tool/generate_icons.py

依赖: Pillow（DSH 内置 Python 已包含；其它环境 ``pip install Pillow``）。

设计（第十五轮界面规范 / 第二十四轮改浅粉底）::

    - 图形：Google Material Symbols Outlined「earbuds」
      （https://fonts.google.com/icons?icon.query=ear 中选择 earbuds，
      FILL 0 / wght 400 / GRAD 0 / opsz 24；原始 SVG 见
      ``tool/icon_source/earbuds_material_symbols_outlined.svg``，Apache-2.0）。
    - 整体**顺时针旋转 45°**，白色图形（#FFFFFF）居中于**浅粉色扁平纯色背景
      （Material Pink 100 #F8BBD0，与默认淡粉主题种子色一致）**，无渐变/阴影，
      符合 Material You 扁平图标规范。
    - Android 使用自适应图标：background = 纯色资源（颜色值由本脚本写入
      ``values/colors.xml``）；foreground = 矢量图形（108dp 画布、48dp 视觉尺寸，
      位于 66dp 安全区内）；另提供 monochrome 层供 Android 13+「主题图标」着色。
    - 旧版 Android / iOS / Windows 由同一主图（1024）高质量缩放，保证一致。

产物::

    assets/icon/app_icon.png                                     1024x1024 主图标
    android/app/src/main/res/values/colors.xml                   启动图标背景 / 启动画面颜色资源
    android/app/src/main/res/drawable/ic_launcher_foreground.xml 自适应前景矢量
    android/app/src/main/res/drawable/ic_launcher_monochrome.xml 主题图标矢量
    android/app/src/main/res/mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher.png
                                                                 48 / 72 / 96 / 144 / 192（Android 7.x 旧版图标）
    ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png          iOS AppIcon 全尺寸
    windows/runner/resources/app_icon.ico                        Windows 多尺寸 ICO
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Windows 控制台默认使用 GBK，避免非 ASCII 字符导致 UnicodeEncodeError。
try:  # pragma: no cover - 仅影响命令行输出
    sys.stdout.reconfigure(errors='replace')
except Exception:  # pragma: no cover
    pass

ROOT = Path(__file__).resolve().parents[1]
SVG_SOURCE = ROOT / 'tool/icon_source/earbuds_material_symbols_outlined.svg'

# 扁平纯色背景：Material Pink 100 浅粉（#F8BBD0），与默认淡粉主题种子色一致；
# 白色图形置于其上，无渐变/阴影。
BACKGROUND = (248, 187, 208)  # #F8BBD0
# 启动画面底色：与默认淡粉主题种子色一致（Material Pink 100）。
BRAND_SPLASH = (248, 187, 208)  # #F8BBD0
# 暗色启动画面：与深色主题 surface 一致，避免亮色闪烁。
BRAND_SPLASH_DARK = (25, 17, 20)  # #191114
WHITE = (255, 255, 255, 255)
SUPERSAMPLE = 4
BASE_SIZE = 1024

# 旋转角度（屏幕坐标系：正角度 = 顺时针）。
ROTATION_DEG = 45.0
# 方形图标（旧版 Android / iOS / Windows / 主图）中图形的目标视觉占比。
SQUARE_GLYPH_FRACTION = 0.52
# Android 自适应图标前景：108dp 画布内的图形视觉尺寸（Material 规范 48dp）。
ADAPTIVE_GLYPH_DP = 48.0
ADAPTIVE_CANVAS_DP = 108.0
# 圆角比例：Material You 圆角方形（约 22%）。
CORNER_RADIUS_RATIO = 0.22

# Android 旧版启动图标（mipmap-*dpi）
ANDROID_LEGACY_SIZES = {
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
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
# Material Symbols SVG 解析（仅需 M/L/H/V/Q/T/Z，官方图标无曲线弧）
# ---------------------------------------------------------------------------

_NUMBER = re.compile(r'[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?')
_COMMAND = re.compile(r'[MmLlHhVvCcSsQqTtAaZz]')
_TOKEN = re.compile(
    r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?'
)


def _read_glyph() -> tuple[list[dict], tuple[float, float, float, float]]:
    """读取 SVG 源文件，返回 (子路径命令列表, viewBox)。

    子路径结构：``{'start': (x, y), 'segments': [('L', p) | ('Q', ctrl, p)]}``，
    坐标仍为 SVG 原始坐标系（y 向上）。
    """
    text = SVG_SOURCE.read_text(encoding='utf-8')
    path_match = re.search(r'<path[^>]*\sd="([^"]+)"', text)
    viewbox_match = re.search(r'viewBox="([^"]+)"', text)
    if path_match is None or viewbox_match is None:
        raise SystemExit(f'无法从 {SVG_SOURCE} 解析 path / viewBox')
    viewbox = tuple(float(value) for value in viewbox_match.group(1).split())
    if len(viewbox) != 4:
        raise SystemExit('viewBox 必须为 4 个数字')
    return _parse_path(path_match.group(1)), viewbox  # type: ignore[return-value]


def _parse_path(data: str) -> list[dict]:
    """解析为绝对坐标子路径列表（支持 M/L/H/V/Q/T/Z 及相对命令）。"""
    tokens = _TOKEN.findall(data)
    index = 0
    current = (0.0, 0.0)
    subpath_start = (0.0, 0.0)
    last_q_ctrl: tuple[float, float] | None = None
    previous_command = ''
    subpaths: list[dict] = []
    active: dict | None = None

    def number() -> float:
        nonlocal index
        value = float(tokens[index])
        index += 1
        return value

    while index < len(tokens):
        token = tokens[index]
        if _COMMAND.fullmatch(token):
            command = token
            index += 1
        else:
            command = previous_command
        relative = command.islower()
        letter = command.upper()
        if letter == 'Z':
            if active is not None and active['segments']:
                subpaths.append(active)
            active = None
            current = subpath_start
            previous_command = command
            last_q_ctrl = None
            continue

        if letter == 'M':
            x, y = number(), number()
            if relative:
                x, y = current[0] + x, current[1] + y
            current = (x, y)
            subpath_start = current
            if active is not None and active['segments']:
                subpaths.append(active)
            active = {'start': current, 'segments': []}
            previous_command = 'l' if relative else 'L'
            last_q_ctrl = None
            continue

        if active is None:
            raise SystemExit('路径命令出现在 M 之前')

        if letter == 'L':
            x, y = number(), number()
            if relative:
                x, y = current[0] + x, current[1] + y
            current = (x, y)
            active['segments'].append(('L', current))
            last_q_ctrl = None
        elif letter == 'H':
            x = number()
            current = (current[0] + x if relative else x, current[1])
            active['segments'].append(('L', current))
            last_q_ctrl = None
        elif letter == 'V':
            y = number()
            current = (current[0], current[1] + y if relative else y)
            active['segments'].append(('L', current))
            last_q_ctrl = None
        elif letter == 'Q':
            cx, cy, x, y = number(), number(), number(), number()
            if relative:
                cx, cy = current[0] + cx, current[1] + cy
                x, y = current[0] + x, current[1] + y
            ctrl = (cx, cy)
            current = (x, y)
            active['segments'].append(('Q', ctrl, current))
            last_q_ctrl = ctrl
        elif letter == 'T':
            x, y = number(), number()
            if relative:
                x, y = current[0] + x, current[1] + y
            if last_q_ctrl is None:
                ctrl = current
            else:
                ctrl = (
                    2 * current[0] - last_q_ctrl[0],
                    2 * current[1] - last_q_ctrl[1],
                )
            current = (x, y)
            active['segments'].append(('Q', ctrl, current))
            last_q_ctrl = ctrl
        else:  # C/S/A 未使用；显式失败避免画错图标
            raise SystemExit(f'不支持的路径命令: {command}')
        previous_command = command

    if active is not None and active['segments']:
        subpaths.append(active)
    return subpaths


def _to_unit(point: tuple[float, float],
             viewbox: tuple[float, float, float, float]) -> tuple[float, float]:
    """SVG 坐标（y 向上）→ 24 单位图标坐标（y 向下）。"""
    min_x, min_y, width, height = viewbox
    return (
        (point[0] - min_x) / width * 24.0,
        (min_y + height - point[1]) / height * 24.0,
    )


def _sample_quad(p0: tuple[float, float],
                 ctrl: tuple[float, float],
                 p1: tuple[float, float],
                 steps: int = 18) -> list[tuple[float, float]]:
    points: list[tuple[float, float]] = []
    for index in range(1, steps + 1):
        t = index / steps
        inverse = 1 - t
        points.append((
            inverse * inverse * p0[0] + 2 * inverse * t * ctrl[0] + t * t * p1[0],
            inverse * inverse * p0[1] + 2 * inverse * t * ctrl[1] + t * t * p1[1],
        ))
    return points


def _flatten_subpath(
    subpath: dict,
    viewbox: tuple[float, float, float, float],
) -> list[tuple[float, float]]:
    """把子路径展平成 24 单位坐标系下的折线点（闭合多边形）。"""
    start = _to_unit(subpath['start'], viewbox)
    points = [start]
    current = start
    for segment in subpath['segments']:
        if segment[0] == 'L':
            current = _to_unit(segment[1], viewbox)
            points.append(current)
        else:
            ctrl = _to_unit(segment[1], viewbox)
            end = _to_unit(segment[2], viewbox)
            points.extend(_sample_quad(current, ctrl, end))
            current = end
    return points


def _transform(
    point: tuple[float, float],
    center: tuple[float, float],
    angle_deg: float,
    scale: float,
    translation: tuple[float, float],
) -> tuple[float, float]:
    """绕 center 旋转（屏幕坐标正角度=顺时针）、缩放并平移。"""
    radians = math.radians(angle_deg)
    cos, sin = math.cos(radians), math.sin(radians)
    dx = (point[0] - center[0]) * scale
    dy = (point[1] - center[1]) * scale
    return (
        translation[0] + dx * cos - dy * sin,
        translation[1] + dx * sin + dy * cos,
    )


def _bounds(points: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    return min(xs), min(ys), max(xs), max(ys)


def _rotated_extent(
    points: list[tuple[float, float]],
    center: tuple[float, float],
    angle_deg: float,
) -> float:
    """旋转后包围盒的最大边长（用于按目标视觉尺寸等比缩放）。"""
    rotated = [
        _transform(point, center, angle_deg, 1.0, (0.0, 0.0)) for point in points
    ]
    min_x, min_y, max_x, max_y = _bounds(rotated)
    return max(max_x - min_x, max_y - min_y)


# ---------------------------------------------------------------------------
# 矢量输出（Android VectorDrawable）
# ---------------------------------------------------------------------------


def _fmt(value: float) -> str:
    text = f'{value:.3f}'.rstrip('0').rstrip('.')
    return '0' if text in {'', '-0'} else text


def _format_point(point: tuple[float, float]) -> str:
    return f'{_fmt(point[0])},{_fmt(point[1])}'


def vector_path_data() -> str:
    """把 earbuds 图形烘焙为 108dp 画布上的 Android pathData。"""
    subpaths, viewbox = _read_glyph()
    polygons = [_flatten_subpath(subpath, viewbox) for subpath in subpaths]
    flat = [point for polygon in polygons for point in polygon]
    min_x, min_y, max_x, max_y = _bounds(flat)
    center = ((min_x + max_x) / 2, (min_y + max_y) / 2)
    extent = _rotated_extent(flat, center, ROTATION_DEG)
    scale = ADAPTIVE_GLYPH_DP / extent
    translation = (ADAPTIVE_CANVAS_DP / 2, ADAPTIVE_CANVAS_DP / 2)

    def convert(point: tuple[float, float]) -> tuple[float, float]:
        return _transform(
            _to_unit(point, viewbox), center, ROTATION_DEG, scale, translation
        )

    chunks: list[str] = []
    for subpath in subpaths:
        chunks.append('M' + _format_point(convert(subpath['start'])))
        for segment in subpath['segments']:
            if segment[0] == 'L':
                chunks.append('L' + _format_point(convert(segment[1])))
            else:
                chunks.append(
                    'Q'
                    + _format_point(convert(segment[1]))
                    + ' '
                    + _format_point(convert(segment[2]))
                )
        chunks.append('Z')
    return ''.join(chunks)


_FOREGROUND_TEMPLATE = """<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tool/generate_icons.py 生成，请勿手改。
     Material Symbols Outlined「earbuds」顺时针旋转 45°，位于 108dp 画布、
     66dp 安全区内的 48dp 视觉尺寸；扁平白色，无渐变/阴影。 -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="{path_data}" />
</vector>
"""

_MONOCHROME_TEMPLATE = """<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tool/generate_icons.py 生成，请勿手改。
     Android 13+ 主题图标（monochrome）图层：系统会用壁纸取色统一着色。 -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="{path_data}" />
</vector>
"""


# ---------------------------------------------------------------------------
# 颜色资源（values/colors.xml，与图标背景同源，避免手改不同步）
# ---------------------------------------------------------------------------

_COLORS_TEMPLATE = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- 默认主题色：淡粉（Material 3 ColorScheme.fromSeed(#F8BBD0)），用于 Android 12+ 启动画面背景 -->
    <color name="brand_splash">{brand_splash}</color>
    <!-- 暗色启动画面：与深色主题 surface 一致，避免亮色闪烁 -->
    <color name="brand_splash_dark">{brand_splash_dark}</color>
    <!-- 自适应图标背景：Material Pink 100 浅粉纯色（#F8BBD0，无渐变/阴影），白色图形置于其上。 -->
    <color name="ic_launcher_background">{icon_background}</color>
</resources>
"""


def _argb(color: tuple[int, int, int]) -> str:
    """RGB → Android 颜色资源格式（不透明 #AARRGGBB）。"""
    red, green, blue = color
    return f'#FF{red:02X}{green:02X}{blue:02X}'


def write_colors_xml(path: Path) -> None:
    """写 Android 颜色资源：背景色与 [BACKGROUND] 常量保持同源。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        _COLORS_TEMPLATE.format(
            brand_splash=_argb(BRAND_SPLASH),
            brand_splash_dark=_argb(BRAND_SPLASH_DARK),
            icon_background=_argb(BACKGROUND),
        ),
        encoding='utf-8',
    )
    print(f'  ✓ {path.relative_to(ROOT)}  ({path.stat().st_size:,} bytes)')


# ---------------------------------------------------------------------------
# 栅格输出（Pillow）
# ---------------------------------------------------------------------------


def _glyph_alpha(size: int, fraction: float) -> Image.Image:
    """渲染图形 alpha 蒙版（超采样 + 扫描线非零环绕填充）。"""
    supersampled = size * SUPERSAMPLE
    subpaths, viewbox = _read_glyph()
    polygons = [_flatten_subpath(subpath, viewbox) for subpath in subpaths]
    flat = [point for polygon in polygons for point in polygon]
    min_x, min_y, max_x, max_y = _bounds(flat)
    center = ((min_x + max_x) / 2, (min_y + max_y) / 2)
    extent = _rotated_extent(flat, center, ROTATION_DEG)
    scale = supersampled * fraction / extent
    translation = (supersampled / 2, supersampled / 2)

    edges: list[tuple[float, float, float, float, int]] = []
    for polygon in polygons:
        transformed = [
            _transform(point, center, ROTATION_DEG, scale, translation)
            for point in polygon
        ]
        count = len(transformed)
        for index in range(count):
            x0, y0 = transformed[index]
            x1, y1 = transformed[(index + 1) % count]
            if y0 == y1:
                continue
            if y0 < y1:
                edges.append((x0, y0, x1, y1, 1))
            else:
                edges.append((x1, y1, x0, y0, -1))

    mask = Image.new('L', (supersampled, supersampled), 0)
    draw = ImageDraw.Draw(mask)
    for row in range(supersampled):
        y = row + 0.5
        crossings: list[tuple[float, int]] = []
        for x0, y0, x1, y1, winding in edges:
            if y0 <= y < y1:
                t = (y - y0) / (y1 - y0)
                crossings.append((x0 + t * (x1 - x0), winding))
        if not crossings:
            continue
        crossings.sort(key=lambda entry: entry[0])
        winding = 0
        for index in range(len(crossings) - 1):
            winding += crossings[index][1]
            if winding != 0:
                start_x = crossings[index][0]
                end_x = crossings[index + 1][0]
                if end_x > start_x:
                    draw.line([(start_x, row), (end_x, row)], fill=255)
    return mask.resize((size, size), Image.Resampling.LANCZOS)


def render_icon(size: int = BASE_SIZE, *, rounded: bool = True) -> Image.Image:
    """渲染一张方形图标：Material Pink 100 浅粉纯色底 + 白色旋转图形。"""
    background = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(background)
    if rounded:
        draw.rounded_rectangle(
            [0, 0, size - 1, size - 1],
            radius=round(size * CORNER_RADIUS_RATIO),
            fill=BACKGROUND + (255,),
        )
    else:
        draw.rectangle([0, 0, size, size], fill=BACKGROUND + (255,))

    glyph = Image.new('RGBA', (size, size), WHITE)
    glyph.putalpha(_glyph_alpha(size, SQUARE_GLYPH_FRACTION))
    background.alpha_composite(glyph)
    return background


# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------


def _save(image: Image.Image, path: Path, *, rgb: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    target = image.convert('RGB') if rgb else image
    target.save(path, 'PNG')
    print(f'  ✓ {path.relative_to(ROOT)}  ({path.stat().st_size:,} bytes)')


def _write_vector(path: Path, template: str, path_data: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(template.format(path_data=path_data), encoding='utf-8')
    print(f'  ✓ {path.relative_to(ROOT)}  ({path.stat().st_size:,} bytes)')


def main() -> None:
    print('生成 Kikoe 应用图标（Material Symbols earbuds / 顺时针 45° / 浅粉底 Material You）…')

    rounded_master = render_icon(rounded=True)
    square_master = render_icon(rounded=False)

    # 0) Android 颜色资源：自适应图标背景色 / 启动画面底色（与常量同源）。
    write_colors_xml(ROOT / 'android/app/src/main/res/values/colors.xml')

    # 1) 主图标（1024，Material You 圆角方形）
    _save(rounded_master, ROOT / 'assets/icon/app_icon.png')

    # 2) Android 旧版启动图标（48~192，圆角烘焙）
    for density, size in ANDROID_LEGACY_SIZES.items():
        resized = rounded_master.resize((size, size), Image.Resampling.LANCZOS)
        _save(
            resized,
            ROOT / 'android/app/src/main/res' / f'mipmap-{density}' / 'ic_launcher.png',
        )

    # 3) Android 自适应图标：前景 / monochrome 矢量（纯色背景见 colors.xml）
    path_data = vector_path_data()
    drawable_dir = ROOT / 'android/app/src/main/res/drawable'
    _write_vector(drawable_dir / 'ic_launcher_foreground.xml', _FOREGROUND_TEMPLATE,
                  path_data)
    _write_vector(drawable_dir / 'ic_launcher_monochrome.xml', _MONOCHROME_TEMPLATE,
                  path_data)

    # 4) iOS AppIcon（全尺寸，无 alpha → RGB）
    ios_dir = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for filename, size in IOS_ICON_SIZES.items():
        resized = square_master.resize((size, size), Image.Resampling.LANCZOS)
        _save(resized, ios_dir / filename, rgb=True)

    # 5) Windows ICO（多尺寸，含 256 大图标）
    ico_path = ROOT / 'windows/runner/resources/app_icon.ico'
    ico_path.parent.mkdir(parents=True, exist_ok=True)
    rounded_master.save(ico_path, format='ICO', sizes=WINDOWS_ICO_SIZES)
    print(f'  ✓ {ico_path.relative_to(ROOT)}  ({ico_path.stat().st_size:,} bytes)')

    print('完成：Android（自适应矢量 + 旧版）/ iOS / Windows / assets 图标已生成。')


if __name__ == '__main__':
    main()
