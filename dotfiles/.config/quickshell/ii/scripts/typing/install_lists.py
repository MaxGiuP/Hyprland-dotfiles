"""Optional dictionary installer. Downloads pinned data only on explicit invocation.

Lists derived from Robyn Speer's wordfreq, CC BY-SA 4.0.
https://github.com/rspeer/wordfreq#license
Credits include SUBTLEX (Marc Brysbaert et al., freely available), OPUS
OpenSubtitles, Leeds Internet Corpus, Wikipedia, ParaCrawl and Google Books.
These filtered rankings retain the CC BY-SA 4.0 licence.
https://creativecommons.org/licenses/by-sa/4.0/
"""
import gzip
import hashlib
from pathlib import Path
import re
import tempfile
from urllib.request import urlopen

try:
    import msgpack
except ImportError:
    from pip._vendor import msgpack

REV = '912caf64b657478d1dff1138efdc078947d54bb1'
HASHES = {
    'en': 'f94a80cba6a3857b260d0666b5432bb7ea9b85315574dee9c306e87f61298247',
    'de': '2115b5bb4adb671a3352555a480b9c2f5b03493e9f7e4047997361d62310017a',
    'it': '07a4355d735d9cc864ce9fe679d94a13dee4cefa2495b6b013ecdb214b231c66',
}


def install(lang, raw, dest):
    if hashlib.sha256(raw).hexdigest() != HASHES[lang]:
        raise ValueError('Unexpected word list checksum')
    buckets = msgpack.unpackb(gzip.decompress(raw), raw=False)
    if buckets[0] != {'format': 'cB', 'version': 1}:
        raise ValueError('Unsupported word list')
    entries = []
    for rank, bucket in enumerate(buckets[1:], 1):
        for word in bucket:
            if re.fullmatch(r"[a-zäöüßàèéìòù]{2,32}", word):
                entries.append(f"{word} {round(1e9 * 10**(-rank/100))}\n")
    entries = entries[:25000 if lang == 'en' else 15000]
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', encoding='utf8', dir=dest, delete=False) as temp:
        temp.writelines(entries)
    Path(temp.name).replace(dest / f'{lang}.txt')
    print(lang, len(entries), 'words')


if __name__ == '__main__':
    directory = Path.home() / '.local/share/ii-typing'
    for lang in HASHES:
        url = f'https://raw.githubusercontent.com/rspeer/wordfreq/{REV}/wordfreq/data/small_{lang}.msgpack.gz'
        with urlopen(url, timeout=30) as response:
            install(lang, response.read(512000), directory)
