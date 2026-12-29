//! Offline multilingual word suggestions (EN / DE / IT). Only dictionary entries are cached.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use regex::Regex;

const LETTERS: &[char] = &[
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r', 's',
    't', 'u', 'v', 'w', 'x', 'y', 'z', 'ä', 'ö', 'ü', 'ß', 'à', 'è', 'é', 'ì', 'ò', 'ù', '\'',
];

const IT_KEEP_APO: &[&str] = &["po'", "va'", "fa'", "sta'", "di'", "mo'", "be'", "da'"];

const IT_ELISIONS: &[&str] = &[
    "l", "un", "dell", "all", "dall", "nell", "sull", "coll", "bell", "quell", "quest", "sant",
    "tutt", "nient", "quant", "anch", "d", "c", "s", "m", "t", "v",
];

fn adjacent_chars(c: char) -> &'static str {
    match c {
        'q' => "wa",
        'w' => "qeasd",
        'e' => "wrsdf",
        'r' => "etdfg",
        't' => "ryfghz",
        'y' => "tughjzx",
        'u' => "yihjk",
        'i' => "uojkl",
        'o' => "ipkl",
        'p' => "olöä",
        'a' => "qwszyx",
        's' => "awedxz",
        'd' => "serfcx",
        'f' => "drtgvc",
        'g' => "ftyhbv",
        'h' => "gzujnb",
        'j' => "huikmn",
        'k' => "jiolm",
        'l' => "kopö",
        'z' => "asxtghu",
        'x' => "zsdc",
        'c' => "xdfv",
        'v' => "cfgb",
        'b' => "vghn",
        'n' => "bhjm",
        'm' => "njk",
        'ä' => "ölp",
        'ö' => "älp",
        'ü' => "opl",
        'ß' => "opü",
        _ => "",
    }
}

fn core_words(lang: &str) -> &'static str {
    match lang {
        "en" => "the that this they there their then these them those through things think thanks \
            and you for are have your with can what when where which why how will should could \
            would about just know want some like make time from people because other get into \
            more need all very much please good right great see now say going look only \
            also being really well first last still way too use doing morning afternoon evening \
            today tomorrow yesterday night week later meet meeting home work working hello help \
            happy world words write writing running talk friend friends better before after \
            same every another little long amazing important together something anything \
            everything someone everyone sometimes always never change changed helping keep \
            message messages send sent text typing typed type keyboard language computer desktop \
            screen system android apple settings shortcut shortcuts file folder application \
            applications bluetooth audio calculator overlay notification notifications button \
            connect connected connection window windows configuration search install start \
            restart download update improve improvement improvements problem problems correct \
            correction suggestions autocomplete autocorrect thank again definitely separate \
            different receive especially happen happening already learn languages understand \
            perfect small without sound example number automatically next close select trying \
            issues available enough fix option options feature features function check down \
            up left password error works touch phone game games layout power \
            hyprland quickshell wayland xwayland systemd pipewire wireplumber matugen rofi dunst \
            sidebar sidebars workspace workspaces keybind keybinds dotfile dotfiles gitlab pytest \
            qml lua typescript golang shader shaders opengl debian inverter inverters vfd vfds \
            ibkr memecoin memecoins solana amboss anki cardiology info config sync spec calc \
            antigravity phonelink mailspring mousepad lunar flatpak appimage waybar swaync \
            hyprlock hypridle archlinux tailscale wireguard cloudflare openrouter deepseek \
            notebooklm typesafe abingdon alright gonna wanna kinda sorta",
        "de" => "die der das und ich ist nicht sie den ein eine einen mit für auf dass \
            auch sich was wie kann schon wenn wir noch haben wird du sind oder gut tag morgen \
            heute hallo danke bitte grüße vielen gerne eigentlich vielleicht jetzt immer \
            dieser würde aber machen etwas mehr ganz schön deutsche deutsch kein lassen \
            könnte können alles liebe lieben dir dich nach hier gleich meine richtig \
            schreiben buchstaben wort wörter nachricht nachrichten telefon tastatur \
            sprache bildschirm fenster einstellungen funktioniert automatisch korrektur \
            fehler verbindung ändern zusammen guten abend zeit sehr einfach wichtig \
            groß große großen größer größte größe straße straßen heiß heißt heißen \
            weiß weißt außer außerdem außerhalb schließlich schließen spaß fuß füße \
            gruß grüßen draußen regelmäßig maß maßnahmen süß bloß fließen genießen \
            ließen natürlich überhaupt öffentlich zurück glück stück möchte könnte \
            müsste studium krankenhaus frequenzumrichter",
        "it" => "che non per con una sono come anche più questo questa grazie bene ciao \
            buongiorno buonasera giorno oggi domani ieri quando cosa fare tutto posso \
            molto così sempre ancora perché già basta niente prima dopo voglio vorrei \
            siamo davvero essere hai alla degli delle gli nella proprio meglio tempo \
            scrivere scrittura parole messaggio messaggi lingua italiano sistema tastiera \
            schermo computer telefono funziona funzionalità errore soluzione problema \
            impostazioni correzione automatica aggiornamento correggere esempio insieme \
            lavoro arrivare subito grande piccolo amico amici presto caffè mille \
            università verità realtà facoltà velocità qualità quantità attività \
            possibilità difficoltà opportunità società capacità necessità libertà \
            comunità proprietà responsabilità novità felicità curiosità volontà \
            età metà unità tè cioè poiché finché affinché benché anziché nonché \
            pressoché dopodiché purché ciò però sarà farà avrà potrà dovrà verrà \
            andrò farò sarò lì là sì né sé po'",
        _ => "",
    }
}

