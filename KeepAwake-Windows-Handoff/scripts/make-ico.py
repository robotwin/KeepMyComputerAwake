#!/usr/bin/env python3
"""由同一份源图生成 Windows 需要的 .ico。

用法：
    python3 windows/Scripts/make-ico.py      # 在 macOS 版仓库里
    python  scripts/make-ico.py              # 在交接包根目录下

产物：
    KeepAwake.ico        exe 图标（橙色原色）
    tray-idle.ico        托盘·空闲（系统灰）
    tray-active.ico      托盘·激活（品牌橙）

与 macOS 版的对应关系：
    macOS 菜单栏用 SF Symbol 的空心/实心两态区分空闲与激活；
    Windows 托盘没有 template 机制，改用「系统灰 / 品牌橙」两色区分，
    形状与配色保持一致。

★ 关键陷阱：必须自己合成正方形画布，不能把裁好的内容直接丢给 Pillow。
    源图是「戴帽子的豆子」，高 > 宽（alpha 包围盒 1308x1554）。
    Pillow 的 ICO writer 内部用 thumbnail() 等比缩放，直接喂非方形内容
    会产出 13x16 / 215x256 这种**非方形条目**——Windows 画出来图标被横向
    压扁、比同尺寸图标小一圈，Explorer 大图标视图尤其明显。
    正确做法与 macOS 侧 Scripts/make-iconset.py 一致：裁到内容后，
    按每个目标尺寸**单独渲染**一张正方形画布（内容等比缩放后居中，
    四周留 CONTENT_RATIO 的透明边）。

    为什么逐尺寸单独渲染而不是从 256 一路降采样：
    16x16 是标题栏 / 浏览器标签页用的尺寸，从大图一路降采样会糊成一团；
    每个尺寸都从源图重新渲染，边缘才干净。

依赖：Python 3 + Pillow（`pip install pillow`）。
"""

import pathlib
import struct
import sys

from PIL import Image

# 内容占正方形画布的比例；与 macOS 侧 Scripts/make-iconset.py 保持一致。
CONTENT_RATIO = 0.88

# 托盘常用尺寸（Windows 会按 DPI 缩放，给足 16/20/24/32 即可清晰）。
TRAY_SIZES = [16, 20, 24, 32, 48, 64, 128, 256]
APP_SIZES = [16, 24, 32, 48, 64, 128, 256]

IDLE_GRAY = (142, 142, 147)   # macOS 系统灰


def find_root():
    """向上找同时含源图的目录：交接包根 或 macOS 仓库根。"""
    here = pathlib.Path(__file__).resolve().parent
    for cand in (here.parent, here.parent.parent):
        for rel in ("assets/icon-source.png", "Resources/icon-source.png"):
            if (cand / rel).exists():
                return cand, cand / rel
    raise SystemExit(
        "找不到源图 icon-source.png，已尝试：\n  %s"
        % "\n  ".join(
            str(c / r)
            for c in (here.parent, here.parent.parent)
            for r in ("assets/icon-source.png", "Resources/icon-source.png")
        )
    )


def pick_out_dir(root: pathlib.Path, source: pathlib.Path) -> pathlib.Path:
    """输出目录：优先已存在的约定目录；都没有就按源图位置推断。"""
    for rel in ("assets", "KeepAwake.App/Resources", "windows/KeepAwake.App/Resources"):
        cand = root / rel
        if cand.is_dir():
            return cand
    # 全新工程：源图在 assets/ 就写 assets/，否则写 KeepAwake.App/Resources/
    if source.parent.name == "assets":
        return root / "assets"
    return root / "KeepAwake.App" / "Resources"


def recolor(image: Image.Image, rgb) -> Image.Image:
    """把不透明像素整体染成指定颜色，保留 alpha（抗锯齿边缘不受影响）。"""
    alpha = image.getchannel("A")
    solid = Image.new("RGB", image.size, rgb)
    out = Image.new("RGBA", image.size)
    out.paste(solid, (0, 0), alpha)
    return out


def square_frames(content: Image.Image, sizes) -> list:
    """为每个目标尺寸渲染一张正方形画布（内容等比缩放后居中）。"""
    frames = []
    for size in sorted(sizes):
        inner = int(round(size * CONTENT_RATIO))
        scale = inner / max(content.size)
        resized = content.resize(
            (
                max(1, round(content.width * scale)),
                max(1, round(content.height * scale)),
            ),
            Image.LANCZOS,
        )
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        canvas.alpha_composite(
            resized,
            ((size - resized.width) // 2, (size - resized.height) // 2),
        )
        frames.append(canvas)
    return frames


def save_ico(content: Image.Image, path: pathlib.Path, sizes) -> None:
    """写多尺寸 .ico。

    主图用最大的那张（Pillow 用主图尺寸决定允许的尺寸上限），
    其余尺寸用 append_images 原样提供，Pillow 不会重新降采样。
    """
    frames = square_frames(content, sizes)
    primary = frames[-1]
    primary.save(
        path,
        format="ICO",
        sizes=[(s, s) for s in sorted(sizes)],
        append_images=frames[:-1],
    )


def verify_ico(path: pathlib.Path, sizes) -> None:
    """自检：每个条目必须正好是 N x N，且尺寸集合完全匹配。"""
    data = path.read_bytes()
    count = struct.unpack("<H", data[4:6])[0]
    got = []
    for i in range(count):
        entry = 6 + 16 * i
        w, h = data[entry], data[entry + 1]
        got.append((w or 256, h or 256))
    want = [(s, s) for s in sorted(sizes)]
    if got != want:
        raise SystemExit("自检失败 %s: 条目 %s != 期望 %s" % (path.name, got, want))
    if count != len(want):
        raise SystemExit("自检失败 %s: 条目数 %d != %d" % (path.name, count, len(want)))


def main() -> int:
    root, source_path = find_root()
    out_dir = pick_out_dir(root, source_path)
    out_dir.mkdir(parents=True, exist_ok=True)

    source = Image.open(source_path).convert("RGBA")
    bbox = source.getchannel("A").getbbox()
    if bbox is None:
        print("源图全透明，没有可用内容", file=sys.stderr)
        return 1
    content = source.crop(bbox)
    print("源图 %s" % source_path)
    print(
        "  内容边界 %s -> %dx%d (宽高比 %.4f)"
        % (bbox, content.width, content.height, content.width / content.height)
    )
    print("输出目录 %s" % out_dir)

    save_ico(content, out_dir / "KeepAwake.ico", APP_SIZES)
    save_ico(recolor(content, IDLE_GRAY), out_dir / "tray-idle.ico", TRAY_SIZES)
    save_ico(content, out_dir / "tray-active.ico", TRAY_SIZES)

    for name, sizes in (
        ("KeepAwake.ico", APP_SIZES),
        ("tray-idle.ico", TRAY_SIZES),
        ("tray-active.ico", TRAY_SIZES),
    ):
        path = out_dir / name
        verify_ico(path, sizes)
        print(
            "  %-20s %8d 字节  条目 %s  自检通过"
            % (name, path.stat().st_size, sorted(sizes))
        )
    print("完成 → %s" % out_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
