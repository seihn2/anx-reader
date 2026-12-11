"""Build the five LingoShelf StarDict downloads from local upstream snapshots.

Inputs: wordnet-nltk.zip from raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/wordnet.zip;
zh-extract.jsonl.gz and ja-extract.jsonl.gz from kaikki.org/dictionary/rawdata.html;
dict-revised.json.xz from g0v/moedict-data (a6dc997417507eb510fc29822bc514de2c92728c).
Install opencc-python-reimplemented==0.1.7 for traditional-to-simplified lookup aliases.
Run: python scripts/build_dictionary_packs.py INPUT_DIRECTORY OUTPUT_DIRECTORY
"""

import argparse
from collections import defaultdict
import gzip
import hashlib
import json
import lzma
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


WIKI_LICENSE = "https://creativecommons.org/licenses/by-sa/4.0/"
MOE_LICENSE = "https://creativecommons.org/licenses/by-nd/3.0/tw/"
MOE_SOURCE = "https://dict.revised.moe.edu.tw/"


def digest(path):
    with path.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


class Entries:
    def __init__(self):
        self.words = defaultdict(dict)
        self.readings = defaultdict(dict)
        self.aliases = set()

    def add(self, word, definitions, readings=()):
        word = word.strip()
        if not self.valid_word(word):
            return
        meanings = [value.strip() for value in definitions if value and value.strip()]
        if not meanings:
            return
        self.words[word].update(dict.fromkeys(meanings))
        self.readings[word].update(dict.fromkeys(value for value in readings if value))

    def alias(self, form, word):
        if form != word and self.valid_word(form):
            self.aliases.add((form, word))

    @staticmethod
    def valid_word(word):
        return bool(word) and "\0" not in word and len(word.encode("utf-8")) <= 255


def write_pack(output, pair, title, entries, notices, inputs):
    stem = f"lingoshelf-{pair}"
    archive = output / f"{stem}.zip"
    words = sorted(entries.words, key=lambda word: (word.lower(), word))
    if not words:
        raise ValueError(f"No definitions in {pair}")
    ordinals = {word: index for index, word in enumerate(words)}
    synonyms = sorted(
        (form, ordinals[word]) for form, word in entries.aliases if word in ordinals
    )
    with TemporaryDirectory() as tmp:
        directory = Path(tmp)
        with (directory / "dict").open("wb") as data, (directory / "idx").open("wb") as idx:
            for word in words:
                reading = " / ".join(entries.readings[word])
                definition = "\n".join(entries.words[word])
                payload = f"{reading}\0{definition}".encode("utf-8")
                idx.write(word.encode("utf-8") + b"\0" + struct.pack(">II", data.tell(), len(payload)))
                data.write(payload)
        with (directory / "syn").open("wb") as index:
            for form, ordinal in synonyms:
                index.write(form.encode("utf-8") + b"\0" + struct.pack(">I", ordinal))
        info = (
            "StarDict's dict ifo file\nversion=3.0.0\n"
            f"bookname={title}\nwordcount={len(words)}\n"
            f"idxfilesize={(directory / 'idx').stat().st_size}\n"
            f"synwordcount={len(synonyms)}\nsametypesequence=tm\n"
        )
        with ZipFile(archive, "w", ZIP_DEFLATED, compresslevel=6, allowZip64=False) as bundle:
            bundle.writestr(f"{stem}.ifo", info)
            for kind in ("idx", "dict", "syn"):
                bundle.write(directory / kind, f"{stem}.{kind}")
            bundle.writestr("ATTRIBUTION.txt", notices)
            bundle.writestr(
                "SOURCES.txt", "\n".join(f"{name}  SHA-256 {sha}" for name, sha in inputs.items()) + "\n"
            )
    return {
        "pair": pair, "title": title, "headwords": len(words), "aliases": len(synonyms),
        "filename": archive.name, "bytes": archive.stat().st_size, "sha256": digest(archive),
    }


def wordnet(archive):
    entries = Entries()
    with ZipFile(archive) as files:
        members = {Path(member).name: member for member in files.namelist()}
        for part, label in [("noun", "noun"), ("verb", "verb"), ("adj", "adjective"), ("adv", "adverb")]:
            for raw in files.open(members[f"data.{part}"]):
                if not raw[:1].isdigit():
                    continue
                data, _, gloss = raw.decode("utf-8").partition("|")
                columns = data.split()
                count = int(columns[3], 16)
                for form in columns[4:4 + count * 2:2]:
                    word = re.sub(r"\((?:a|p|ip)\)$", "", form).replace("_", " ")
                    entries.add(word, [f"[{label}] {gloss.strip()}"])
            aliases = members.get(f"{part}.exc")
            if aliases:
                for raw in files.open(aliases):
                    inflected, *lemmas = raw.decode("utf-8").split()
                    for lemma in lemmas:
                        entries.alias(inflected.replace("_", " "), lemma.replace("_", " "))
        license_text = files.read(members["LICENSE"]).decode("utf-8")
    return entries, (
        "Princeton WordNet 3.0\nhttps://wordnet.princeton.edu/\n"
        "Snapshot from the NLTK Data WordNet corpus, https://www.nltk.org/nltk_data/\n"
        "Glosses extracted from synsets and grouped by headword and part of speech.\n\n"
        + license_text
    )