fn fixes_table(lang: &str) -> &'static str {
    match lang {
        "en" => "the teh hte thhe\n\
            and adn\ncan cna\nhow hwo\njust jsut\nlike liek\nmind midn\n\
            that taht thta\nthis tihs thsi\nwith wiht wtih\nwhat waht whta\n\
            when wehn whne\nhave ahve hvae\nthey tehy\nyou yuo\nyour yuor\n\
            then tehn\nthere tehre\ntheir thier\nplease pleae plese plaese\n\
            again agian\nbefore befoer\nwould woudl\ncould coudl\nshould shoudl\n\
            about abotu\nsame smae\nbecause becuase becasue becouse becuse\n\
            something somethign somthing somethng\nsometimes someitmes somtimes\n\
            especially especialyl especailly especialy especally\nreally realy\n\
            definitely definately definetely definitley\nreceive recieve\n\
            separate seperate\ntomorrow tomorow tommorow\nweird wierd\n\
            friend freind\naddress adress\nexample exmaple\nspelling speling\n\
            writing writting\nlanguage langauge\nright rigth\n\
            keyboard keybaord keayboard keybord\nandroid andoird andriod androdi\n\
            connect conenct conect\nconnects conencts\nhappening happneing happnein\n\
            options optiosn\nsystem sytem systme\ncomputer copmuter\n\
            notification notifcation\nnotifications notifcations\n\
            improvement improvment\nimprovements improvments\n\
            everything everythig\navailable avaliable availible\n\
            automatically automaticaly\nachieve acheive\nachieves acheives\nachieved acheived\n\
            can't cant cn't ca'nt\nwon't wont wn't wo'nt\ndon't dont dnt dn't do'nt d'ont\n\
            doesn't doesnt dosent dosen't does'nt\ndidn't didnt ddint did'nt\n\
            wouldn't wouldnt would'nt\ncouldn't couldnt could'nt\nshouldn't shouldnt should'nt\n\
            isn't isnt is'nt\nwasn't wasnt was'nt\naren't arent are'nt\nweren't werent were'nt\n\
            hasn't hasnt has'nt\nhaven't havent have'nt\nhadn't hadnt had'nt\n\
            mustn't mustnt\nain't aint\nthat's thats tha'ts\nwhat's whats wha'ts\n\
            there's theres\nhere's heres\nwhere's wheres\nhow's hows\nwho's whos\n\
            he's hes\nshe's shes\nyou're youre your'e\nthey're theyre theyr'e\n\
            we're wer'e\nit's i'ts\nyou've youve\nwe've weve\nthey'll theyll\n\
            you'll youll\nit'll itll\nI've ive iv'e\nI'll il'l\nI'm im\ny'all yall",
        "de" => "nicht nciht nihct nich\nschon shcon\nimmer imemr\neinfach einafch\n\
            machen mahcen\nhaben ahben\ndanke dnake dnkae\nbitte btite bitet\n\
            schön schoen\ngrüße grusse gruesse\nfür fuer\nwürde wuerde\nhätte haette\n\
            können koennen\nvielleicht vieleicht viellicht\nnämlich nähmlich\n\
            eigentlich eingentlich\nbisschen bischen\ntastatur tasttaur\n\
            funktioniert funktiniert\nüber ueber\nüberhaupt ueberhaupt uberhaupt\n\
            natürlich natuerlich naturlich\nöffentlich oeffentlich offentlich\n\
            zurück zurueck zuruck\nglück glueck gluck\nstück stueck\nmöchte moechte\n\
            könnte koennte\nkönnten koennten\nmüsste muesste\nmüssen muessen mussen\n\
            würden wuerden\nhätten haetten\nwäre waere\nwährend waehrend wahrend\n\
            später spaeter spater\nmöglich moeglich moglich\ndürfen duerfen durfen\n\
            früher frueher fruher\nläuft laeuft lauft\nvöllig voellig vollig\n\
            dafür dafuer dafur\ndarüber darueber daruber\ngegenüber gegenueber gegenuber\n\
            zunächst zunaechst zunachst\nübrigens uebrigens ubrigens\n\
            tatsächlich tatsaechlich tatsachlich\nhäufig haeufig haufig\ngefühl gefuehl\n\
            grüßen gruessen grussen\nheißt heisst\nweißt weisst\nStraße strasse\n\
            außerdem ausserdem\nschließlich schliesslich\ndraußen draussen\n\
            regelmäßig regelmaessig\nwahrscheinlich warscheinlich wahrschienlich\n\
            entschuldigung entschuldignug",
        "it" => "ciao cioa\ngrazie graize graziee\nè e'\nc'è c'e c'e'\npo' pò\n\
            perché perche perche'\npiù piu piu'\ncosì cosi cosi'\ngià gia gia'\n\
            può puo puo'\nperò pero'\nciò cio'\ncioè cioe cioe'\nné ne'\n\
            sé se'\nsì si'\nlà la'\nlì li'\ntè te'\ncaffè caffe caffe'\n\
            città citta citta'\npoiché poiche poiche'\nfinché finche finche'\n\
            affinché affinche affinche'\nbenché benche benche'\nanziché anziche anziche'\n\
            nonché nonche nonche'\npressoché pressoche pressoche'\ngiacché giacche giacche'\n\
            sicché sicche sicche'\ndopodiché dopodiche dopodiche' dopodicché\n\
            purché purche purche'\nperciò percio percio'\nchissà chissa chissa'\n\
            università universita universita'\nverità verita verita'\nrealtà realta realta'\n\
            facoltà facolta facolta'\nvelocità velocita velocita'\nqualità qualita qualita'\n\
            quantità quantita quantita'\nattività attivita attivita'\n\
            possibilità possibilita possibilita'\ndifficoltà difficolta difficolta'\n\
            opportunità opportunita opportunita'\nsocietà societa societa'\n\
            capacità capacita capacita'\nlibertà liberta liberta'\ncomunità comunita comunita'\n\
            proprietà proprieta proprieta'\nresponsabilità responsabilita responsabilita'\n\
            novità novita novita'\nfelicità felicita felicita'\ncuriosità curiosita curiosita'\n\
            volontà volonta volonta'\nautorità autorita autorita'\nnecessità necessita'\n\
            età eta'\nmetà meta'\nunità unita'\nsarà sara'\nfarà fara'\navrà avra avra'\n\
            potrà potra potra'\ndovrà dovra dovra'\nverrà verra verra'\n\
            andrò andro'\nfarò faro'\nsarò saro saro'\nanche anhce\nquesto qeusto\n\
            questa qeusta\nsempre semrpe\noggi ogig\ntastiera tastirea\nproblema probelma\n\
            buongiorno buonigorno\ndomani doamni\nsoprattutto sopratutto\n\
            purtroppo purtoppo\nproprio propio\nqualcosa qulacosa\nqualcuno qulacuno\n\
            abbastanza abastanza\ncomunque comuqnue\ndavvero davero\ninsieme inseime\n\
            scuola scoula\narrivederci arivederci\nd'accordo daccordo\nanch'io anchio\n\
            lunedì lunedi lunedi'\nmartedì martedi martedi'\nmercoledì mercoledi mercoledi'\n\
            giovedì giovedi giovedi'\nvenerdì venerdi venerdi'",
        _ => "",
    }
}

