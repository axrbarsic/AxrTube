#!/usr/bin/env python3
"""Кладёт в приложение его собственный код для вида «Код»: pack_code.py <файл назначения>."""
import pathlib, sys, zlib

root = pathlib.Path(__file__).resolve().parent.parent
folders = ["AxrTube/Sources", "AxrTubeApp/Sources", "AxrTubeApp/Widget", "AxrTubeApp/ShareExtension"]
files = sorted(path for folder in folders for path in (root / folder).rglob("*.swift"))

def text(path):
    # Ключи в приложении открытые, но на экране им делать нечего.
    lines = [line.rstrip() for line in path.read_text(encoding="utf-8").splitlines() if "AIza" not in line and "gitleaks" not in line]
    return "\x01" + path.name + "\n" + "\n".join(lines) + "\n"

packer = zlib.compressobj(9, zlib.DEFLATED, -15)
packed = packer.compress("".join(map(text, files)).encode()) + packer.flush()
target = pathlib.Path(sys.argv[1])
target.parent.mkdir(parents=True, exist_ok=True)
target.write_bytes(packed)
print(f"{len(files)} файлов, {len(packed) // 1024} КБ")
