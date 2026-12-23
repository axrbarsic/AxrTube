#!/usr/bin/env python3
"""Страж размера: новый файл Swift не длиннее 400 строк, старые длинные только сокращаются.

check_file_size.py            проверить
check_file_size.py --lower    записать уменьшившиеся размеры в baseline (поднять нельзя)
"""
import pathlib
import subprocess
import sys

LIMIT = 400
ROOT = pathlib.Path(__file__).resolve().parent.parent
BASELINE = ROOT / "Tools" / "file_size_baseline.txt"


def current():
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "*.swift"],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout.split("\0")
    paths = [p for p in set(listed) if p and (ROOT / p).is_file()]
    return {p: (ROOT / p).read_bytes().count(b"\n") for p in paths}


def main():
    sizes = current()
    first = not BASELINE.exists()
    allowed = {}
    if not first:
        for line in BASELINE.read_text().splitlines():
            count, path = line.split(" ", 1)
            allowed[path] = int(count)
    bad = [] if first else [
        f"{path}: {count} строк, разрешено {allowed.get(path, LIMIT)}"
        for path, count in sorted(sizes.items()) if count > max(allowed.get(path, 0), LIMIT)
    ]
    if bad:
        print("Файлы больше допустимого размера:\n" + "\n".join(bad))
        return 1
    if first or "--lower" in sys.argv:
        kept = sorted((p, n) for p, n in sizes.items() if n > LIMIT)
        BASELINE.write_text("".join(f"{n} {p}\n" for p, n in kept))
    print(f"Размер файлов в норме, длинных осталось {sum(n > LIMIT for n in sizes.values())}")
    return 0


sys.exit(main())