fn multiword_fixes(lang: &str) -> &'static [(&'static str, &'static str)] {
    match lang {
        "en" => &[
            ("alot", "a lot"),
            ("aswell", "as well"),
            ("infact", "in fact"),
            ("atleast", "at least"),
            ("eachother", "each other"),
        ],
        "it" => &[
            ("qual'è", "qual è"),
            ("qual'e", "qual è"),
            ("qual'e'", "qual è"),
            ("un'altro", "un altro"),
        ],
        _ => &[],
    }
}

fn alternative_for(key: &str) -> Option<&'static str> {
    match key {
        "im" => Some("I'm"),
        "ill" => Some("I'll"),
        "well" => Some("we'll"),
        "its" => Some("it's"),
        "were" => Some("we're"),
        "lets" => Some("let's"),
        "id" => Some("I'd"),
        "hell" => Some("he'll"),
        "shell" => Some("she'll"),
        "wed" => Some("we'd"),
        _ => None,
    }
}

fn word_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^[a-zäöüßàèéìòù]+(?:'[a-zäöüßàèéìòù]+)?'?$").unwrap())
}

fn default_data_dir() -> PathBuf {
    let home = std::env::var_os("HOME").unwrap_or_default();
    PathBuf::from(home).join(".local/share/ii-typing")
}

