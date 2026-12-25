#!/usr/bin/env python3
"""Сводка по журналу AxrTube: что ломалось, как часто и что было перед каждой ошибкой.

    Tools/journal_report.py <папка журнала> [дней]
"""
import collections
import datetime
import json
import pathlib
import re
import sys
import zlib

SEEN = ("Promise", "Sense", "Fact")
BEFORE = 12  # сколько записей перед ошибкой показать


def read(folder, days):
    since = (datetime.date.today() - datetime.timedelta(days=days - 1)).isoformat()
    records = []
    for path in sorted([*folder.rglob("*.jsonl"), *folder.rglob("*.jsonl.z"), *folder.rglob("AxrTube-journal*.txt")]):
        if path.name[:10] < since:
            continue
        data = path.read_bytes()
        if path.suffix == ".z":
            data = zlib.decompress(data, -15)  # iPhone сжимает без заголовка
        for line in data.decode(errors="replace").splitlines():
            try:
                record = json.loads(line)
                record["at"] = datetime.datetime.fromisoformat(record["at"].replace("Z", "+00:00")).astimezone()
                records.append(record)
            except (ValueError, KeyError, TypeError):
                continue  # строка оборвана сбоем
    return sorted(records, key=lambda r: r["at"]), since


def kind(record):
    """Одинаковые ошибки с разными числами и роликами считаются вместе."""
    # После черты идёт снимок состояния: он каждый раз свой.
    text = record["text"].split(" | ")[0]
    text = re.sub(r"\b(?=[\w-]*[\dA-Z_-])[\w-]{11}\b", "<ролик>", text)
    return record["area"], re.sub(r"(?<!ответ )(?<!HTTP )\b\d+([.,]\d+)?", "N", text)


def show(record):
    more = f" (ещё {record['times']})" if record.get("times") else ""
    return f"{record['at']:%d.%m %H:%M:%S} {record['level']:6} {record['area']}: {record['text']}{more}"


def main():
    folder, days = pathlib.Path(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 1
    records, since = read(folder, days)
    print(f"Записей с {since}: {len(records)}")
    groups = collections.defaultdict(list)
    for place, record in enumerate(records):
        if record["level"] != "notice":
            groups[kind(record)].append(place)
    counts = {key: sum(records[p].get("times") or 1 for p in places) for key, places in groups.items()}
    # Сначала то, что заметил бы человек: невыполненные обещания, беда на экране, необычная медлительность.
    for key in sorted(groups, key=lambda k: (k[0] not in SEEN, -counts[k])):
        place = groups[key][-1]
        print(f"\n== {counts[key]} × {key[0]}: {key[1]}")
        for record in records[max(0, place - BEFORE):place + 1]:
            print("  ", show(record))
    if not groups:
        print("Ошибок нет")
    reports = sorted(p for p in [*folder.rglob("*.json"), *folder.rglob("*.json.z")] if p.name[:10] >= since)
    if reports:
        print("\nОтчёты iOS:", *reports, sep="\n  ")


if __name__ == "__main__":
    main()
