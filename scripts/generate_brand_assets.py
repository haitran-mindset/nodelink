#!/usr/bin/env python3
"""Render the original Material hub logo into launcher assets. Requires Flutter, macOS Swift and Pillow."""
from pathlib import Path
import json
import shutil
import subprocess

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SIZE = 1024
SCALE = 4
BLUE = '#3D5AFE'
FLUTTER_ROOT = Path(shutil.which('flutter')).resolve().parent.parent
FONT = FLUTTER_ROOT / 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'


def render(round_background=False):
    mode = 'RGBA' if round_background else 'RGB'
    canvas = Image.new(mode, (SIZE * SCALE, SIZE * SCALE), (0, 0, 0, 0) if round_background else BLUE)
    draw = ImageDraw.Draw(canvas)
    if round_background:
        draw.ellipse((0, 0, SIZE * SCALE - 1, SIZE * SCALE - 1), fill=BLUE)
    glyph = chr(0xf0335)
    # Fit the original Material icon into the same safe bounds as the vector.
    font = ImageFont.truetype(str(FONT), SIZE * SCALE)
    left, top, right, bottom = draw.textbbox((0, 0), glyph, font=font)
    font = ImageFont.truetype(str(FONT), round(SIZE * SCALE * (560 * SCALE) / max(right-left, bottom-top)))
    left, top, right, bottom = draw.textbbox((0, 0), glyph, font=font)
    draw.text(((SIZE * SCALE - (right-left)) / 2 - left, (SIZE * SCALE - (bottom-top)) / 2 - top), glyph, fill='white', font=font)
    return canvas


def save_png(canvas, path, pixels):
    path.parent.mkdir(parents=True, exist_ok=True)
    canvas.resize((pixels, pixels), Image.Resampling.LANCZOS).save(path, optimize=True)


def main():
    brand = ROOT / 'assets/branding'
    brand.mkdir(parents=True, exist_ok=True)
    vector_path = subprocess.check_output(['swift', str(ROOT / 'scripts/export_hub_path.swift'), str(FONT)], text=True).strip()
    (brand / 'nodelink.svg').write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
        f'<rect width="1024" height="1024" fill="{BLUE}"/>'
        f'<path d="{vector_path}" fill="white"/></svg>\n'
    )
    square = render()
    rounded = render(round_background=True)
    save_png(square, brand / 'nodelink.png', SIZE)
    res = ROOT / 'android/app/src/main/res'
    for density, pixels in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        save_png(square, res / f'mipmap-{density}/ic_launcher.png', pixels)
        save_png(rounded, res / f'mipmap-{density}/ic_launcher_round.png', pixels)
    drawable = res / 'drawable/nodelink_launcher_foreground.xml'
    drawable.write_text('<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="1024" android:viewportHeight="1024"><path android:fillColor="#FFFFFFFF" android:pathData="' + vector_path + '"/></vector>\n')
    (res / 'values/nodelink_colors.xml').write_text(f'<resources><color name="nodelink_launcher_background">{BLUE}</color></resources>\n')
    for version in [26, 33]:
        folder = res / f'mipmap-anydpi-v{version}'
        folder.mkdir(parents=True, exist_ok=True)
        mono = '<monochrome android:drawable="@drawable/nodelink_launcher_foreground"/>' if version == 33 else ''
        xml = '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/nodelink_launcher_background"/><foreground android:drawable="@drawable/nodelink_launcher_foreground"/>' + mono + '</adaptive-icon>\n'
        for name in ['ic_launcher', 'ic_launcher_round']:
            (folder / f'{name}.xml').write_text(xml)
    catalog = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for entry in json.loads((catalog / 'Contents.json').read_text())['images']:
        if 'filename' in entry:
            pixels = round(float(entry['size'].split('x')[0]) * float(entry['scale'].removesuffix('x')))
            save_png(square, catalog / entry['filename'], pixels)
    print('Generated nodelink SVG/PNG, Android legacy/adaptive/themed and iOS icons.')


if __name__ == '__main__':
    main()
