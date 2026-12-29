"""Offline word suggestions. Only dictionary entries are cached, never input."""
from bisect import bisect_left, bisect_right
from functools import lru_cache
from heapq import nsmallest
import math
from pathlib import Path
import re

_DATA = Path.home() / '.local' / 'share' / 'ii-typing'
_LETTERS = "abcdefghijklmnopqrstuvwxyzäöüßàèéìòù'"
_WORD = re.compile(r"[a-zäöüßàèéìòù]+(?:'[a-zäöüßàèéìòù]+)?'?")
_IT_KEEP_APO = {"po'", "va'", "fa'", "sta'", "di'", "mo'", "be'", "da'"}
_IT_ELISIONS = {
    'l', 'un', 'dell', 'all', 'dall', 'nell', 'sull', 'coll', 'bell',
    'quell', 'quest', 'sant', 'tutt', 'nient', 'quant', 'anch',
    'd', 'c', 's', 'm', 't', 'v',
}
_ADJACENT = {
    'q': 'wa', 'w': 'qeasd', 'e': 'wrsdf', 'r': 'etdfg', 't': 'ryfghz',
    'y': 'tughjzx', 'u': 'yihjk', 'i': 'uojkl', 'o': 'ipkl', 'p': 'olöä',
    'a': 'qwszyx', 's': 'awedxz', 'd': 'serfcx', 'f': 'drtgvc', 'g': 'ftyhbv',
    'h': 'gzujnb', 'j': 'huikmn', 'k': 'jiolm', 'l': 'kopö',
    'z': 'asxtghu', 'x': 'zsdc', 'c': 'xdfv', 'v': 'cfgb', 'b': 'vghn',
    'n': 'bhjm', 'm': 'njk',
    'ä': 'ölp', 'ö': 'älp', 'ü': 'opl', 'ß': 'opü',
}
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
        up left password error works touch phone game games layout power
        hyprland quickshell wayland xwayland systemd pipewire wireplumber matugen rofi dunst
        sidebar sidebars workspace workspaces keybind keybinds dotfile dotfiles gitlab pytest
        qml lua typescript golang shader shaders opengl debian inverter inverters vfd vfds
        ibkr memecoin memecoins solana amboss anki cardiology info config sync spec calc
        antigravity phonelink mailspring mousepad lunar flatpak appimage waybar swaync
        hyprlock hypridle archlinux tailscale wireguard cloudflare openrouter deepseek
        notebooklm typesafe abingdon alright gonna wanna kinda sorta""",
    'de': """die der das und ich ist nicht sie den ein eine einen mit für auf dass
        auch sich was wie kann schon wenn wir noch haben wird du sind oder gut tag morgen
        heute hallo danke bitte grüße vielen gerne eigentlich vielleicht jetzt immer
        dieser würde aber machen etwas mehr ganz schön deutsche deutsch kein lassen
        könnte können alles liebe lieben dir dich nach hier gleich meine richtig
        schreiben buchstaben wort wörter nachricht nachrichten telefon tastatur
        sprache bildschirm fenster einstellungen funktioniert automatisch korrektur
        fehler verbindung ändern zusammen guten abend zeit sehr einfach wichtig
        groß große großen größer größte größe straße straßen heiß heißt heißen
        weiß weißt außer außerdem außerhalb schließlich schließen spaß fuß füße
        gruß grüßen draußen regelmäßig maß maßnahmen süß bloß fließen genießen
        ließen natürlich überhaupt öffentlich zurück glück stück möchte könnte
        müsste studium krankenhaus frequenzumrichter""",
    'it': """che non per con una sono come anche più questo questa grazie bene ciao
        buongiorno buonasera giorno oggi domani ieri quando cosa fare tutto posso
        molto così sempre ancora perché già basta niente prima dopo voglio vorrei
        siamo davvero essere hai alla degli delle gli nella proprio meglio tempo
        scrivere scrittura parole messaggio messaggi lingua italiano sistema tastiera
        schermo computer telefono funziona funzionalità errore soluzione problema
        impostazioni correzione automatica aggiornamento correggere esempio insieme
        lavoro arrivare subito grande piccolo amico amici presto caffè mille
        università verità realtà facoltà velocità qualità quantità attività
        possibilità difficoltà opportunità società capacità necessità libertà
        comunità proprietà responsabilità novità felicità curiosità volontà
        età metà unità tè cioè poiché finché affinché benché anziché nonché
        pressoché dopodiché purché ciò però sarà farà avrà potrà dovrà verrà
        andrò farò sarò lì là sì né sé po'""",
}

