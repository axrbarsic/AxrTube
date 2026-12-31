#!/usr/bin/env python3
"""Собирает ударения для голоса из RUAccent (MIT, Denis Petrov) в вид, который телефон читает без разбора.

    uv run --with onnx --with numpy Tools/stress_pack.py <папка для скачанного>

Кладёт в AxrTubeFlutter/voice: book.bin — ударение каждой формы слова, forks.txt.gz — слова, где оно зависит
от смысла, mind.bin.gz — маленькая модель, которая выбирает по смыслу.
"""

import gzip
import hashlib
import json
import struct
import sys
import urllib.request
from pathlib import Path

HOME = "https://huggingface.co/ruaccent"
WORDS = f"{HOME}/accentuator-v2/resolve/570b67d7dd5f76feeccaee992aada4b3cd7aac3a"
MIND = f"{HOME}/accentuator/resolve/b78ae5ea1e62beaf138bed1865cd8c3b0b5ca855"
OUT = Path(__file__).resolve().parent.parent / "AxrTubeFlutter/voice"
VOWELS = set("аеёиоуыэюя")
# Служебные слова в речи безударны: знак сделал бы их неестественно громкими.
QUIET = {"или", "чтобы", "если", "перед", "через", "между", "обо", "подо", "изо", "предо", "ото", "безо", "надо", "либо", "меня", "тебя"}
# Здесь оба ударения встречаются, но верное одно: выбирать по смыслу нечего.
RIGHT = (
    "догов+ор догов+ора догов+ору догов+ором догов+оре догов+оры догов+оров догов+орам звон+ит звон+ишь звон+ят звон+им "
    "позвон+ит позвон+ишь позвон+ят позвон+им обесп+ечение обесп+ечения обесп+ечению обесп+ечением обесп+ечении "
    "т+орты т+ортов т+ортам т+ортами т+ортах крас+ивее ср+едства твор+ог б+анты ш+арфы кварт+ал т+уфля щав+ель "
    "ход+атайство включ+ит включ+ат катал+ог нач+ать прин+ять пон+ять "
    "началс+я начал+ась начал+ось начал+ись н+ачал начал+а н+ачали пр+инял принял+а пр+иняли п+онял понял+а п+оняли "
    "взял+а с+оздал создал+а с+оздали дал+а жил+а был+а ждал+а звал+а брал+а спал+а врал+а собрал+а п+ередал передал+а "
    "п+ередали пр+одал продал+а з+анял занял+а з+аняли занял+ась занял+ись п+однял поднял+а п+одняли +отнял умерл+а "
    "включ+им включ+ишь некрол+ог балов+ать опт+овый сл+ивовый стол+яр водопров+од газопров+од мусоропров+од валов+ой "
    "доск+а зак+упорить зубч+атый н+огтя сир+оты ст+атуя укра+инский фен+омен ч+ерпать рак+ушка мышл+ение "
    "одновр+еменно марк+етинг звон+ок"
).split()
FORK, YO = 0x7F, 0x80


def take(folder: Path, url: str) -> bytes:
    place = folder / hashlib.sha256(url.encode()).hexdigest()[:16]
    if not place.exists():
        with urllib.request.urlopen(url, timeout=120) as answer:
            place.write_bytes(answer.read())
    return place.read_bytes()


def words(folder: Path, url: str) -> dict:
    return json.loads(gzip.decompress(take(folder, url)))