fn strip_it_accents(word: &str) -> String {
    let mut out = String::with_capacity(word.len());
    for c in word.chars() {
        out.push(match c {
            'à' => 'a',
            'è' | 'é' => 'e',
            'ì' => 'i',
            'ò' => 'o',
            'ù' => 'u',
            other => other,
        });
    }
    out
}

fn is_known_key(key: &str, ranks: &HashMap<String, i64>) -> bool {
    ranks.contains_key(key) || (key.contains('ß') && ranks.contains_key(&key.replace('ß', "ss")))
}

fn adj(a: char, b: char) -> bool {
    adjacent_chars(a).contains(b) || adjacent_chars(b).contains(a)
}

fn rank_cost(rank: i64) -> f64 {
    10.0 * ((rank as f64) + 1.0).ln()
}

pub fn locale_tag(language: &str) -> &'static str {
    let base = language
        .split('.')
        .next()
        .unwrap_or("")
        .replace('_', "-");
    let first = base.split('-').next().unwrap_or("").to_ascii_lowercase();
    match first.as_str() {
        "en" => "en",
        "de" => "de",
        "it" => "it",
        _ => "",
    }
}

pub fn corrections(language: &str) -> HashMap<String, String> {
    let locale = locale_tag(language);
    let langs: &[&str] = if locale.is_empty() {
        &["en", "de", "it"]
    } else {
        match locale {
            "en" => &["en"],
            "de" => &["de"],
            "it" => &["it"],
            _ => &["en", "de", "it"],
        }
    };
    let mut fixes = HashMap::new();
    for lang in langs {
        for row in fixes_table(lang).lines() {
            let mut parts = row.split_whitespace();
            let Some(correct) = parts.next() else { continue };
            for variant in parts {
                fixes.insert(variant.to_string(), correct.to_string());
            }
        }
        for (k, v) in multiword_fixes(lang) {
            fixes.insert((*k).to_string(), (*v).to_string());
        }
    }
    if locale == "de" {
        fixes.entry("fur".to_string()).or_insert_with(|| "für".to_string());
    }
    fixes
}

struct Lexicon {
    ranks: HashMap<String, i64>,
    ordered: Vec<String>,
    fixes: HashMap<String, String>,
}

fn read_entries(data_dir: &Path, lang: &str) -> Vec<String> {
    let path = data_dir.join(format!("{lang}.txt"));
    let Ok(file) = File::open(path) else {
        return Vec::new();
    };
    let reader = BufReader::new(file);
    let re = word_re();
    let mut out = Vec::new();
    for (i, line) in reader.lines().enumerate() {
        if i >= 30_000 {
            break;
        }
        let Ok(row) = line else { continue };
        let mut fields = row.split_whitespace();
        let (Some(w), Some(freq), None) = (fields.next(), fields.next(), fields.next()) else {
            continue;
        };
        if !freq.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        let item = w.to_lowercase().replace('’', "'");
        let n = item.chars().count();
        if (2..=32).contains(&n) && re.is_match(&item) {
            out.push(item);
        }
    }
    out
}

