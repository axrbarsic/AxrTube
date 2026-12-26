"""Опись донора: файлы версии на Swift и всё, что в них можно найти машиной."""
import hashlib
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
DONOR = ["AxrTube/Sources", "AxrTubeApp/Sources", "AxrTubeApp/ShareExtension", "AxrTubeApp/SafariExtension", "AxrTubeApp/Widget"]
# Общий код Flutter и то, что у каждой системы своё.
SHARED = ["AxrTubeFlutter/lib"]
NATIVE = {"ios": ["AxrTubeFlutter/ios/Runner"], "android": ["AxrTubeFlutter/android/app/src/main"]}
CODE = {".swift", ".dart", ".kt", ".xml", ".frag", ".vert", ".glsl", ".metal", ".plist"}

STRING = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
FUNCTION = re.compile(r"\bfunc\s+(\w+)")
CONSTANT = re.compile(r"\blet\s+(\w+)(?::\s*[\w.<>\[\]]+)?\s*=\s*([\d_.]+(?:\s*(?:\*|<<|/)\s*[\d_.]+)*)")
LOG = re.compile(r"\b\w*[lL]og\.\w+\(")


def files(folders):
    for folder in folders:
        for path in sorted((ROOT / folder).rglob("*")):
            if path.suffix in CODE and path.is_file():
                yield path


def bare(text):
    """Код без пояснений: их правка смысла не меняет и прежнюю проверку не отменяет."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return "\n".join(line.rstrip() for line in text.splitlines() if line.strip() and not line.lstrip().startswith("//"))


def donor():
    """Путь → отпечаток кода."""
    found = {}
    for path in files(DONOR):
        if path.suffix == ".swift":
            code = bare(path.read_text(encoding="utf-8"))
            found[str(path.relative_to(ROOT))] = hashlib.sha256(code.encode()).hexdigest()[:12]
    return found


def twin_code(system):
    return "\n".join(path.read_text(encoding="utf-8", errors="ignore") for path in files(SHARED + NATIVE[system]))


def _value(text):
    """Число из записи вида «20 * 60» или «200 << 20»."""
    if not re.fullmatch(r"[\d_.\s*/<]+", text):
        return None
    try:
        return float(eval(text.replace("_", ""), {"__builtins__": {}}))  # только цифры и знаки, проверено выше
    except (SyntaxError, ZeroDivisionError, TypeError):
        return None


def clues(path, twins):
    """Чего из этого файла не видно во Flutter: слова в кавычках, функции, числа. Это подсказки, а не приговор."""
    code = bare((ROOT / path).read_text(encoding="utf-8"))
    code = "\n".join(line for line in code.splitlines() if not LOG.search(line))
    words = {word for text in STRING.findall(code) for word in re.findall(r"[A-Za-z][\w./:@-]{3,}", re.sub(r"\\\(.*?\)", " ", text))}
    names = set(FUNCTION.findall(code))
    numbers = {(name, _value(text)) for name, text in CONSTANT.findall(code)}
    result = {}
    for system, twin in twins.items():
        low = twin.lower()
        result[system] = {
            "слова": sorted(word for word in words if word.lower() not in low),
            "функции": sorted(name for name in names if not re.search(rf"\b_?{name}\b", twin, re.I)),
            "числа": sorted(f"{name}={value:g}" for name, value in numbers if value and value > 3 and not _has(twin, value)),
        }
    return result


def _has(twin, value):
    cached = _has.__dict__.setdefault("known", {})
    if id(twin) not in cached:
        found = {_value(text) for text in re.findall(r"(?<![\w.])[\d_.]+(?:\s*(?:\*|<<)\s*[\d_.]+)*", twin)}
        cached[id(twin)] = {number for number in found if number}
    known = cached[id(twin)]
    # Секунды могут быть записаны минутами, часами, миллисекундами или днями.
    return any(value * scale in known for scale in (1, 1000, 1 / 60, 1 / 3600, 1 / 86400, 100, 0.01))
