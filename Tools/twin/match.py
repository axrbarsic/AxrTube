"""Сопоставляет экран Flutter с экраном образца и называет расхождения.

Правила растягиваются вместе с экраном: место меряется от ближнего края, а по высоте — от соседа сверху. Поэтому
другой размер телефона расхождением не считается, а один сдвиг не превращается в двадцать.
"""
import difflib
import re

# Сколько точек, долей и ступеней цвета глаз ещё простит. У Android другой шрифт, поэтому запас больше.
RULES = {
    "ios": {"side": 3, "gap": 3, "size": 0.15, "color": 40, "icon": 0.18, "shape": 0.62},
    "android": {"side": 5, "gap": 5, "size": 0.16, "color": 40, "icon": 0.22, "shape": 0.55},
}


def plain(text):
    text = re.sub(r"[^\w ]+", " ", text.lower().replace("ё", "е").replace("−", " минус "))
    return re.sub(r"\d+", "0", re.sub(r"\s+", " ", text)).strip()


def alike(a, b):
    a, b = plain(a), plain(b)
    return difflib.SequenceMatcher(None, a, b, autojunk=False).ratio() if a and b else 0


def bottom(item):
    return item["y"] + item["h"]


def far(a, b):
    return max(abs(x - y) for x, y in zip(a, b))


def pairs(ours, theirs, name, least):
    """Пары по сходству слов; из одинаковых берётся та, что ближе по высоте."""
    options = sorted(((alike(a[name], b[name]) - abs(a["y"] - b["y"]) / 5000, i, j)
                      for i, a in enumerate(ours) for j, b in enumerate(theirs)), reverse=True)
    left, right, found = set(), set(), []
    for score, i, j in options:
        if score < least:
            break
        if i not in left and j not in right:
            left.add(i)
            right.add(j)
            found.append((ours[i], theirs[j]))
    return found, [a for i, a in enumerate(ours) if i not in left], [b for j, b in enumerate(theirs) if j not in right]


def insets(item, width):
    left, right = item["x"], width - item["x"] - item["w"]
    return {"слева": left, "справа": right, "от центра": (left - right) / 2}


def shift(a, wide, b, narrow):
    """Куда и насколько часть съехала. Она могла быть прижата к любому краю или к середине: верно самое мягкое."""
    was, now = insets(a, wide), insets(b, narrow)
    edge = min(was, key=lambda edge: abs(now[edge] - was[edge]))
    return edge, was[edge], now[edge]


def compare(swift, flutter, system):
    """Список расхождений: важность, слова, место в образце, место во Flutter."""
    rules, found = RULES[system], []

    def tell(weight, text, was=None, now=None):
        def spot(item):
            return item and {key: item[key] for key in "xywh"}
        found.append({"weight": weight, "text": text, "was": spot(was), "now": spot(now)})

    # Нижний край каждая версия обрезает по-своему: там строка могла просто не поместиться.
    low = min(swift["height"], flutter["height"]) - 90
    texts(swift, flutter, system, rules, tell, low)
    buttons(swift, flutter, tell, low)
    signs(swift, flutter, rules, tell)
    return found