fn build_lexicon(data_dir: &Path, locale: &str) -> Lexicon {
    let mut ranks: HashMap<String, i64> = HashMap::new();
    let fixes = corrections(locale);
    let active_langs: &[&str] = match locale {
        "en" => &["en"],
        "de" => &["de"],
        "it" => &["it"],
        _ => &["en", "de", "it"],
    };
    let mut lang_entries: HashMap<&str, Vec<String>> = HashMap::new();
    for &lang in active_langs {
        let weight = if !locale.is_empty() || lang == "en" { 1 } else { 3 };
        for (i, item) in core_words(lang).split_whitespace().enumerate() {
            ranks.entry(item.to_string()).or_insert((i as i64) * weight);
        }
        let entries = read_entries(data_dir, lang);
        for (i, item) in entries.iter().enumerate() {
            let score = (i as i64) * weight;
            ranks
                .entry(item.clone())
                .and_modify(|cur| {
                    if score < *cur {
                        *cur = score;
                    }
                })
                .or_insert(score);
        }
        lang_entries.insert(lang, entries);
    }
    for correct in fixes.values() {
        if !correct.contains(' ') {
            ranks.entry(correct.to_lowercase()).or_insert(500);
        }
    }

    let mut known_guard: HashSet<String> = ranks.keys().cloned().collect();
    if locale.is_empty() {
        for lang in ["en", "de", "it"] {
            for w in core_words(lang).split_whitespace() {
                known_guard.insert(w.to_string());
            }
        }
    }

    let mut derived: HashMap<String, String> = HashMap::new();
    if locale.is_empty() || locale == "it" {
        for w in IT_KEEP_APO {
            ranks.entry((*w).to_string()).or_insert(800);
        }
        if let Some(entries) = lang_entries.get("it") {
            for w in entries {
                if !w.chars().any(|c| "àèéìòù".contains(c)) || w.ends_with("chè") {
                    continue;
                }
                let base = strip_it_accents(w);
                let n = base.chars().count();
                let apo = format!("{base}'");
                if n >= 2 && !IT_KEEP_APO.contains(&apo.as_str()) {
                    derived.entry(apo).or_insert_with(|| w.clone());
                }
                if n >= 4 && !known_guard.contains(&base) {
                    derived.entry(base).or_insert_with(|| w.clone());
                }
            }
        }
    }
    if locale.is_empty() || locale == "de" {
        let min_strip = if locale == "de" { 3 } else { 5 };
        if let Some(entries) = lang_entries.get("de") {
            for w in entries.iter().take(6000) {
                if !w.chars().any(|c| "äöü".contains(c)) {
                    continue;
                }
                let dig = w.replace('ä', "ae").replace('ö', "oe").replace('ü', "ue");
                if dig.chars().count() >= 3 && !known_guard.contains(&dig) {
                    derived.entry(dig).or_insert_with(|| w.clone());
                }
                let strip_u = w.replace('ä', "a").replace('ö', "o").replace('ü', "u");
                if strip_u.chars().count() >= min_strip && !known_guard.contains(&strip_u) {
                    derived.entry(strip_u).or_insert_with(|| w.clone());
                }
            }
        }
    }

    let mut effective_fixes = derived;
    effective_fixes.extend(fixes);
    let mut ordered: Vec<String> = ranks.keys().cloned().collect();
    ordered.sort();
    Lexicon {
        ranks,
        ordered,
        fixes: effective_fixes,
    }
}

static CACHE: OnceLock<Mutex<HashMap<String, &'static Lexicon>>> = OnceLock::new();

fn lexicon(locale: &str) -> &'static Lexicon {
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let mut guard = cache.lock().unwrap();
    if let Some(&lex) = guard.get(locale) {
        return lex;
    }
    let built = Box::leak(Box::new(build_lexicon(&default_data_dir(), locale)));
    guard.insert(locale.to_string(), built);
    built
}

fn push_chars(buf: &mut String, chars: &[char]) {
    buf.clear();
    for &c in chars {
        buf.push(c);
    }
}

fn top_prefixes(lex: &Lexicon, key: &str) -> Vec<String> {
    let first = lex.ordered.partition_point(|s| s.as_str() <= key);
    let mut end_key = String::with_capacity(key.len() + 3);
    end_key.push_str(key);
    end_key.push('\u{ffff}');
    let end = lex.ordered.partition_point(|s| s.as_str() < end_key.as_str());
    let mut best: Vec<(&str, i64)> = Vec::with_capacity(4);
    for item in &lex.ordered[first..end] {
        let r = *lex.ranks.get(item.as_str()).unwrap_or(&i64::MAX);
        if best.len() < 3 || r < best.last().unwrap().1 {
            best.push((item.as_str(), r));
            best.sort_by_key(|&(_, rk)| rk);
            if best.len() > 3 {
                best.pop();
            }
        }
    }
    best.into_iter().map(|(s, _)| s.to_string()).collect()
}

fn put_score(map: &mut HashMap<String, f64>, cand: &str, score: f64) {
    match map.get_mut(cand) {
        Some(cur) => {
            if score < *cur {
                *cur = score;
            }
        }
        None => {
            map.insert(cand.to_string(), score);
        }
    }
}

