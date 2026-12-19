#!/usr/bin/env python3
"""打包 Windows 11 交接包为 ZIP。

与 make-app.sh / make-dmg.sh 同一层的打包脚本，作用是把
`dist/KeepAwake-Windows-Handoff/` 打成可直接拷到 Windows 机器的 ZIP。

刻意用 Python zipfile 而不是 macOS 自带的 `zip -r`：
  1. `zip -r -X` 不设置通用位标志 bit 11（UTF-8 标志），中文文件名在
     Windows 资源管理器 / 7-Zip 里会按 CP437 显示成乱码；
     zipfile 会自动为非 ASCII 名字设置 0x0800。
  2. 目录条目必须写成 STORED + 名字以 "/" 结尾 + external_attr 含 S_IFDIR，
     否则在 Windows 上解压报 "Not a directory"。
  3. 文件必须用 DEFLATED（ZipFile.write 默认存成 STORED，不压缩）。

用法:
    python3 Scripts/make-handoff-zip.py
输出:
    dist/KeepAwake-Windows-1.1.0-Handoff.zip
"""

from __future__ import annotations

import hashlib
import pathlib
import stat
import sys
import zipfile

REPO = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = REPO / "dist" / "KeepAwake-Windows-Handoff"
OUT_ZIP = REPO / "dist" / "KeepAwake-Windows-1.1.0-Handoff.zip"

# 顶层目录名：ZIP 解压后是一个同名文件夹，不是一堆散文件。
TOP = "KeepAwake-Windows-Handoff"

SKIP_DIRS = {".git", ".DS_Store", "__MACOSX", ".build", "bin", "obj"}
SKIP_SUFFIX = {".DS_Store", ".zip", ".dmg"}

# 需要放进包里的文件类型白名单之外的一切都不该出现，显式拒绝。
ALLOWED_SUFFIX = {
    ".md", ".html", ".png", ".icns", ".ico", ".py", ".sh",
    ".cs", ".csproj", ".swift", ".xml", ".json", ".txt", ".md",
}


def iter_files(root: pathlib.Path):
    for p in sorted(root.rglob("*")):
        rel = p.relative_to(root)
        if any(part in SKIP_DIRS for part in rel.parts):
            continue
        if p.name in SKIP_DIRS or p.suffix in SKIP_SUFFIX:
            continue
        if p.is_dir():
            continue
        yield p, rel


def add_dir(zf: zipfile.ZipFile, arcname: str) -> None:
    info = zipfile.ZipInfo(arcname + "/")
    info.compress_type = zipfile.ZIP_STORED
    info.external_attr = ((stat.S_IFDIR | 0o755) << 16) | 0x10
    zf.writestr(info, b"")


def add_file(zf: zipfile.ZipFile, path: pathlib.Path, arcname: str) -> None:
    data = path.read_bytes()
    mode = path.stat().st_mode
    info = zipfile.ZipInfo(arcname)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = (mode & 0xFFFF) << 16
    info.file_size = len(data)
    zf.writestr(info, data)


def main() -> int:
    if not SRC_DIR.is_dir():
        print(f"FAIL: 源目录不存在: {SRC_DIR}")
        return 1

    files = list(iter_files(SRC_DIR))
    if not files:
        print(f"FAIL: 源目录为空: {SRC_DIR}")
        return 1

    # 白名单检查：不该混进来的东西（可执行位脚本之外的二进制、系统文件）
    for p, rel in files:
        if p.suffix and p.suffix.lower() not in ALLOWED_SUFFIX:
            print(f"FAIL: 不该出现在交接包里的文件类型: {rel}")
            return 1
        # 文件名必须全 ASCII：Windows 侧解压工具对非 ASCII 名的处理并不统一
        # （macOS 自带的 Info-ZIP 6.00 就不认 UTF-8 标志位，会显示成乱码），
        # 冒名收益几乎为零，直接消除这个风险。
        if not rel.as_posix().isascii():
            print(f"FAIL: 文件名含非 ASCII 字符，请改成 ASCII: {rel}")
            return 1

    OUT_ZIP.parent.mkdir(parents=True, exist_ok=True)
    if OUT_ZIP.exists():
        OUT_ZIP.unlink()

    with zipfile.ZipFile(OUT_ZIP, "w", zipfile.ZIP_DEFLATED) as zf:
        # 显式记录所有目录条目，保证 Windows 解压出目录结构
        seen_dirs = {""}
        for _, rel in files:
            for parent in rel.parents:
                key = str(parent)
                if key not in seen_dirs:
                    seen_dirs.add(key)
                    add_dir(zf, f"{TOP}/{key}".replace("//", "/"))
        for p, rel in files:
            arc = f"{TOP}/{rel.as_posix()}"
            add_file(zf, p, arc)

    # 自检：能否用 zipfile 读回、UTF-8 标志、目录条目、文件数
    with zipfile.ZipFile(OUT_ZIP) as zf:
        names = zf.namelist()
        bad = zf.testzip()
        if bad is not None:
            print(f"FAIL: zip 完整性检查失败，首个坏文件: {bad}")
            return 1
        # 通用位标志 bit 11 (0x0800) 只对非 ASCII 文件名有意义：
        # ASCII 名保持 0 是规范允许的；非 ASCII 名必须带标志，
        # 否则 Windows 资源管理器 / 7-Zip 会按 CP437 显示成乱码。
        for info in zf.infolist():
            needs_utf8 = not info.filename.isascii()
            has_utf8 = bool(info.flag_bits & 0x0800)
            if needs_utf8 and not has_utf8:
                print(f"FAIL: 非 ASCII 文件名缺少 UTF-8 标志位: {info.filename}")
                return 1
        utf8_entries = [i.filename for i in zf.infolist() if i.flag_bits & 0x0800]
        dir_entries = [n for n in names if n.endswith("/")]
        file_entries = [n for n in names if not n.endswith("/")]
        if len(file_entries) != len(files):
            print(f"FAIL: 文件数不符: zip 内 {len(file_entries)} vs 源 {len(files)}")
            return 1
        for info in zf.infolist():
            if info.filename.endswith("/"):
                if not (info.external_attr >> 16) & stat.S_IFDIR:
                    print(f"FAIL: 目录条目缺少 S_IFDIR: {info.filename}")
                    return 1

    size = OUT_ZIP.stat().st_size
    sha = hashlib.sha256(OUT_ZIP.read_bytes()).hexdigest()
    print(f"OK: {OUT_ZIP}")
    print(f"    顶层目录: {TOP}/")
    print(f"    文件条目: {len(files)}   目录条目: {len(dir_entries)}")
    print(f"    带 UTF-8 标志的条目 ({len(utf8_entries)}): {utf8_entries}")
    print(f"    字节数: {size}")
    print(f"    sha256: {sha}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