def key(word: str) -> int:
    """Та же сумма, что в `stress_book.dart`: 40 старших битов."""
    value = 0xCBF29CE484222325
    for letter in word:
        value = ((value ^ ord(letter)) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    value = ((value ^ (value >> 32)) * 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    return value >> 24


def book(folder: Path) -> dict:
    accents = words(folder, f"{WORDS}/dictionary/accents.json.gz") | words(folder, f"{WORDS}/stress_patch.json.gz")
    forks = words(folder, f"{MIND}/dictionary/omographs.json.gz")
    forks["коса"] = ["к+оса", "кос+а"]
    forks = {word: all for word, all in forks.items() if len(all) > 1 and all_plain(all) and word not in QUIET}
    marks = {}
    for word, stressed in accents.items():
        place = stressed.find("+")
        if word in QUIET or place < 0 or place > 100 or "ё" in word or stressed.replace("+", "") != word:
            continue
        if sum(letter in VOWELS for letter in word) > 1:
            marks[word] = place
    for word, right in words(folder, f"{MIND}/dictionary/yo_words.json.gz").items():
        if right.count("ё") == 1 and len(right) == len(word) < 100:
            marks[word] = right.index("ё") | YO
    for stressed in RIGHT:
        word = stressed.replace("+", "")
        forks.pop(word, None)
        marks[word] = stressed.index("+")
    for word in ["свекла", "свеклы", "свеклу", "свеклой", "свекле"]:
        forks.pop(word, None)
        marks[word] = 2 | YO
    for word in forks:
        marks[word] = FORK
    table = {}
    for word, place in marks.items():
        # Совпали суммы двух слов (таких пар единицы): честнее промолчать об обоих.
        value = key(word)
        table[value] = None if value in table else place
    table = sorted((value, place) for value, place in table.items() if place is not None)
    starts, rest = [0] * 65537, bytearray()
    for value, place in table:
        starts[(value >> 24) + 1] += 1
        rest += (value & 0xFFFFFF).to_bytes(3, "little") + bytes([place])
    for index in range(65536):
        starts[index + 1] += starts[index]
    (OUT / "book.bin").write_bytes(struct.pack("<65537I", *starts) + rest)
    return forks


def all_plain(variants: list) -> bool:
    return all(one.count("+") == 1 and "ё" not in one for one in variants)


def mind(folder: Path) -> bytes:
    import numpy
    import onnx
    from onnx import numpy_helper

    graph = onnx.load_from_string(take(folder, f"{MIND}/nn/nn_omograph/tiny2/model.onnx")).graph
    all = {one.name: numpy_helper.to_array(one) for one in graph.initializer}
    out = bytearray()

    def floats(name: str) -> None:
        nonlocal out
        out += all[name].astype("<f4").tobytes()

    def whole(name: str) -> None:
        """Целые веса: масштаб, ноль и сами числа."""
        nonlocal out
        values, zero = all[f"{name}_quantized"], int(all[f"{name}_zero_point"].reshape(-1)[0])
        shifted = values.astype(numpy.int16) - zero
        # Веса без знака переводим в знаковые: ноль уходит в сторону.
        shift = 0 if shifted.min() >= -128 and shifted.max() <= 127 else 128 - zero
        out += struct.pack("<fi", float(all[f"{name}_scale"].reshape(-1)[0]), -shift)
        out += (shifted - shift).astype("i1").tobytes()

    # Матрицы в файле безымянны: порядок берём из самого расчёта.
    order = [node.input[1].removesuffix("_quantized") for node in graph.node if node.op_type == "MatMulInteger"]
    assert len([name for name in order if f"{name}_quantized" in all]) == 20
    order = iter(name for name in order if f"{name}_quantized" in all)
    whole("distilbert.embeddings.word_embeddings.weight")
    whole("distilbert.embeddings.position_embeddings.weight")
    floats("distilbert.embeddings.LayerNorm.weight")
    floats("distilbert.embeddings.LayerNorm.bias")
    for layer in range(3):
        root = f"distilbert.transformer.layer.{layer}"
        for name in ["attention.q_lin", "attention.k_lin", "attention.v_lin", "attention.out_lin"]:
            whole(next(order))
            floats(f"{root}.{name}.bias")
        floats(f"{root}.sa_layer_norm.weight")
        floats(f"{root}.sa_layer_norm.bias")
        for name in ["ffn.lin1", "ffn.lin2"]:
            whole(next(order))
            floats(f"{root}.{name}.bias")
        floats(f"{root}.output_layer_norm.weight")
        floats(f"{root}.output_layer_norm.bias")
    whole(next(order))
    floats("pre_classifier.bias")
    whole(next(order))
    floats("classifier.bias")
    vocabulary = take(folder, f"{MIND}/nn/nn_omograph/tiny2/vocab.txt")
    return struct.pack("<I", len(vocabulary)) + vocabulary + bytes(out)


def main() -> None:
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(exist_ok=True)
    forks = book(folder)
    lines = "\n".join("|".join(all) for _, all in sorted(forks.items()))
    (OUT / "forks.txt.gz").write_bytes(gzip.compress(lines.encode(), 9, mtime=0))
    (OUT / "mind.bin.gz").write_bytes(gzip.compress(mind(folder), 9, mtime=0))
    for file in sorted(OUT.iterdir()):
        if file.suffix != ".md":
            print(file.name, file.stat().st_size, hashlib.sha256(file.read_bytes()).hexdigest())


main()
