#!/usr/bin/env python3
"""Сверяет версию на Flutter с эталоном на Swift: какие надписи есть в эталоне, а во Flutter их нет.

Код в версиях разный, а каждая функция оставляет след на экране: подпись, кнопку, пояснение. Поэтому новая
возможность в Swift сразу видна как недоделка Flutter. Осознанные отличия с причиной лежат в `Tools/parity_known.txt`.

    Tools/check_parity.py           новые недоделки, если есть, и код выхода 1
    Tools/check_parity.py --all     ещё и список известных отличий
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
SWIFT = ["AxrTube/Sources/AxrTube/Views", "AxrTubeApp/Sources"]
FLUTTER = ["AxrTubeFlutter/lib"]
KNOWN = root / "Tools/parity_known.txt"
LOG = re.compile(r"\blog\.|AppLog|_log\.|effectLog|print\(|state: \{")


def phrases(folders, suffix, pattern):
    found = {}
    for path in (p for folder in folders for p in sorted((root / folder).rglob(f"*{suffix}"))):
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("//") or LOG.search(line):
                continue
            for text in re.findall(pattern, line):
                # Непарная скобка — обрывок составной строки журнала, а не надпись.
                if re.search("[А-Яа-яЁё]{2}", text) and text.count("(") == text.count(")") and text[0] != ")":
                    found.setdefault(text, path.stem)
    return found


def meaning(text):
    """Начала слов без подставленных значений: формы слов и порядок в версиях могут расходиться."""
    text = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)|\$\{(?:[^{}]|\{[^{}]*\})*\}|\$\w+", " ", text)
    return frozenset(word[:5] for word in re.findall("[а-я]{3,}", text.lower().replace("ё", "е")))


def missing():
    swift = phrases(SWIFT, ".swift", r'"((?:[^"\\]|\\.)*)"')
    flutter = [m for m in map(meaning, phrases(FLUTTER, ".dart", r"'((?:[^'\\]|\\.)*)'")) if m]
    everything = frozenset().union(*flutter)
    for text, place in sorted(swift.items(), key=lambda item: (item[1], item[0])):
        words = meaning(text)
        if not words:
            continue
        close = max(len(words & other) / len(words | other) for other in flutter)
        inside = any(words <= other for other in flutter)
        # Длинное пояснение во Flutter бывает разбито на куски: хватит того, что все его слова где-то есть.
        if close < 0.5 and not inside and not (len(words) > 6 and words <= everything):
            yield place, text


def main():
    known = {}
    for line in KNOWN.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#"):
            text, _, reason = line.partition(" ⇒ ")
            known[text.strip()] = reason.strip()
    gaps = list(missing())
    fresh = [gap for gap in gaps if f"{gap[0]}: {gap[1]}" not in known]
    gone = set(known) - {f"{place}: {text}" for place, text in gaps}
    if "--all" in sys.argv:
        for text, reason in known.items():
            print(f"известно: {text}\n          {reason}")
    for text in sorted(gone):
        print(f"уже не отличается, уберите из списка: {text}")
    if fresh:
        print(f"Есть в Swift, но нет во Flutter: {len(fresh)}")
        for place, text in fresh:
            print(f"  {place}: {text}")
    if fresh or gone:
        sys.exit(1)
    print(f"Flutter повторяет Swift, осознанных отличий {len(known)}")


if __name__ == "__main__":
    main()