fn score_typos(key: &str, lex: &Lexicon) -> (Vec<(String, f64)>, Vec<(String, f64)>) {
    let mut auto: HashMap<String, f64> = HashMap::new();
    let mut tap: HashMap<String, f64> = HashMap::new();
    let chars: Vec<char> = key.chars().collect();
    let n = chars.len();
    let mut buf = String::with_capacity(key.len() + 4);
    let mut work: Vec<char> = Vec::with_capacity(n + 1);

    // 1. Single adjacent transposition.
    for i in 0..n.saturating_sub(1) {
        if chars[i] == chars[i + 1] {
            continue;
        }
        work.clear();
        work.extend_from_slice(&chars);
        work.swap(i, i + 1);
        push_chars(&mut buf, &work);
        if let Some(&r) = lex.ranks.get(buf.as_str()) {
            let sc = rank_cost(r) + 8.0;
            put_score(&mut auto, &buf, sc);
            put_score(&mut tap, &buf, sc);
        }
    }

    // 2. Single deletion, insertion, substitution.
    for i in 0..=n {
        if i < n {
            // Deletion of chars[i]
            buf.clear();
            for (j, &c) in chars.iter().enumerate() {
                if j != i {
                    buf.push(c);
                }
            }
            if let Some(&r) = lex.ranks.get(buf.as_str()) {
                let ch = chars[i];
                let dup = (i > 0 && ch == chars[i - 1]) || (i + 1 < n && ch == chars[i + 1]);
                let near = dup
                    || (i > 0 && adj(ch, chars[i - 1]))
                    || (i + 1 < n && adj(ch, chars[i + 1]));
                let sc = rank_cost(r) + if dup { 14.0 } else if near { 22.0 } else { 34.0 };
                if near || (n >= 5 && r < 8_000) {
                    put_score(&mut auto, &buf, sc);
                }
                put_score(&mut tap, &buf, sc);
            }
        }

        // Insertion at i
        for &ch in LETTERS {
            buf.clear();
            for &c in &chars[..i] {
                buf.push(c);
            }
            buf.push(ch);
            for &c in &chars[i..] {
                buf.push(c);
            }
            if let Some(&r) = lex.ranks.get(buf.as_str()) {
                let dup = (i > 0 && ch == chars[i - 1]) || (i < n && ch == chars[i]);
                let sc = rank_cost(r) + if dup { 16.0 } else { 26.0 };
                if n >= 4 && r < 22_000 {
                    put_score(&mut auto, &buf, sc);
                }
                put_score(&mut tap, &buf, sc);
            }
            // Substitution of chars[i]
            if i < n && ch != chars[i] {
                buf.clear();
                for &c in &chars[..i] {
                    buf.push(c);
                }
                buf.push(ch);
                for &c in &chars[i + 1..] {
                    buf.push(c);
                }
                if let Some(&r) = lex.ranks.get(buf.as_str()) {
                    let is_adj = adj(ch, chars[i]);
                    let sc = rank_cost(r) + if is_adj { 20.0 } else { 52.0 };
                    if is_adj && r < if n >= 5 { 22_000 } else { 1_000 } {
                        put_score(&mut auto, &buf, sc);
                    }
                    put_score(&mut tap, &buf, sc);
                }
            }
        }
    }

    // 3. Compound 2-edit for longer words.
    let min_auto = auto.values().copied().fold(f64::INFINITY, f64::min);
    if n >= 5 && min_auto > 95.0 {
        let mut s1 = Vec::with_capacity(n);
        for i in 0..n.saturating_sub(1) {
            if chars[i] == chars[i + 1] {
                continue;
            }
            s1.clear();
            s1.extend_from_slice(&chars);
            s1.swap(i, i + 1);

            for j in 0..n.saturating_sub(1) {
                if s1[j] == s1[j + 1] {
                    continue;
                }
                work.clear();
                work.extend_from_slice(&s1);
                work.swap(j, j + 1);
                push_chars(&mut buf, &work);
                if buf != key {
                    if let Some(&r) = lex.ranks.get(buf.as_str()) {
                        if r < 18_000 {
                            let sc = rank_cost(r) + 32.0;
                            put_score(&mut auto, &buf, sc);
                            put_score(&mut tap, &buf, sc);
                        }
                    }
                }
            }
            for j in 0..n {
                buf.clear();
                for (k, &c) in s1.iter().enumerate() {
                    if k != j {
                        buf.push(c);
                    }
                }
                if let Some(&r) = lex.ranks.get(buf.as_str()) {
                    if r < 10_000 {
                        let sc = rank_cost(r) + 38.0;
                        put_score(&mut auto, &buf, sc);
                        put_score(&mut tap, &buf, sc);
                    }
                }
                for rep in adjacent_chars(s1[j]).chars() {
                    buf.clear();
                    for &c in &s1[..j] {
                        buf.push(c);
                    }
                    buf.push(rep);
                    for &c in &s1[j + 1..] {
                        buf.push(c);
                    }
                    if let Some(&r) = lex.ranks.get(buf.as_str()) {
                        if r < 12_000 {
                            let sc = rank_cost(r) + 34.0;
                            put_score(&mut auto, &buf, sc);
                            put_score(&mut tap, &buf, sc);
                        }
                    }
                }
            }
        }
    }

    // 4. Run-together two-word split.
    let min_auto = auto.values().copied().fold(f64::INFINITY, f64::min);
    if n >= 5 && min_auto > 95.0 {
        for i in 1..n - 1 {
            let l_raw: String = chars[..i].iter().collect();
            let r_raw: String = chars[i..].iter().collect();
            if l_raw.chars().count() == 1 && l_raw != "a" {
                continue;
            }
            if r_raw.chars().count() < 2 {
                continue;
            }
            let lw = lex.fixes.get(&l_raw).map(String::as_str).unwrap_or(&l_raw);
            let rw = lex.fixes.get(&r_raw).map(String::as_str).unwrap_or(&r_raw);
            let lr = lex.ranks.get(lw).copied().unwrap_or(1_000_000_000);
            let rr = lex.ranks.get(rw).copied().unwrap_or(1_000_000_000);
            if lr < 700 && rr < 700 {
                let sc = rank_cost(lr.max(rr)) + 28.0;
                let cand = format!("{lw} {rw}");
                put_score(&mut auto, &cand, sc);
                put_score(&mut tap, &cand, sc);
            }
        }
    }

    let mut auto_vec: Vec<(String, f64)> = auto.into_iter().collect();
    auto_vec.sort_by(|a, b| a.1.total_cmp(&b.1));
    let mut tap_vec: Vec<(String, f64)> = tap.into_iter().collect();
    tap_vec.sort_by(|a, b| a.1.total_cmp(&b.1));
    (auto_vec, tap_vec)
}

