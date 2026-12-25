#!/usr/bin/env python3
"""Достаёт из описания, которое SwiftUI даёт Xcode, каждую надпись образца: слова, место, шрифт, жирность и цвет.

    Tools/twin/texts.py <папка снимков образца>     надписи попадают в <экран>.json, сами описания удаляются
"""
import json
import pathlib
import re
import sys

WEIGHTS = {"ultralight": 200, "thin": 200, "light": 300, "regular": 400, "medium": 500, "semibold": 600, "bold": 700, "heavy": 800, "black": 900}
# Номера свойств в описании.
VALUE, MOVES, PLACE, SIZE = 1, 2, 3, 4


def find(part, name):
    if isinstance(part, dict):
        if part.get("name") == name and "value" in part:
            return part["value"]
        part = list(part.values())
    if isinstance(part, list):
        for inner in part:
            if (found := find(inner, name)) is not None:
                return found
    return None


def read(text):
    """Строка с оформлением: «слова{ NSColor = …; NSFont = …; }», кусков может быть несколько."""
    words = "".join(re.split(r"\{\n.*?\n\}", text, flags=re.S))
    font = re.search(r"\.SF\w+?-(\w+)(?:Italic)? ([\d.]+) pt", text) or re.search(r"(\w+) ([\d.]+) pt", text)
    color = re.search(r'NSColor = "\w+ ([\d. ]+)"', text)
    parts = [float(part) for part in color[1].split()] if color else [0, 1]
    if len(parts) < 4:
        parts = [parts[0]] * 3 + parts[-1:]
    return {"text": words.strip(), "size": float(font[2]) if font else 0,
            "weight": WEIGHTS.get(font[1].lower(), 400) if font else 400, "ink": [round(part * 255) for part in parts[:3]], "alpha": parts[3]}


def texts(tree):
    found = []

    def walk(node, place, size, move):
        own = {part["id"]: part["attribute"] for part in node.get("properties", [])}
        # Чего у части нет, то она унаследовала.
        place = own[PLACE]["value"] if PLACE in own else place
        size = own[SIZE]["value"] if SIZE in own else size
        if MOVES in own:
            value = own[MOVES]["value"]
            steps = [item["translation"] for item in value["items"] if "translation" in item]
            move = [sum(step[axis] for step in steps) - value["positionAdjustment"][axis] for axis in (0, 1)]
        if own.get(0, {}).get("readableType") == "StyledTextContentView" and (text := find(own.get(VALUE), "string")):
            found.append(read(str(text)) | {"x": place[0] + move[0], "y": place[1] + move[1], "w": size[0], "h": size[1]})
        for child in node.get("children", []):
            walk(child, place, size, move)

    # Вместо одного дерева SwiftUI иногда отдаёт пустышку без частей.
    for node in tree if isinstance(tree, list) else []:
        walk(node, [0, 0], [0, 0], [0, 0])
    return found


def main(folder):
    for file in sorted(folder.glob("*.json")):
        if file.name.count(".") > 1:
            continue
        shot = json.loads(file.read_text())
        isWhole = True
        for tree in sorted(folder.glob(f"{file.stem}~*.debug.json")):
            parts = json.loads(tree.read_text())
            isWhole = isWhole and isinstance(parts, list)
            shot["texts"] += texts(parts)
            tree.unlink()
        labels = [item["label"] for item in shot["items"]]
        if file.stem == "transcript" and "Копировать всё" in labels:
            # Плеер под этим экраном диктору всё ещё виден.
            isWhole = False
            shot["items"] = shot["items"][labels.index("Копировать всё"):labels.index("Стенограмма") + 1]
        if not isWhole:
            # Описания части экрана нет: слова берутся у экранного диктора, без шрифта и цвета.
            shot["texts"] = [{key: item[key] for key in "xywh"} | {"text": item["label"], "size": 0, "weight": 0, "ink": [0, 0, 0], "alpha": 1}
                             for item in shot["items"] if not item["isButton"]]
        shot["texts"] = [text for text in shot["texts"] if text["text"] and text["w"] > 0 and text["y"] < shot["height"] and text["y"] + text["h"] > 0]
        file.write_text(json.dumps(shot, ensure_ascii=False, indent=1))


main(pathlib.Path(sys.argv[1]))
