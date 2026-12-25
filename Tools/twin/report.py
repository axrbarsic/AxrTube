#!/usr/bin/env python3
"""Отчёт о сверке: чем экраны Flutter отличаются от образца. Код 1, если появилось новое.

    Tools/twin/report.py <папка снимков> [файл отчёта.html]
    Tools/twin/report.py --test <папка снимков>     портит образец нарочно и проверяет, что порча замечена
"""
import base64
import copy
import html
import json
import pathlib
import subprocess
import sys

from match import compare

ROOT = pathlib.Path(__file__).resolve().parents[2]
KNOWN = ROOT / "contracts/screens_known.txt"
NAMES = {"ios": "iPhone", "android": "Android"}
WEIGHTS = {3: "важное", 2: "заметное", 1: "мелочь"}
STYLE = """:root{color-scheme:light dark}body{font:15px/1.45 -apple-system,system-ui,sans-serif;margin:24px auto;max-width:1180px;
padding:0 16px}section{display:grid;grid-template-columns:repeat(2,minmax(0,280px)) 1fr;gap:20px;margin:32px 0;align-items:start}
h2{grid-column:1/-1;margin:0}figure{margin:0}figure div{position:relative;overflow:hidden;border:1px solid #8886;border-radius:14px}
img{display:block;width:100%}i{position:absolute;border:1.5px solid;border-radius:3px;margin:-3px;padding:2px}
.w3{color:#d5202a}.w2{color:#c76a00}.w1{color:#3478c6}i b{position:absolute;right:-2px;top:-13px;font:bold 10px sans-serif;
background:#fff;border-radius:6px;padding:0 4px}li.k{opacity:.55}
@media(max-width:800px){section{grid-template-columns:1fr 1fr}section ol{grid-column:1/-1}}"""


def load(folder, name):
    file, seen = folder / f"{name}.json", folder / f"{name}.seen.json"
    return file.exists() and seen.exists() and json.loads(file.read_text()) | json.loads(seen.read_text())


def known():
    """Осознанные отличия: «система/экран: слова ⇒ причина». Звёздочка — все системы или экраны."""
    lines = KNOWN.read_text(encoding="utf-8").splitlines() if KNOWN.exists() else []
    return [line.partition(" ⇒ ")[::2] for line in lines if " ⇒ " in line and not line.startswith("#")]


def reason(system, screen, text, rules):
    for rule, why in rules:
        place, _, words = rule.partition(": ")
        where, _, name = place.partition("/")
        if where in ("*", system) and name in ("*", screen) and words in text:
            return why
    return None


def picture(file):
    small = file.with_suffix(".jpg")
    subprocess.run(["sips", "-s", "format", "jpeg", "-Z", "900", file, "--out", small], capture_output=True, check=True)
    return "data:image/jpeg;base64," + base64.b64encode(small.read_bytes()).decode()


def frame(shot, title, image, marks):
    wide, high = shot["width"], shot["height"]
    spots = "".join(
        f'<i class="w{weight}" style="left:{spot["x"] / wide:.2%};top:{spot["y"] / high:.2%};'
        f'width:{spot["w"] / wide:.2%};height:{spot["h"] / high:.2%}"><b>{number}</b></i>'
        for number, weight, spot in marks if spot)
    return f'<figure><figcaption>{title}</figcaption><div><img src="{image}" alt="{title}">{spots}</div></figure>'