def texts(swift, flutter, system, rules, tell, low):
    # Слова без размера сказал экранный диктор: про часть экрана известно только от него.
    isPartly = any(not line["size"] for line in swift["lines"])
    same, gone, extra = pairs(swift["lines"], flutter["lines"], "text", 0.72)
    ours, theirs = (plain(" ".join([line["text"] for line in shot["lines"]] + [item["label"] for item in shot["items"] if isPartly])) for shot in (swift, flutter))
    for item in gone:
        if len(plain(item["text"])) > 2 and plain(item["text"]) not in theirs and item["y"] < low:
            tell(3, f"нет текста «{item['text'][:60]}»", item)
    for item in extra:
        # Обрезанное краем экрана в счёт не идёт.
        if len(plain(item["text"])) > 2 and plain(item["text"]) not in ours and item["y"] < low and item["x"] + item["w"] < flutter["width"] - 3:
            tell(2, f"лишний текст «{item['text'][:60]}»", None, item)
    above = None
    for a, b in sorted(same, key=lambda pair: pair[0]["y"]):
        name, first, second = f"«{a['text'][:40]}»", a, b
        if a["size"] and abs(b["size"] / a["size"] - 1) > 0.04:
            tell(2, f"{name}: шрифт {b['size']:g}, а нужен {a['size']:g}", a, b)
        elif system == "ios" and a["text"] == b["text"] and abs(b["w"] / a["w"] - 1) > rules["size"] and abs(b["h"] - a["h"]) < 6:
            tell(2, f"{name}: буквы {'шире' if b['w'] > a['w'] else 'уже'} на {abs(b['w'] / a['w'] - 1):.0%}", a, b)
        if a["size"] and a["weight"] != b["weight"]:
            tell(2, f"{name}: жирность {b['weight']}, а нужна {a['weight']}", a, b)
        if far(a["back"], b["back"]) > rules["color"]:
            tell(2, f"{name}: фон {tint(b['back'])}, а нужен {tint(a['back'])}", a, b)
        elif far(a["color"], b["color"]) > rules["color"] and a["y"] < low:
            tell(2, f"{name}: цвет {tint(b['color'])}, а нужен {tint(a['color'])}", a, b)
        edge, was, now = shift(first, swift["width"], second, flutter["width"])
        # Слова перед надписью чуть уже или шире: шрифт на Mac и в телефоне не совпадает до точки.
        if abs(now - was) > rules["side"] + abs(was) * 0.05:
            tell(2, f"{name}: отступ {edge} {now:.0f}, а нужен {was:.0f}", a, b)
        if first.get("box") and second.get("box") and max(first["box"]["h"], second["box"]["h"]) < 60:
            old, new = first.get("box"), second.get("box")
            grows = flutter["width"] - swift["width"] if old["w"] > swift["width"] * 0.6 else 0
            # Плашка по ширине слова растёт вместе со словом: важны поля вокруг него.
            across = new["w"] - old["w"] - grows - (0 if grows or old["w"] > first["w"] * 2.5 else second["w"] - first["w"])
            # Во всю ширину справа стоит значок: до него и меряли.
            if abs(new["h"] - old["h"]) > rules["gap"] + 2 or abs(across) > rules["side"] * (9 if grows or old["w"] > swift["width"] * 0.6 else 2):
                tell(2, f"{name}: плашка {new['w']:.0f}×{new['h']:.0f}, а нужна {old['w']:.0f}×{old['h']:.0f}", old, new)
        elif bool(first.get("box")) != bool(second.get("box")) and (first.get("box") or second.get("box"))["h"] < 40 and a["y"] < low:
            tell(2, f"{name}: {'нет плашки' if first.get('box') else 'лишняя плашка'}", a, b)
        if above and a["y"] - bottom(above[0]) > -2 and a["y"] < low:
            was, now = a["y"] - bottom(above[0]), b["y"] - bottom(above[1])
            if rules["gap"] + was * 0.03 < abs(now - was) < 200:
                tell(2, f"{name}: до него сверху {now:.0f}, а нужно {was:.0f}", a, b)
        if not above or bottom(a) > bottom(above[0]):
            above = a, b


def buttons(swift, flutter, tell, low):
    ours, theirs = ([item for item in shot["items"] if item["isButton"] and plain(item["label"]) and 0 < item["y"] + item["h"]
                     and item["y"] + min(item["h"], 40) < low] for shot in (swift, flutter))
    same, gone, extra = pairs(ours, theirs, "label", 0.8)

    def hidden(item, others):
        words = plain(item["label"])
        return any(words in plain(other["label"]) or plain(other["label"]) in words for other in others)

    for item in gone:
        if not hidden(item, theirs):
            tell(3, f"нет кнопки «{item['label'][:50]}»", item)
    for item in extra:
        if not hidden(item, ours):
            tell(1, f"лишняя кнопка «{item['label'][:50]}»", None, item)
    for a, b in same:
        # Вид кнопки сверяют текст, плашка и значок; здесь — удобно ли в неё попасть.
        small, was = min(b["w"], b["h"]), min(a["w"], a["h"])
        if small < 32 and small < was - 6 and 0 <= b["x"] <= flutter["width"] - b["w"]:
            tell(1, f"кнопка «{a['label'][:40]}»: попасть труднее, {small:.0f} вместо {was:.0f}", a, b)


def signs(swift, flutter, rules, tell):
    for a, b in pairs(swift["signs"], flutter["signs"], "label", 0.6)[0]:
        name, was, now = f"значок «{a['label'][:30]}»", max(a["w"], a["h"]), max(b["w"], b["h"])
        if likeness(a["shape"], b["shape"]) < rules["shape"]:
            tell(2, f"{name}: другой рисунок", a, b)
        if abs(now / was - 1) > rules["icon"]:
            tell(1, f"{name}: размер {now:.0f}, а нужен {was:.0f}", a, b)
        if far(a["color"], b["color"]) > rules["color"]:
            tell(2, f"{name}: цвет {tint(b['color'])}, а нужен {tint(a['color'])}", a, b)
        # Меряем по середине значка: ширина у рисунков разная.
        middle = [{"x": sign["x"] + sign["w"] / 2, "w": 0} for sign in (a, b)]
        _, was, now = shift(middle[0], swift["width"], middle[1], flutter["width"])
        if abs(now - was) > rules["side"] + 2:
            tell(1, f"{name}: стоит на {abs(now - was):.0f} в стороне", a, b)


def likeness(a, b):
    """Сходство рисунков от 0 до 1; сдвиг на клетку прощается."""
    def share(dx, dy):
        moved = [b[(y + dy) * 16 + x + dx] if 0 <= x + dx < 16 and 0 <= y + dy < 16 else 0 for y in range(16) for x in range(16)]
        whole = sum(map(max, a, moved))
        return sum(map(min, a, moved)) / whole if whole else 1
    return max(share(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1))


def tint(color):
    return "#" + "".join(f"{part:02X}" for part in color)
