"""Offline word suggestions. Only dictionary entries are cached, never input."""
from bisect import bisect_left, bisect_right
from functools import lru_cache
from heapq import nsmallest
from pathlib import Path
import re

_DATA = Path.home() / '.local' / 'share' / 'ii-typing'
_LETTERS = "abcdefghijklmnopqrstuvwxyzäöüßàèéìòù'"
_WORD = re.compile(r"[a-zäöüßàèéìòù]+(?:'[a-zäöüßàèéìòù]+)?")
# These also work on machines where the optional frequency lists are absent.
_CORE = {
    'en': """the that this they there their then these them those through things think thanks
        and you for are have your with can what when where which why how will should could
        would about just know want some like make time from people because other get into
        more need all very much please good right great see now say going look only
        also being really well first last still way too use doing morning afternoon evening
        today tomorrow yesterday night week later meet meeting home work working hello help
        happy world words write writing running talk friend friends better before after
        same every another little long amazing important together something anything
        everything someone everyone sometimes always never change changed helping keep
        message messages send sent text typing typed type keyboard language computer desktop
        screen system android apple settings shortcut shortcuts file folder application
        applications bluetooth audio calculator overlay notification notifications button
        connect connected connection window windows configuration search install start
        restart download update improve improvement improvements problem problems correct
        correction suggestions autocomplete autocorrect thank again definitely separate
        different receive especially happen happening already learn languages understand
        perfect small without sound example number automatically next close select trying
        issues available enough fix option options feature features function check down
        up left password error works touch phone game games layout power""",
    'de': """die der das und ich ist nicht sie den ein eine einen mit für auf dass
        auch sich was wie kann schon wenn wir noch haben wird du sind oder gut tag morgen
        heute hallo danke bitte grüße vielen gerne eigentlich vielleicht jetzt immer
        dieser würde aber machen etwas mehr ganz schön deutsche deutsch kein lassen
        könnte können alles liebe lieben dir dich nach hier gleich meine richtig
        schreiben buchstaben wort wörter nachricht nachrichten telefon tastatur
        sprache bildschirm fenster einstellungen funktioniert automatisch korrektur
        fehler verbindung ändern zusammen guten abend zeit sehr einfach wichtig""",
    'it': """che non per con una sono come anche più questo questa grazie bene ciao
        buongiorno buonasera giorno oggi domani ieri quando cosa fare tutto posso
        molto così sempre ancora perché già basta niente prima dopo voglio vorrei
        siamo davvero essere hai alla degli delle gli nella proprio meglio tempo
        scrivere scrittura parole messaggio messaggi lingua italiano sistema tastiera
        schermo computer telefono funziona funzionalità errore soluzione problema
        impostazioni correzione automatica aggiornamento correggere esempio insieme
        lavoro arrivare subito grande piccolo amico amici presto caffè mille""",
}

# Rows start with the intended spelling. Keep real-word homographs out of this
# table. Ambiguous contractions are offered for selection separately below.
_FIXES = {
    'en': """the teh hte thhe
        and adn
        that taht thta
        this tihs thsi
        with wiht wtih
        what waht whta
        when wehn whne
        have ahve hvae
        they tehy
        you yuo
        your yuor
        then tehn
        there tehre
        their thier
        please pleae plese plaese
        again agian
        before befoer
        would woudl
        could coudl
        should shoudl
        about abotu
        same smae
        because becuase becasue becouse becuse
        something somethign somthing somethng
        sometimes someitmes somtimes
        especially especialyl especailly especialy especally
        really realy
        definitely definately definetely definitley
        receive recieve
        separate seperate
        tomorrow tomorow tommorow
        weird wierd
        friend freind
        address adress
        example exmaple
        spelling speling
        writing writting
        language langauge
        right rigth
        keyboard keybaord keayboard keybord
        android andoird andriod androdi
        connect conenct conect
        connects conencts
        happening happneing happnein
        options optiosn
        system sytem systme
        computer copmuter
        notification notifcation
        notifications notifcations
        improvement improvment
        improvements improvments
        everything everythig
        available avaliable availible
        automatically automaticaly
        don't dont
        doesn't doesnt
        didn't didnt
        wouldn't wouldnt
        couldn't couldnt
        shouldn't shouldnt
        isn't isnt
        wasn't wasnt
        aren't arent
        weren't werent
        hasn't hasnt
        haven't havent
        hadn't hadnt
        you're youre
        they're theyre
        you've youve
        we've weve
        they'll theyll
        you'll youll
        it'll itll
        I've ive
        I'm im""",
    'de': """nicht nciht nihct
        danke dnake dnkae
        bitte btite bitet
        schön schoen
        grüße grusse gruesse
        für fuer
        würde wuerde
        hätte haette
        können koennen
        vielleicht vieleicht viellicht
        nämlich nähmlich
        eigentlich eingentlich
        bisschen bischen
        tastatur tasttaur
        funktioniert funktiniert""",
    'it': """ciao cioa
        grazie graize graziee
        perché perche
        più piu
        così cosi
        già gia
        può puo
        città citta
        anche anhce
        questo qeusto
        questa qeusta
        sempre semrpe
        oggi ogig
        tastiera tastirea
        problema probelma
        buongiorno buonigorno
        domani doamni
        lunedì lunedi
        martedì martedi
        mercoledì mercoledi
        giovedì giovedi
        venerdì venerdi""",
}
_ALTERNATIVES = {
    'im': "I'm", 'cant': "can't", 'ill': "I'll", 'well': "we'll",
    'its': "it's", 'were': "we're", 'wont': "won't", 'lets': "let's",
    'id': "I'd", 'hell': "he'll", 'shell': "she'll", 'wed': "we'd",
}