def build(folder, target):
    rules, screens = known(), json.loads((ROOT / "contracts/screens.json").read_text())
    parts, fresh, total = [], 0, 0
    for system, title in NAMES.items():
        for screen in screens:
            name = screen["name"]
            swift, flutter = load(folder / "swift", name), load(folder / system, name)
            if not swift or not flutter:
                print(f"[{title}] {screen['title']}: нет снимка")
                fresh, total = fresh + 1, total + 1
                continue
            rows, before, after = [], [], []
            for number, item in enumerate(sorted(compare(swift, flutter, system), key=lambda item: -item["weight"]), 1):
                why, total = reason(system, name, item["text"], rules), total + 1
                if not why:
                    fresh += 1
                    print(f"[{title}] {screen['title']}: {item['text']} ({WEIGHTS[item['weight']]})")
                    before.append((number, item["weight"], item["was"]))
                    after.append((number, item["weight"], item["now"]))
                look, note = (f"w{item['weight']}", "") if not why else ("k", f" — {html.escape(why)}")
                rows.append(f'<li class="{look}">{html.escape(item["text"])}{note}</li>')
            if target:
                parts.append(f"<section><h2>{title} · {screen['title']}</h2>"
                             + frame(swift, "Образец, Swift", picture(folder / f"swift/{name}.png"), before)
                             + frame(flutter, "Flutter", picture(folder / f"{system}/{name}.png"), after)
                             + f"<ol>{''.join(rows) or 'Расхождений нет'}</ol></section>")
    print(f"Новых расхождений: {fresh}, осознанных: {total - fresh}")
    if target:
        head = '<!DOCTYPE html><html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
        pathlib.Path(target).write_text(f"{head}<title>Сверка со Swift</title><style>{STYLE}</style>"
                                        f"<h1>Сверка со Swift: новых расхождений {fresh}</h1>{''.join(parts)}", encoding="utf-8")
    return fresh


def check(folder):
    """Намеренная порча: каждая должна быть замечена, а нетронутый экран — совпасть сам с собой."""
    good = load(folder / "swift", "home")
    for system in NAMES:
        assert not compare(good, good, system), f"образец не равен сам себе: {compare(good, good, system)}"
    title = next(place for place, line in enumerate(good["lines"]) if "Ночной джаз" in line["text"])
    button = next(place for place, item in enumerate(good["items"]) if item["label"] == "Поиск")
    was = good["lines"][title]

    def spoil(words, change):
        bad = copy.deepcopy(good)
        change(bad)
        said = [item["text"] for item in compare(good, bad, "ios")]
        assert any(words in text for text in said), f"не замечено «{words}»: {said}"
        assert len(said) <= 3, f"одна порча дала {len(said)} жалоб: {said}"
        print(f"замечено: {said[0]}")

    def lower(bad):
        for line in bad["lines"]:
            if was["y"] <= line["y"] < 780:
                line["y"] += 9

    spoil("нет текста", lambda bad: bad["lines"].pop(title))
    spoil("отступ слева", lambda bad: bad["lines"][title].update(x=was["x"] + 8))
    spoil("шрифт", lambda bad: bad["lines"][title].update(size=was["size"] * 1.2))
    spoil("жирность", lambda bad: bad["lines"][title].update(weight=800))
    spoil("цвет", lambda bad: bad["lines"][title].update(color=[200, 30, 30]))
    spoil("до него сверху", lower)
    chip = next(line for line in good["lines"] if line["text"] == "Все")
    spoil("плашка", lambda bad: next(line for line in bad["lines"] if line["text"] == "Все")["box"].update(h=chip["box"]["h"] + 9))
    spoil("нет кнопки", lambda bad: bad["items"].pop(button))
    spoil("другой рисунок", lambda bad: next(sign for sign in bad["signs"] if sign["label"] == "Поиск")
          .update(shape=[float(cell % 16 < 5) for cell in range(256)]))

    # Телефон шире: прижатое к правому краю уезжает вместе с ним, и это не ошибка.
    wide = copy.deepcopy(good)
    wide["width"] += 40
    for line in wide["lines"]:
        if line["x"] > good["width"] * 0.8:
            line["x"] += 40
    said = [item["text"] for item in compare(good, wide, "ios") if "отступ справа" in item["text"]]
    assert not said, f"широкий экран принят за ошибку: {said}"
    print("сверка исправна")


if __name__ == "__main__":
    if sys.argv[1] == "--test":
        check(pathlib.Path(sys.argv[2]))
    else:
        sys.exit(1 if build(pathlib.Path(sys.argv[1]), sys.argv[2] if len(sys.argv) > 2 else None) else 0)
