#!/usr/bin/env python3
"""Сплошная сверка Flutter с донором на Swift: ни один файл не остаётся без вердикта.

    audit.py                      сколько проверено и что осталось, по частям
    audit.py next [часть] [N]     следующие непроверенные файлы с подсказками машины
    audit.py mark ФАЙЛ iOS Android «пояснение»    записать вердикт
    audit.py gaps                 всё, чего во Flutter ещё нет
    audit.py --check              для проверок: код 1, если у проверенного файла донор изменился или пропал

Вердикты: есть, частично, нет, ненужно. Кроме «есть», каждый требует пояснения. Запись хранит отпечаток
кода донора: изменился код — вердикт больше не считается, файл надо прочитать заново.
"""
import collections
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import donor  # noqa: E402

LEDGER = pathlib.Path(__file__).with_name("ledger.tsv")
VERDICTS = ("есть", "частично", "нет", "ненужно")


def load():
    rows = [line.split("\t") for line in LEDGER.read_text(encoding="utf-8").splitlines()] if LEDGER.exists() else []
    return {row[0]: row[1:] for row in rows if len(row) == 5}


def save(ledger):
    LEDGER.write_text("".join("\t".join([path, *row]) + "\n" for path, row in sorted(ledger.items())), encoding="utf-8")


def part(path):
    pieces = path.replace("AxrTube/Sources/", "").split("/")
    return "/".join(pieces[:2]) if len(pieces) > 2 else pieces[0]


def status(now, ledger):
    total, done = collections.Counter(), collections.Counter()
    for path, mark in now.items():
        total[part(path)] += 1
        done[part(path)] += path in ledger and ledger[path][0] == mark
    for name in sorted(total):
        print(f"{'✓' if done[name] == total[name] else ' '} {name}: {done[name]} из {total[name]}")
    print(f"Проверено файлов донора: {sum(done.values())} из {sum(total.values())}")


def ahead(now, ledger, only="", count=10):
    waiting = [path for path in now if (path not in ledger or ledger[path][0] != now[path]) and only in path][: int(count)]
    twins = {system: donor.twin_code(system) for system in donor.NATIVE}
    for path in waiting:
        print("\n" + path + ("  (донор изменился)" if path in ledger else ""))
        found = donor.clues(path, twins)
        for kind in ("слова", "функции", "числа"):
            ios, android = found["ios"][kind], found["android"][kind]
            both = [item for item in ios if item in android]
            for title, items in (("", both), (" только iPhone", [i for i in ios if i not in both]), (" только Android", [i for i in android if i not in both])):
                if items:
                    print(f"  нет{title}, {kind}: {', '.join(items)}")


def mark(now, ledger, path, ios, android, note=""):
    if path not in now:
        sys.exit(f"Нет такого файла донора: {path}")
    if {ios, android} - set(VERDICTS):
        sys.exit(f"Вердикт бывает только таким: {', '.join(VERDICTS)}")
    if {ios, android} != {"есть"} and not note.strip():
        sys.exit("Нужно пояснение: чего именно нет и почему")
    ledger[path] = [now[path], ios, android, " ".join(note.split())]
    save(ledger)


def gaps(ledger):
    for path, (_, ios, android, note) in sorted(ledger.items()):
        if {ios, android} & {"частично", "нет"}:
            print(f"{path}\n  iPhone: {ios}, Android: {android}. {note}")


def check(now, ledger):
    stale = [path for path, row in ledger.items() if now.get(path) != row[0]]
    for path in stale:
        print(f"Донор изменился после проверки, сверить заново: {path}" if path in now else f"Файла донора больше нет: {path}")
    print(f"Сплошная сверка: {len(ledger) - len(stale)} из {len(now)} файлов донора")
    return 1 if stale else 0


def main(words):
    now, ledger = donor.donor(), load()
    match words:
        case []:
            status(now, ledger)
        case ["next", *rest]:
            ahead(now, ledger, *rest)
        case ["mark", *rest] if len(rest) in (3, 4):
            mark(now, ledger, *rest)
        case ["gaps"]:
            gaps(ledger)
        case ["--check"]:
            sys.exit(check(now, ledger))
        case _:
            sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