# Rows start with the intended spelling. Keep real-word homographs out of this
# table. Ambiguous contractions are offered for selection separately below.
_FIXES = {
    'en': """the teh hte thhe
        and adn
        can cna
        how hwo
        just jsut
        like liek
        mind midn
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
        achieve acheive
        achieves acheives
        achieved acheived
        can't cant cn't ca'nt
        won't wont wn't wo'nt
        don't dont dnt dn't do'nt d'ont
        doesn't doesnt dosent dosen't does'nt
        didn't didnt ddint did'nt
        wouldn't wouldnt would'nt
        couldn't couldnt could'nt
        shouldn't shouldnt should'nt
        isn't isnt is'nt
        wasn't wasnt was'nt
        aren't arent are'nt
        weren't werent were'nt
        hasn't hasnt has'nt
        haven't havent have'nt
        hadn't hadnt had'nt
        mustn't mustnt
        ain't aint
        that's thats tha'ts
        what's whats wha'ts
        there's theres
        here's heres
        where's wheres
        how's hows
        who's whos
        he's hes
        she's shes
        you're youre your'e
        they're theyre theyr'e
        we're wer'e
        it's i'ts
        you've youve
        we've weve
        they'll theyll
        you'll youll
        it'll itll
        I've ive iv'e
        I'll il'l
        I'm im
        y'all yall""",
    'de': """nicht nciht nihct nich
        schon shcon
        immer imemr
        einfach einafch
        machen mahcen
        haben ahben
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
        funktioniert funktiniert
        über ueber
        überhaupt ueberhaupt uberhaupt
        natürlich natuerlich naturlich
        öffentlich oeffentlich offentlich
        zurück zurueck zuruck
        glück glueck gluck
        stück stueck
        möchte moechte
        könnte koennte
        könnten koennten
        müsste muesste
        müssen muessen mussen
        würden wuerden
        hätten haetten
        wäre waere
        während waehrend wahrend
        später spaeter spater
        möglich moeglich moglich
        dürfen duerfen durfen
        früher frueher fruher
        läuft laeuft lauft
        völlig voellig vollig
        dafür dafuer dafur
        darüber darueber daruber
        gegenüber gegenueber gegenuber
        zunächst zunaechst zunachst
        übrigens uebrigens ubrigens
        tatsächlich tatsaechlich tatsachlich
        häufig haeufig haufig
        gefühl gefuehl
        grüßen gruessen grussen
        heißt heisst
        weißt weisst
        Straße strasse
        außerdem ausserdem
        schließlich schliesslich
        draußen draussen
        regelmäßig regelmaessig
        wahrscheinlich warscheinlich wahrschienlich
        entschuldigung entschuldignug""",
    'it': """ciao cioa
        grazie graize graziee
        è e'
        c'è c'e c'e'
        po' pò
        perché perche perche'
        più piu piu'
        così cosi cosi'
        già gia gia'
        può puo puo'
        però pero'
        ciò cio'
        cioè cioe cioe'
        né ne'
        sé se'
        sì si'
        là la'
        lì li'
        tè te'
        caffè caffe caffe'
        città citta citta'
        poiché poiche poiche'
        finché finche finche'
        affinché affinche affinche'
        benché benche benche'
        anziché anziche anziche'
        nonché nonche nonche'
        pressoché pressoche pressoche'
        giacché giacche giacche'
        sicché sicche sicche'
        dopodiché dopodiche dopodiche' dopodicché
        purché purche purche'
        perciò percio percio'
        chissà chissa chissa'
        università universita universita'
        verità verita verita'
        realtà realta realta'
        facoltà facolta facolta'
        velocità velocita velocita'
        qualità qualita qualita'
        quantità quantita quantita'
        attività attivita attivita'
        possibilità possibilita possibilita'
        difficoltà difficolta difficolta'
        opportunità opportunita opportunita'
        società societa societa'
        capacità capacita capacita'
        libertà liberta liberta'
        comunità comunita comunita'
        proprietà proprieta proprieta'
        responsabilità responsabilita responsabilita'
        novità novita novita'
        felicità felicita felicita'
        curiosità curiosita curiosita'
        volontà volonta volonta'
        autorità autorita autorita'
        necessità necessita'
        età eta'
        metà meta'
        unità unita'
        sarà sara'
        farà fara'
        avrà avra avra'
        potrà potra potra'
        dovrà dovra dovra'
        verrà verra verra'
        andrò andro'
        farò faro'
        sarò saro saro'
        anche anhce
        questo qeusto
        questa qeusta
        sempre semrpe
        oggi ogig
        tastiera tastirea
        problema probelma
        buongiorno buonigorno
        domani doamni
        soprattutto sopratutto
        purtroppo purtoppo
        proprio propio
        qualcosa qulacosa
        qualcuno qulacuno
        abbastanza abastanza
        comunque comuqnue
        davvero davero
        insieme inseime
        scuola scoula
        arrivederci arivederci
        d'accordo daccordo
        anch'io anchio
        lunedì lunedi lunedi'
        martedì martedi martedi'
        mercoledì mercoledi mercoledi'
        giovedì giovedi giovedi'
        venerdì venerdi venerdi'""",
}
_ALTERNATIVES = {
    'im': "I'm", 'ill': "I'll", 'well': "we'll",
    'its': "it's", 'were': "we're", 'lets': "let's",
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


_MULTIWORD_FIXES = {
    'en': {
        'alot': 'a lot',
        'aswell': 'as well',
        'infact': 'in fact',
        'atleast': 'at least',
        'eachother': 'each other',
    },
    'it': {
        "qual'è": 'qual è',
        "qual'e": 'qual è',
        "qual'e'": 'qual è',
        "un'altro": 'un altro',
    },
}


def _strip_it_accents(word: str) -> str:
    return (word.replace('à', 'a').replace('è', 'e').replace('é', 'e')
            .replace('ì', 'i').replace('ò', 'o').replace('ù', 'u'))


def _is_known_key(key: str, ranks: dict[str, int]) -> bool:
    return key in ranks or ('ß' in key and key.replace('ß', 'ss') in ranks)


def corrections(language: str = '') -> dict[str, str]:
    """Return a standalone copy of the explicit corrections for this language."""
    locale = _locale(language)
    fixes = {}
    for lang in ([locale] if locale else _CORE):
        for row in _FIXES[lang].splitlines():
            correct, *variants = row.split()
            for variant in variants:
                fixes[variant] = correct
        fixes.update(_MULTIWORD_FIXES.get(lang, {}))
    if locale == 'de':
        fixes.setdefault('fur', 'für')
    return fixes


@lru_cache(maxsize=4)
def _lexicon(language):
    ranks = {}
    fixes = corrections(language)
    active_langs = [language] if language else list(_CORE)
    lang_entries = {}
    for lang in active_langs:
        # Prefer English in mixed mode while retaining the other languages.
        weight = 1 if language or lang == 'en' else 3
        for i, item in enumerate(_CORE[lang].split()):
            ranks.setdefault(item, i * weight)
        entries = list(_entries(lang))
        lang_entries[lang] = entries
        for i, item in enumerate(entries):
            ranks[item] = min(ranks.get(item, 100_000), i * weight)
    for correct in fixes.values():
        if ' ' not in correct:
            ranks.setdefault(correct.lower(), 500)

    # Guard corpus-derived umlaut/accent restorations against valid words in any language.
    if language:
        known_guard = set(ranks)
    else:
        known_guard = set(ranks)
        for lang in _CORE:
            known_guard.update(_CORE[lang].split())
    derived = {}
    if not language or language == 'it':
        for w in _IT_KEEP_APO:
            ranks.setdefault(w, 800)
        for w in lang_entries.get('it', ()):
            if not any(c in w for c in 'àèéìòù') or w.endswith('chè'):
                continue
            base = _strip_it_accents(w)
            if len(base) >= 2 and (base + "'") not in _IT_KEEP_APO:
                derived.setdefault(base + "'", w)
            if len(base) >= 4 and base not in known_guard:
                derived.setdefault(base, w)
    if not language or language == 'de':
        min_strip = 3 if language == 'de' else 5
        for w in lang_entries.get('de', ())[:6000]:
            if not any(c in w for c in 'äöü'):
                continue
            dig = w.replace('ä', 'ae').replace('ö', 'oe').replace('ü', 'ue')
            if len(dig) >= 3 and dig not in known_guard:
                derived.setdefault(dig, w)
            strip_u = w.replace('ä', 'a').replace('ö', 'o').replace('ü', 'u')
            if len(strip_u) >= min_strip and strip_u not in known_guard:
                derived.setdefault(strip_u, w)
    effective_fixes = {**derived, **fixes}
    return ranks, sorted(ranks), effective_fixes


def _swaps(word):
    for i in range(len(word) - 1):
        if word[i] != word[i + 1]:
            yield word[:i] + word[i + 1] + word[i] + word[i + 2:]


def _adj(a, b):
    return b in _ADJACENT.get(a, '') or a in _ADJACENT.get(b, '')


def _rank_cost(rank):
    return 10.0 * math.log1p(rank)


def is_known_word(word: str, language: str = '') -> bool:
    """Return True if word is present in the active lexicon."""
    key = word.lower().replace('’', "'")
    if not key:
        return False
    locale = _locale(language)
    ranks, _, _ = _lexicon(locale)
    if _is_known_key(key, ranks):
        return True
    if locale in ('', 'it') and "'" in key:
        prefix, _, stem = key.partition("'")
        if prefix in _IT_ELISIONS and len(stem) >= 2:
            it_ranks, _, _ = _lexicon('it')
            return _is_known_key(stem, it_ranks)
    return False


def _score_typos(key, ranks, fixes):
    """Return (auto_ranked, tap_ranked) scored by edit type, adjacency, and Zipf rank."""
    auto = {}
    tap = {}

    def put(bucket, candidate, score):
        if score < bucket.get(candidate, 1e9):
            bucket[candidate] = score

    # 1. Single adjacent transposition (strongest physical typo).
    for candidate in _swaps(key):
        if candidate in ranks:
            score = _rank_cost(ranks[candidate]) + 8.0
            put(auto, candidate, score)
            put(tap, candidate, score)

    # 2. Single deletion, insertion, or substitution.
    for i in range(len(key) + 1):
        left, right = key[:i], key[i:]
        cut = right[1:]
        if right and (candidate := left + cut) in ranks:
            ch = right[0]
            dup = (i > 0 and ch == key[i - 1]) or (cut and ch == cut[0])
            near = dup or (i > 0 and _adj(ch, key[i - 1])) or (cut and _adj(ch, cut[0]))
            score = _rank_cost(ranks[candidate]) + (14.0 if dup else (22.0 if near else 34.0))
            if near or (len(key) >= 5 and ranks[candidate] < 8_000):
                put(auto, candidate, score)
            put(tap, candidate, score)
        for ch in _LETTERS:
            if (candidate := left + ch + right) in ranks:
                dup = (i > 0 and ch == key[i - 1]) or (right and ch == right[0])
                score = _rank_cost(ranks[candidate]) + (16.0 if dup else 26.0)
                if len(key) >= 4 and ranks[candidate] < 22_000:
                    put(auto, candidate, score)
                put(tap, candidate, score)
            if right and ch != right[0] and (candidate := left + ch + cut) in ranks:
                is_adj = _adj(ch, right[0])
                score = _rank_cost(ranks[candidate]) + (20.0 if is_adj else 52.0)
                if is_adj and ranks[candidate] < (22_000 if len(key) >= 5 else 1_000):
                    put(auto, candidate, score)
                put(tap, candidate, score)

    # 3. Compound 2-edit (swap+swap, swap+adjacent substitution, swap+deletion) for longer words.
    if len(key) >= 5 and min(auto.values(), default=1e9) > 95.0:
        for s1 in _swaps(key):
            for s2 in _swaps(s1):
                if s2 != key and s2 in ranks and ranks[s2] < 18_000:
                    score = _rank_cost(ranks[s2]) + 32.0
                    put(auto, s2, score)
                    put(tap, s2, score)
            for i in range(len(s1)):
                left, ch, cut = s1[:i], s1[i], s1[i + 1:]
                if (candidate := left + cut) in ranks and ranks[candidate] < 10_000:
                    score = _rank_cost(ranks[candidate]) + 38.0
                    put(auto, candidate, score)
                    put(tap, candidate, score)
                for rep in _ADJACENT.get(ch, ''):
                    if (candidate := left + rep + cut) in ranks and ranks[candidate] < 12_000:
                        score = _rank_cost(ranks[candidate]) + 34.0
                        put(auto, candidate, score)
                        put(tap, candidate, score)

    # 4. Run-together two-word split (e.g. "canyou" / "cnayou" -> "can you").
    if len(key) >= 5 and min(auto.values(), default=1e9) > 95.0:
        for i in range(1, len(key) - 1):
            l_raw, r_raw = key[:i], key[i:]
            if len(l_raw) == 1 and l_raw != 'a':
                continue
            if len(r_raw) < 2:
                continue
            lw, rw = fixes.get(l_raw, l_raw), fixes.get(r_raw, r_raw)
            lr, rr = ranks.get(lw, 10**9), ranks.get(rw, 10**9)
            if lr < 700 and rr < 700:
                score = _rank_cost(max(lr, rr)) + 28.0
                candidate = f'{lw} {rw}'
                put(auto, candidate, score)
                put(tap, candidate, score)

    return (
        sorted(auto.items(), key=lambda kv: kv[1]),
        sorted(tap.items(), key=lambda kv: kv[1]),
    )


def suggest(word: str, language: str = '', sentence_start: bool = False) -> tuple[str, list[str]]:
    """Return a confident replacement, or '', plus up to three alternatives."""
    if not 2 <= len(word) <= 32 or any(c.isupper() for c in word[1:]):
        return '', []
    key = word.lower().replace('’', "'")
    if not _WORD.fullmatch(key):
        return '', []
    locale = _locale(language)
    ranks, ordered, fixes = _lexicon(locale)
    replacement = fixes.get(key, '')
    if not replacement and key in ("i'm", "i've", "i'll", "i'd"):
        replacement = 'I' + key[1:]

    first = bisect_right(ordered, key)
    end = bisect_left(ordered, key + '\uffff')
    prefixes = nsmallest(3, ordered[first:end], key=ranks.get)
    prefix_entries = [(item, _rank_cost(ranks[item]) + 18.0) for item in prefixes]
    best_prefix = prefixes[0] if prefixes else ''

    known = _is_known_key(key, ranks)
    if not known and not replacement and locale in ('', 'it') and "'" in key:
        prefix, _, stem = key.partition("'")
        if prefix in _IT_ELISIONS and len(stem) >= 2:
            it_ranks, it_ordered, it_fixes = _lexicon('it')
            if stem in it_fixes and ' ' not in it_fixes[stem]:
                replacement = f"{prefix}'{it_fixes[stem]}"
            else:
                if _is_known_key(stem, it_ranks):
                    known = True
                s_first = bisect_right(it_ordered, stem)
                s_end = bisect_left(it_ordered, stem + '\uffff')
                stem_prefixes = nsmallest(3, it_ordered[s_first:s_end], key=it_ranks.get)
                prefix_entries.extend(
                    (f"{prefix}'{p}", _rank_cost(it_ranks[p]) + 18.0) for p in stem_prefixes
                )

    auto_ranked, tap_ranked = ([], [])
    if not known and len(key) >= 3:
        auto_ranked, tap_ranked = _score_typos(key, ranks, fixes)

    if (not replacement and not known and key not in _ALTERNATIVES
            and len(key) >= 4 and (word.islower() or sentence_start) and auto_ranked):
        best_word, best_cost = auto_ranked[0]
        if best_cost <= 122.0:
            if not best_prefix:
                replacement = best_word
            else:
                prefix_cost = _rank_cost(ranks[best_prefix])
                if ((best_word == best_prefix and len(best_prefix) == len(key) + 1 and len(key) >= 6)
                        or (best_word != best_prefix and best_cost <= prefix_cost + 12.0)):
                    replacement = best_word

    def case(item):
        if word[0].isupper():
            item = item[:1].upper() + item[1:]
        return item.replace("'", "’") if '’' in word else item

    if replacement and case(replacement) == word:
        replacement = ''

    choices = []
    seen = set() if replacement else {key}

    def add(item):
        if not item:
            return
        cased = case(item)
        if cased == word:
            return
        norm = cased.lower().replace('’', "'")
        if norm not in seen:
            seen.add(norm)
            choices.append(cased)

    add(replacement)
    if locale in ('', 'en'):
        add(_ALTERNATIVES.get(key))

    merged = list(prefix_entries)
    merged.extend(tap_ranked)
    merged.sort(key=lambda kv: kv[1])
    for item, _ in merged:
        add(item)
        if len(choices) >= 3:
            break
    return case(replacement) if replacement else '', choices[:3]
