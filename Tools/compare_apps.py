#!/usr/bin/env python3
"""Сравнивает журналы двух версий на одном телефоне: где Flutter медленнее, чаще отказывает или хуже рисует, чем Swift.

    Tools/compare_apps.py <журнал Swift> <журнал Flutter> [дней]
"""
import collections
import pathlib
import re
import statistics
import sys

from journal_report import kind, read

ENOUGH = 5  # по меньшему числу замеров судить нельзя
FACT = re.compile(r"\[fact\] (.+?): (?:(\d+) мс|отказ)")
FEED = re.compile(r"\[feed\] (\S+): (?:\d+ роликов за ([\d.]+) с|)")
FRAME = re.compile(r"\[?(?:effects?\]? )?(\w+):? (\d+) к/с")


def facts(records):
    """Дело → времена в мс; отказ — None."""
    found = collections.defaultdict(list)
    for record in records:
        if match := FACT.search(record["text"]):
            found[match[1]].append(int(match[2]) if match[2] else None)
        elif match := FEED.search(record["text"]):
            found[f"лента {match[1]}"].append(float(match[2]) * 1000 if match[2] else None)
    return found


def frames(records):
    found = collections.defaultdict(list)
    for record in records:
        if match := FRAME.search(record["text"]):
            found[match[1]].append(int(match[2]))
    return found


def problems(records):
    found = collections.Counter()
    for record in records:
        if record["level"] != "notice":
            found[kind(record)] += record.get("times") or 1
    return found


def compare(swift, flutter):
    """Строки «хуже эталона» и сводка по всем делам."""
    worse, table = [], []
    ours, theirs = facts(flutter), facts(swift)
    for name in sorted(set(ours) | set(theirs)):
        sides = []
        for times in (theirs.get(name, []), ours.get(name, [])):
            good = [time for time in times if time is not None]
            sides.append((statistics.median(good) if good else None, 1 - len(good) / len(times) if times else 0, len(times)))
        (was, refused, before), (now, refuses, after) = sides
        cell = lambda time, count: f"{time:.0f} мс ({count})" if time is not None else f"— ({count})"
        table.append(f"  {name}: Swift {cell(was, before)}, Flutter {cell(now, after)}")
        if min(before, after) < ENOUGH:
            continue
        if was is not None and now is not None and now > was * 1.5 and now > was + 300:
            worse.append(f"{name}: {now:.0f} мс против {was:.0f} мс")
        if refuses > refused + 0.1:
            worse.append(f"{name}: отказов {refuses:.0%} против {refused:.0%}")
    ours, theirs = frames(flutter), frames(swift)
    for name in sorted(set(ours) & set(theirs)):
        now, was = statistics.median(ours[name]), statistics.median(theirs[name])
        table.append(f"  эффект {name}: Swift {was:.0f} к/с, Flutter {now:.0f} к/с")
        if now < was - 5:
            worse.append(f"эффект {name}: {now:.0f} к/с против {was:.0f}")
    return worse, table


def main():
    days = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    (swift, _), (flutter, _) = (read(pathlib.Path(path), days) for path in sys.argv[1:3])
    if not swift or not flutter:
        print("Сравнивать не с чем: за эти дни работала только одна версия")
        return
    worse, table = compare(swift, flutter)
    print("Хуже эталона:" if worse else "Хуже эталона ничего не нашлось")
    for line in worse:
        print(f"  {line}")
    print("\nВсе замеры (медиана, в скобках сколько раз):", *table, sep="\n")
    ours, theirs = problems(flutter), problems(swift)
    only = [(count, key) for key, count in ours.items() if key not in theirs]
    if only:
        print("\nОшибки, которых в Swift нет:")
        for count, (area, text) in sorted(only, reverse=True):
            print(f"  {count} × {area}: {text[:160]}")


if __name__ == "__main__":
    main()