pub fn is_known_word(word: &str, language: &str) -> bool {
    is_known_word_in(lexicon(locale_tag(language)), word, language)
}

fn is_known_word_in(lex: &Lexicon, word: &str, language: &str) -> bool {
    let key = word.to_lowercase().replace('’', "'");
    if key.is_empty() {
        return false;
    }
    if is_known_key(&key, &lex.ranks) {
        return true;
    }
    let locale = locale_tag(language);
    if (locale.is_empty() || locale == "it") && key.contains('\'') {
        if let Some((prefix, stem)) = key.split_once('\'') {
            if IT_ELISIONS.contains(&prefix) && stem.chars().count() >= 2 {
                let it_lex = lexicon("it");
                return is_known_key(stem, &it_lex.ranks);
            }
        }
    }
    false
}

pub fn suggest(word: &str, language: &str, sentence_start: bool) -> (String, Vec<String>) {
    suggest_in(lexicon(locale_tag(language)), word, language, sentence_start)
}

fn suggest_in(
    lex: &Lexicon,
    word: &str,
    language: &str,
    sentence_start: bool,
) -> (String, Vec<String>) {
    let mut chars = word.chars();
    let Some(first_ch) = chars.next() else {
        return (String::new(), Vec::new());
    };
    let rest_has_upper = chars.any(|c| c.is_uppercase());
    let char_len = word.chars().count();
    if !(2..=32).contains(&char_len) || rest_has_upper {
        return (String::new(), Vec::new());
    }
    let key = word.to_lowercase().replace('’', "'");
    if !word_re().is_match(&key) {
        return (String::new(), Vec::new());
    }
    let locale = locale_tag(language);

    let mut replacement = lex.fixes.get(&key).cloned().unwrap_or_default();
    if replacement.is_empty() && matches!(key.as_str(), "i'm" | "i've" | "i'll" | "i'd") {
        replacement = format!("I{}", &key[1..]);
    }

    let prefixes = top_prefixes(lex, &key);
    let mut prefix_entries: Vec<(String, f64)> = prefixes
        .iter()
        .map(|p| (p.clone(), rank_cost(lex.ranks[p]) + 18.0))
        .collect();
    let best_prefix = prefixes.first().cloned().unwrap_or_default();

    let mut known = is_known_key(&key, &lex.ranks);
    if !known && replacement.is_empty() && (locale.is_empty() || locale == "it") {
        if let Some((prefix, stem)) = key.split_once('\'') {
            if IT_ELISIONS.contains(&prefix) && stem.chars().count() >= 2 {
                let it_lex = lexicon("it");
                if let Some(stem_fix) = it_lex.fixes.get(stem) {
                    if !stem_fix.contains(' ') {
                        replacement = format!("{prefix}'{stem_fix}");
                    }
                } else {
                    if is_known_key(stem, &it_lex.ranks) {
                        known = true;
                    }
                    for p in top_prefixes(it_lex, stem) {
                        let cost = rank_cost(it_lex.ranks[&p]) + 18.0;
                        prefix_entries.push((format!("{prefix}'{p}"), cost));
                    }
                }
            }
        }
    }

    let key_len = key.chars().count();
    let (auto_ranked, tap_ranked) = if !known && key_len >= 3 {
        score_typos(&key, lex)
    } else {
        (Vec::new(), Vec::new())
    };

    let word_is_lower = word.chars().all(|c| !c.is_uppercase());
    if replacement.is_empty()
        && !known
        && alternative_for(&key).is_none()
        && key_len >= 4
        && (word_is_lower || sentence_start)
        && !auto_ranked.is_empty()
    {
        let (best_word, best_cost) = &auto_ranked[0];
        if *best_cost <= 122.0 {
            if best_prefix.is_empty() {
                replacement = best_word.clone();
            } else {
                let prefix_cost = rank_cost(lex.ranks[&best_prefix]);
                if (best_word == &best_prefix
                    && best_prefix.chars().count() == key_len + 1
                    && key_len >= 6)
                    || (best_word != &best_prefix && *best_cost <= prefix_cost + 12.0)
                {
                    replacement = best_word.clone();
                }
            }
        }
    }

    let has_curly = word.contains('’');
    let first_upper = first_ch.is_uppercase();
    let apply_case = |item: &str| -> String {
        let mut s = if first_upper {
            let mut it = item.chars();
            match it.next() {
                Some(c) => {
                    let mut out: String = c.to_uppercase().collect();
                    out.push_str(it.as_str());
                    out
                }
                None => String::new(),
            }
        } else {
            item.to_string()
        };
        if has_curly {
            s = s.replace('\'', "’");
        }
        s
    };

    if !replacement.is_empty() && apply_case(&replacement) == word {
        replacement.clear();
    }

    let mut choices: Vec<String> = Vec::with_capacity(3);
    let mut seen: HashSet<String> = HashSet::new();
    if replacement.is_empty() {
        seen.insert(key.clone());
    }

    let mut add = |item: &str| -> bool {
        if item.is_empty() || choices.len() >= 3 {
            return choices.len() >= 3;
        }
        let cased = apply_case(item);
        if cased == word {
            return false;
        }
        let norm = cased.to_lowercase().replace('’', "'");
        if seen.insert(norm) {
            choices.push(cased);
        }
        choices.len() >= 3
    };

    if !replacement.is_empty() {
        add(&replacement);
    }
    if locale.is_empty() || locale == "en" {
        if let Some(alt) = alternative_for(&key) {
            add(alt);
        }
    }

    prefix_entries.extend(tap_ranked);
    prefix_entries.sort_by(|a, b| a.1.total_cmp(&b.1));
    for (item, _) in prefix_entries {
        if add(&item) {
            break;
        }
    }

    let final_rep = if replacement.is_empty() {
        String::new()
    } else {
        apply_case(&replacement)
    };
    (final_rep, choices)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn common_typos_and_contractions() {
        for (typo, expected) in [
            ("teh", "the"),
            ("waht", "what"),
            ("keybaord", "keyboard"),
            ("recieve", "receive"),
            ("androdi", "android"),
            ("somethign", "something"),
            ("becuase", "because"),
            ("seperate", "separate"),
            ("Teh", "The"),
            ("Dont", "Don't"),
            ("ive", "I've"),
            ("im", "I'm"),
            ("canyou", "can you"),
            ("perche", "perché"),
            ("grusse", "grüße"),
            ("strasse", "Straße"),
        ] {
            let (fix, opts) = suggest(typo, "", false);
            assert_eq!(fix, expected, "typo={typo}");
            assert_eq!(opts.first().map(String::as_str), Some(expected), "opts for {typo}");
        }
        assert_eq!(suggest("im", "de", false).0, "");
        assert_eq!(suggest("im", "it", false).0, "");
        assert_eq!(suggest("fur", "de", false).0, "für");
    }

    #[test]
    fn nonwords_and_valid_words_stay_untouched() {
        for tok in ["", "TEH", "CLI", "gpu_v2", "myName", "https://teh.test", "12345", "a1b"] {
            assert_eq!(suggest(tok, "", false), (String::new(), Vec::new()), "tok={tok}");
        }
        for valid in ["Arianna", "its", "then", "from", "were", "schon", "schön", "Straße", "ciao", "po'"] {
            assert_eq!(suggest(valid, "", false).0, "", "valid={valid}");
        }
    }

    #[test]
    fn italian_elisions_and_optional_lexicon() {
        assert_eq!(suggest("dell'universita", "", false).0, "dell'università");
        assert_eq!(suggest("qual'è", "", false).0, "qual è");
        let tmp = std::env::temp_dir().join(format!("ii-fast-lex-{}", std::process::id()));
        let _ = std::fs::create_dir_all(&tmp);
        std::fs::write(tmp.join("en.txt"), "telescope 400\ntelescopic 300\ntelegraph 100\n").unwrap();
        let lex = build_lexicon(&tmp, "en");
        let (fix, opts) = suggest_in(&lex, "teles", "en", false);
        assert_eq!(fix, "");
        assert_eq!(&opts[..2], &["telescope".to_string(), "telescopic".to_string()]);
        assert_eq!(suggest_in(&lex, "telescpoe", "en", false).0, "telescope");
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