def wiktionary(archive, languages):
    dictionaries = {language: Entries() for language in languages}
    with gzip.open(archive, "rt", encoding="utf-8") as lines:
        for line in lines:
            entry = json.loads(line)
            language = entry.get("lang_code")
            if language not in dictionaries:
                continue
            glossary = dictionaries[language]
            word = entry["word"]
            senses = entry.get("senses", ())
            meanings = [
                " — ".join(sense.get("glosses") or ())
                for sense in senses
                if "no-gloss" not in sense.get("tags", ())
            ]
            reading = [
                sound["ipa"] for sound in entry.get("sounds", ()) if sound.get("ipa")
            ]
            for form in entry.get("forms", ()):
                spelling = form.get("form", "").strip()
                tags = set(form.get("tags", ()))
                if re.fullmatch(r"[ぁ-ゖァ-ヺー]+", spelling) and tags & {
                    "hiragana", "katakana", "kana", "transliteration"
                }:
                    reading.append(spelling)
                    glossary.alias(spelling, word)
            for sense in senses:
                for relation in ("form_of", "alt_of"):
                    for lemma in sense.get(relation, ()):
                        glossary.alias(word, lemma["word"])
            glossary.add(word, meanings, reading)
    return dictionaries


def wiktionary_notices(edition):
    return (
        f"{edition} Wiktionary contributors\n"
        f"Source and page histories: https://{edition}.wiktionary.org/wiki/HEADWORD\n"
        "Data extraction: Tatu Ylönen and Wiktextract contributors, https://kaikki.org/dictionary/rawdata.html\n"
        f"License: Creative Commons Attribution-ShareAlike 4.0 International, {WIKI_LICENSE}\n"
        "Adaptation: selected language, extracted glosses and available readings, grouped by headword.\n"
        "The adapted lexical data in this ZIP is shared under CC BY-SA 4.0.\n"
    )


def moedict(archive):
    from opencc import OpenCC

    entries = Entries()
    simplified = OpenCC("t2s")
    with lzma.open(archive, "rt", encoding="utf-8") as data:
        words = json.load(data)
    for item in words:
        word = item["title"]
        for reading in item.get("heteronyms", ()):
            lines = []
            for sense in reading.get("definitions", ()):
                for field in ("def", "quote", "example", "link"):
                    values = sense.get(field, ())
                    if isinstance(values, str):
                        values = [values]
                    lines.extend(values)
            entries.add(word, lines, [reading.get("pinyin"), reading.get("bopomofo")])
        entries.alias(simplified.convert(word), word)
    return entries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    files = {
        filename: args.input / filename for filename in (
            "wordnet-nltk.zip", "zh-extract.jsonl.gz", "ja-extract.jsonl.gz", "dict-revised.json.xz"
        )
    }
    hashes = {name: digest(file) for name, file in files.items()}
    results = []

    def save(pair, title, entries, notices, source):
        result = write_pack(args.output, pair, title, entries, notices, {source: hashes[source]})
        results.append(result)
        print(result, flush=True)

    source = "wordnet-nltk.zip"
    entries, notices = wordnet(files[source])
    save("en-en", "Princeton WordNet 3.0", entries, notices, source)
    del entries

    source = "zh-extract.jsonl.gz"
    extracted = wiktionary(files[source], {"en", "ja"})
    save("en-zh", "中文維基詞典（英中）", extracted["en"], wiktionary_notices("zh"), source)
    save("ja-zh", "中文維基詞典（日中）", extracted["ja"], wiktionary_notices("zh"), source)
    del extracted

    source = "ja-extract.jsonl.gz"
    entries = wiktionary(files[source], {"ja"})["ja"]
    save("ja-ja", "日本語ウィクショナリー（日日）", entries, wiktionary_notices("ja"), source)
    del entries

    source = "dict-revised.json.xz"
    notices = (
        "教育部《重編國語辭典修訂本》\n"
        f"著作權人：教育部  {MOE_SOURCE}\n"
        f"創用 CC 姓名標示－禁止改作 臺灣 3.0：{MOE_LICENSE}\n"
        "資料格式來源：https://github.com/g0v/moedict-data/tree/a6dc997417507eb510fc29822bc514de2c92728c\n"
        "僅轉換索引與資料格式。釋義保留原文，簡體用於查找。\n"
    )
    save("zh-zh", "教育部《重編國語辭典修訂本》", moedict(files[source]), notices, source)
    (args.output / "manifest.json").write_text(
        json.dumps({"packs": results}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