def _entries(language):
    """Read bounded local lists ordered by frequency. Ignore malformed data."""
    try:
        with (_DATA / (language + '.txt')).open(encoding='utf-8', errors='replace') as source:
            for i, row in enumerate(source):
                if i >= 30_000:
                    break
                fields = row.split()
                if len(fields) != 2 or not fields[1].isdecimal():
                    continue
                item = fields[0].lower().replace('’', "'")
                if 2 <= len(item) <= 32 and _WORD.fullmatch(item):
                    yield item
    except OSError:
        pass


def _locale(language):
    tag = (language or '').lower().split('.', 1)[0].replace('_', '-').split('-', 1)[0]
    return tag if tag in _CORE else ''


def corrections(language: str = '') -> dict[str, str]:
    """Return a standalone copy of the explicit corrections for this language."""
    locale = _locale(language)
    fixes = {}
    for lang in ([locale] if locale else _CORE):
        for row in _FIXES[lang].splitlines():
            correct, *variants = row.split()
            for variant in variants:
                fixes[variant] = correct
    if not locale:
        # A contraction in English, a common preposition in German.
        fixes.pop('im', None)
    return fixes


@lru_cache(maxsize=4)
def _lexicon(language):
    ranks = {}
    fixes = corrections(language)
    for lang in ([language] if language else _CORE):
        # Prefer English in mixed mode while retaining the other languages.
        weight = 1 if language or lang == 'en' else 3
        for i, item in enumerate(_CORE[lang].split()):
            ranks.setdefault(item, i * weight)
        for i, item in enumerate(_entries(lang)):
            ranks[item] = min(ranks.get(item, 100_000), i * weight)
    for correct in fixes.values():
        ranks.setdefault(correct.lower(), 500)
    return ranks, sorted(ranks), fixes


def _swaps(word):
    for i in range(len(word) - 1):
        if word[i] != word[i + 1]:
            yield word[:i] + word[i + 1] + word[i] + word[i + 2:]


def _nearby(word, ranks):
    """Return one-edit neighbours with a preference for transposed letters."""
    found = {candidate: ranks[candidate] for candidate in _swaps(word) if candidate in ranks}
    for i in range(len(word) + 1):
        left, right = word[:i], word[i:]
        cut = right[1:]
        if right and (candidate := left + cut) in ranks:
            found.setdefault(candidate, ranks[candidate] + 200)
        for char in _LETTERS:
            if (candidate := left + char + right) in ranks:
                found.setdefault(candidate, ranks[candidate] + 200)
            if right and (candidate := left + char + cut) in ranks:
                found.setdefault(candidate, ranks[candidate] + 400)
    return sorted(found, key=found.get)


def suggest(word: str, language: str = '') -> tuple[str, list[str]]:
    """Return a confident replacement, or '', plus up to three alternatives."""
    if not 2 <= len(word) <= 32 or not word[1:].islower():
        return '', []
    key = word.lower().replace('’', "'")
    if not _WORD.fullmatch(key):
        return '', []
    locale = _locale(language)
    ranks, ordered, fixes = _lexicon(locale)
    replacement = fixes.get(key, '')
    if not replacement and key not in ranks and len(key) >= 6 and word.islower():
        # A single distinct high-frequency transposition is much less ambiguous
        # than substituting letters in short words or changing a proper name.
        likely = [item for item in _swaps(key) if ranks.get(item, 100_000) < 3_000]
        if len(likely) == 1:
            replacement = likely[0]

    def case(item):
        if word[0].isupper():
            item = item[:1].upper() + item[1:]
        return item.replace("'", "’") if '’' in word else item

    choices = []
    seen = {key}

    def add(item):
        if item and item.lower() not in seen:
            seen.add(item.lower())
            choices.append(case(item))

    add(replacement)
    if locale in ('', 'en'):
        add(_ALTERNATIVES.get(key))
    first = bisect_right(ordered, key)
    end = bisect_left(ordered, key + '\uffff')
    for item in nsmallest(3, ordered[first:end], key=ranks.get):
        add(item)
    if len(choices) < 3 and len(key) >= 3 and key not in ranks:
        for item in _nearby(key, ranks):
            add(item)
            if len(choices) >= 3:
                break
    return case(replacement), choices[:3]
