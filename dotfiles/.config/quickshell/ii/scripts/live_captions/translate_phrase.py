"""Translate sidebar input using the already installed, offline DE→EN model."""
import re
import sys
from textwrap import wrap

from local_translation import LocalSentenceTranslator


def translate(text, cache):
    model = LocalSentenceTranslator(cache)
    if not text.strip() or not model.supports("de", "en"):
        return ""
    # Keep long passages below the caption model's sentence decoding limit.
    output = []
    for sentence in re.split(r"(?<=[.!?])\s+", text.strip()):
        for part in wrap(sentence, width=350):
            translated = model.translate(part).strip()
            if not translated:
                return ""
            output.append(translated)
    return " ".join(output)


if __name__ == "__main__":
    try:
        result = translate(sys.stdin.read(), sys.argv[1])
    except Exception:
        # Do not log source text, download models or retry with another provider.
        sys.exit(1)
    if not result:
        sys.exit(1)
    print(result)
