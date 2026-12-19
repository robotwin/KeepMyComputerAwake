#!/usr/bin/env python3
"""由 Resources/icon-source.png 生成 macOS 用的 KeepAwake.iconset / KeepAwake.icns。

用法：
    python3 Scripts/make-iconset.py

产物：
    Resources/KeepAwake.iconset/   10 个标准尺寸的 PNG
    Resources/KeepAwake.icns        由 iconutil 打包（macOS 自带）

设计约定：
- 源图已是「橙色 #F39700 + 透明背景」，无需抠图。
- 先按 alpha 通道裁到内容边界，再居中放进正方形画布；
  内容占画布的比例由 CONTENT_RATIO 控制（留出 macOS 习惯的呼吸位）。
"""

import os
import shutil
import subprocess
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Resources", "icon-source.png")
ICONSET = os.path.join(ROOT, "Resources", "KeepAwake.iconset")
ICNS = os.path.join(ROOT, "Resources", "KeepAwake.icns")

# 内容占整张画布的比例；剩余部分为透明留白。
CONTENT_RATIO = 0.88

# (文件名, 像素尺寸) —— macOS iconset 的标准十件套。
REQUIRED = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]


def main() -> int:
    if not os.path.exists(SOURCE):
        print(f"缺少源图：{SOURCE}", file=sys.stderr)
        return 1

    source = Image.open(SOURCE).convert("RGBA")

    # 裁到实际内容（去掉四周的透明留白），否则 logo 在图标里会显得偏小。
    bbox = source.getchannel("A").getbbox()
    if bbox is None:
        print("源图全透明，没有可用内容", file=sys.stderr)
        return 1
    content = source.crop(bbox)

    if os.path.isdir(ICONSET):
        shutil.rmtree(ICONSET)
    os.makedirs(ICONSET)

    for name, size in REQUIRED:
        inner = int(round(size * CONTENT_RATIO))
        scale = inner / max(content.size)
        resized = content.resize(
            (max(1, round(content.width * scale)), max(1, round(content.height * scale))),
            Image.LANCZOS,
        )

        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        canvas.alpha_composite(
            resized,
            ((size - resized.width) // 2, (size - resized.height) // 2),
        )
        canvas.save(os.path.join(ICONSET, name))

    print(f"已生成 {len(REQUIRED)} 个尺寸 → {ICONSET}")

    if os.path.exists(ICNS):
        os.remove(ICNS)
    result = subprocess.run(
        ["iconutil", "-c", "icns", ICONSET, "-o", ICNS],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        print(f"iconutil 失败：{result.stderr}", file=sys.stderr)
        return result.returncode

    print(f"已打包 → {ICNS}（{os.path.getsize(ICNS)} 字节）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
