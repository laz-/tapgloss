#!/usr/bin/env python3
"""Translates the test texts that have no saved Apple translation yet.

Reads OnscreenTranslator/Tests/SavedTranslations.json and writes the answers of
Argos Translate (open source, offline) to ArgosTranslations.json next to it.
Tests only: nothing here is part of the app. CI runs it before the tests, with
Python 3.13:

    pip install --no-deps -r scripts/argos-requirements.txt
    python3 scripts/argos-translations.py

Models are MIT/CC0 or, for Spanish, Thai and Chinese, CC BY 4.0 (OPUS-MT by
Jörg Tiedemann and Santhosh Thottingal). Their wording isn't Apple's: full
sentences are fair, short Japanese and Korean labels often wrong.
"""

import hashlib
import io
import json
import re
import sys
import tempfile
import zipfile
from pathlib import Path

import ctranslate2
from argostranslate import networking
from argostranslate.tokenizer import BPETokenizer, SentencePieceTokenizer

TESTS = Path(__file__).resolve().parent.parent / "OnscreenTranslator" / "Tests"

# Fixed versions, checked by SHA-256, so the wording can't change by itself.
MODELS = {
    ("ar", "en"): ("ar_en-1_0", "bc98cd4e27ca1cebfae9b7086b2ebc635e4dbed45e7cb5f0891cb7d22feacfad"),
    ("es", "en"): ("es_en-1_9", "c54df2b62fceaf54a3ce5d97db6bf56efd7940063329f6778f4212d2acb370d4"),
    ("ja", "en"): ("ja_en-1_1", "623e3477959a815eb0a5ef53e09079ae8f1f9d3bbcd230473baf28c03fb83335"),
    ("ko", "en"): ("ko_en-1_1", "6da8f3db6ca40f42b1875570a1c06856f6e17c7ef62845d85de217ba548c1471"),
    ("ru", "en"): ("ru_en-1_9", "e9ba8bf722d10a4a4c39f74289d5938fd47eac08dbe4ed0afd22d89445a5c3ac"),
    ("th", "en"): ("th_en-1_9", "b6642c07389b156f568aa08c64140243bc1b1926f82df2559a2eae08316f84ce"),
    ("zh-Hans", "en"): ("zh_en-1_9", "62e7af5a3a48b530e47b7b3e5c78c2de79073ecd815750d2bf3ab35b4a67da2d"),
}


def download(name: str, sha256: str, folder: Path) -> Path:
    content = networking.get(f"https://argos-net.com/v1/translate-{name}.argosmodel")
    if content is None:
        sys.exit(f"Couldn't download {name}")
    if hashlib.sha256(content).hexdigest() != sha256:
        sys.exit(f"{name} is not the file that was checked before")
    with zipfile.ZipFile(io.BytesIO(content)) as archive:
        archive.extractall(folder / name)
    return next((folder / name).iterdir())


def translate(texts: list[str], source: str, target: str, model: Path) -> dict[str, str]:
    translator = ctranslate2.Translator(str(model / "model"), compute_type="int8")
    if (model / "sentencepiece.model").exists():
        tokenizer = SentencePieceTokenizer(model / "sentencepiece.model")
    else:
        tokenizer = BPETokenizer(model / "bpe.model", source, target)
    answers = {}
    for text in texts:
        # The models were trained on single sentences.
        sentences = [part for part in re.split(r"(?<=[。！？])|(?<=[.!?])\s+", text) if part.strip()]
        results = translator.translate_batch(
            [tokenizer.encode(sentence) for sentence in sentences],
            beam_size=4, replace_unknowns=True, length_penalty=0.2,
        )
        answer = " ".join(tokenizer.decode(result.hypotheses[0]).strip() for result in results).strip()
        if answer:
            answers[text] = answer
    return answers


def main() -> None:
    saved = json.loads((TESTS / "SavedTranslations.json").read_text(encoding="utf-8"))["translations"]
    output: dict = {}
    for target, languages in saved.items():
        for source, recording in languages.items():
            texts = [text for text, apple in recording["phrases"].items() if apple is None]
            if not texts:
                continue
            if (source, target) not in MODELS:
                print(f"::warning::No Argos model is set up for {source} to {target}")
                continue
            with tempfile.TemporaryDirectory() as folder:
                answers = translate(texts, source, target, download(*MODELS[source, target], Path(folder)))
            output.setdefault(target, {})[source] = {"phrases": answers}
            print(f"{source} to {target}: {len(answers)} of {len(texts)} texts")
    (TESTS / "ArgosTranslations.json").write_text(
        json.dumps({"translations": output}, ensure_ascii=False, indent=2), encoding="utf-8"
    )


main()
