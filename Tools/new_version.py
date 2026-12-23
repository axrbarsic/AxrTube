#!/usr/bin/env python3
"""Новая версия AxrTube: одно число, плюс один перед каждой установкой на iPhone.

new_version.py          поднять номер в проекте, CHANGELOG и README
new_version.py --show   показать текущий номер

После установки поставить метку на тот же коммит: git tag vN && git push origin vN
"""
import datetime
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROJECT = ROOT / "AxrTubeApp/Config/Shared.xcconfig"
MONTHS = "января февраля марта апреля мая июня июля августа сентября октября ноября декабря".split()
UNRELEASED = "## Не выпущено\n"


def main():
    project = PROJECT.read_text()
    builds = {int(n) for n in re.findall(r"CURRENT_PROJECT_VERSION = (\d+)", project)}
    if len(builds) != 1:
        sys.exit(f"В проекте разные номера: {sorted(builds)}")
    current = builds.pop()
    if "--show" in sys.argv:
        print(current)
        return
    changelog = (ROOT / "CHANGELOG.md").read_text()
    if changelog.count(UNRELEASED) != 1:
        sys.exit("В CHANGELOG.md нужен ровно один раздел «Не выпущено»")
    before, rest = changelog.split(UNRELEASED)
    if not rest.split("\n## ")[0].strip():
        sys.exit("Раздел «Не выпущено» пуст: описать изменения и повторить")
    new = current + 1
    today = datetime.date.today()
    title = f"## Версия {new}, {today.day} {MONTHS[today.month - 1]} {today.year}\n"
    project = re.sub(r"CURRENT_PROJECT_VERSION = \d+", f"CURRENT_PROJECT_VERSION = {new}", project)
    project = re.sub(r"MARKETING_VERSION = [\d.]+", f"MARKETING_VERSION = {new}", project)
    readme = ROOT / "README.md"
    text, found = re.subn(r"<!--версия-->.*?<!--/версия-->", f"<!--версия-->{new}<!--/версия-->", readme.read_text())
    if not found:
        sys.exit("В README.md нет метки <!--версия-->")
    PROJECT.write_text(project)
    (ROOT / "CHANGELOG.md").write_text(before + UNRELEASED + "\n" + title + rest)
    readme.write_text(text)
    print(new)


if __name__ == "__main__":
    main()
