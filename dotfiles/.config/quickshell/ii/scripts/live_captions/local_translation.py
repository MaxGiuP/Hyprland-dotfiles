"""Offline sentence translation for live caption language pairs with a local model."""
from pathlib import Path
import shutil
import sys
import tempfile
import threading
from urllib.request import urlopen
from zipfile import ZipFile


MODEL_NAME = "argos-mt-de-en"
PACKAGE_NAME = "translate-de_en-1_3"
PACKAGE_URL = f"https://argos-net.com/v1/{PACKAGE_NAME}.argosmodel"
MODEL_FILES = ("model.bin", "config.json", "shared_vocabulary.json")


def model_available(directory: Path) -> bool:
    return all((directory / name).is_file() for name in (*MODEL_FILES, "sentencepiece.model"))


class LocalSentenceTranslator:
    def __init__(self, cache_dir: str):
        self._directory = Path(cache_dir) / MODEL_NAME
        self._available = bool(cache_dir) and model_available(self._directory)
        self._load_lock = threading.Lock()
        self._model = None
        self._tokenizer = None

    def supports(self, source_language: str, target_language: str) -> bool:
        return self._available and (source_language, target_language) == ("de", "en")

    def translate(self, text: str) -> str:
        with self._load_lock:
            if self._model is None:
                import ctranslate2
                import sentencepiece

                tokenizer = sentencepiece.SentencePieceProcessor(
                    model_file=str(self._directory / "sentencepiece.model"),
                )
                model = ctranslate2.Translator(
                    str(self._directory), device="cpu", compute_type="int8", intra_threads=2,
                )
                self._tokenizer = tokenizer
                self._model = model

        tokens = self._tokenizer.encode(text, out_type=str)
        result = self._model.translate_batch([tokens], beam_size=4, max_decoding_length=256)
        return self._tokenizer.decode(result[0].hypotheses[0])


def install(cache_dir: Path) -> None:
    directory = cache_dir / MODEL_NAME
    if model_available(directory):
        return
    cache_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".caption-translation-", dir=cache_dir) as temporary:
        stage = Path(temporary)
        archive = stage / "model.zip"
        with urlopen(PACKAGE_URL, timeout=45) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output)
        model = stage / MODEL_NAME
        model.mkdir()
        with ZipFile(archive) as weights:
            files = {name: f"model/{name}" for name in MODEL_FILES}
            files["sentencepiece.model"] = "sentencepiece.model"
            for name, member in files.items():
                with weights.open(f"{PACKAGE_NAME}/{member}") as source, (model / name).open("wb") as output:
                    shutil.copyfileobj(source, output)
        directory.mkdir(exist_ok=True)
        # Publish the model weights after the tokenizer and vocabulary are in place.
        for name in ("sentencepiece.model", "config.json", "shared_vocabulary.json", "model.bin"):
            (model / name).replace(directory / name)


if __name__ == "__main__":
    install(Path(sys.argv[1]))
