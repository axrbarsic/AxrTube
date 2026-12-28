#!/usr/bin/env python3
"""Сверяет готовые движки из engines.json с последними выпусками. Сам ничего не меняет.

Код возврата: 0 — всё свежее, 1 — есть новое, 2 — версия в проекте разошлась со списком или источник не ответил.
"""
import json
import re
import sys
import urllib.request
import xml.etree.ElementTree as xml
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINES = Path(__file__).with_name("engines.json")


def order(version: str) -> tuple[int, ...]:
    """1.10.2 новее 1.9.0. Хеши сборок в счёт не идут."""
    main = re.match(r"[0-9.]+(?:[+-][0-9]{1,4}(?![0-9a-f]))?", version)
    return tuple(int(part) for part in re.findall(r"[0-9]+", main.group() if main else version))


def is_final(version: str) -> bool:
    return not re.search(r"alpha|beta|rc|dev|snapshot", version, re.IGNORECASE)


def load(link: str) -> bytes:
    request = urllib.request.Request(link, headers={"User-Agent": "engine-check"})
    with urllib.request.urlopen(request, timeout=20) as answer:
        return answer.read()


def versions(source: dict) -> list[str]:
    if "github" in source:
        name = json.loads(load(f"https://api.github.com/repos/{source['github']}/releases/latest"))["tag_name"]
        return [name.removeprefix("v")]
    if "folder" in source:
        return re.findall(source["file"], load(source["folder"]).decode("utf-8", "replace"))
    if "google" in source:
        group = source["google"]
        page = xml.fromstring(load(f"https://dl.google.com/dl/android/maven2/{group.replace('.', '/')}/group-index.xml"))
        return page.find(source["name"]).get("versions").split(",")
    page = xml.fromstring(load(f"https://repo1.maven.org/maven2/{source['maven']}/maven-metadata.xml"))
    return [one.text for one in page.iter("version")]


def check(item: tuple[str, dict]) -> tuple[int, str]:
    name, engine = item
    now = engine["version"]
    if place := engine.get("place"):
        if now not in (ROOT / place).read_text():
            return 2, f"{name}: в {place} другая версия, а в списке {now}"
    try:
        newest = max(filter(is_final, versions(engine["latest"])), key=order)
    except Exception as error:  # noqa: BLE001 — один молчащий сервер не должен скрыть остальные
        return 2, f"{name}: источник не ответил ({error})"
    if order(newest) > order(now):
        return 1, f"{name}: есть {newest}, стоит {now} — {engine['about']}"
    return 0, f"{name}: {now}, свежее нет"


def main() -> int:
    engines = json.loads(ENGINES.read_text())
    with ThreadPoolExecutor() as pool:
        answers = list(pool.map(check, engines.items()))
    for _, line in answers:
        print(line)
    return max(code for code, _ in answers)


if __name__ == "__main__":
    sys.exit(main())
