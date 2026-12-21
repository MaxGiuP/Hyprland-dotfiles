.pragma library

// Stable keys let the examples change without losing the learner's review history.
var starter = [
    ["slower", "Könnten Sie bitte langsamer sprechen?", "Could you speak more slowly, please?", "Könnten Sie …? makes a polite request. The second verb goes last."],
    ["understand", "Ich habe das nicht verstanden.", "I didn't understand that.", "verstehen → verstanden. Verbs starting with ver- don't add ge-."],
    ["mean", "Was bedeutet das?", "What does that mean?", "bedeuten means to mean. The subject das comes after the verb here."],
    ["repeat", "Kannst du das wiederholen?", "Can you repeat that?", "Use du with a friend. With someone you don't know, try Können Sie …?"],
    ["learning", "Ich lerne seit einem Jahr Deutsch.", "I've been learning German for a year.", "For an ongoing action, use the present tense with seit + dative."],
    ["station", "Wie komme ich zum Bahnhof?", "How do I get to the station?", "der Bahnhof · zum = zu dem. The preposition zu takes the dative."],
    ["train", "Von welchem Gleis fährt der Zug ab?", "Which platform does the train leave from?", "das Gleis · abfahren is separable. In a main clause ab goes at the end."],
    ["change", "Wo muss ich umsteigen?", "Where do I have to change trains?", "With a modal verb like müssen, umsteigen stays together at the end."],
    ["ticket", "Eine Fahrkarte nach Berlin, bitte.", "A ticket to Berlin, please.", "die Fahrkarte · Use nach with most cities and countries."],
    ["miss", "Ich habe den Bus verpasst.", "I missed the bus.", "der Bus becomes den Bus as a direct object."],
    ["order", "Ich hätte gern einen Kaffee.", "I'd like a coffee.", "der Kaffee · einen marks the masculine accusative. Ich hätte gern … is polite."],
    ["bill", "Die Rechnung, bitte.", "The bill, please.", "die Rechnung · You can also say Ich möchte zahlen."],
    ["card", "Kann ich mit Karte zahlen?", "Can I pay by card?", "die Karte · mit always takes the dative."],
    ["cost", "Wie viel kostet das zusammen?", "How much is that altogether?", "wie viel asks about an amount. Wie viele asks about a count."],
    ["bag", "Ich brauche keine Tüte.", "I don't need a bag.", "die Tüte · Negate a noun with kein instead of nicht here."],
    ["later", "Ich rufe dich später an.", "I'll call you later.", "anrufen separates into rufe … an. A future time word allows the present tense."],
    ["meet", "Wollen wir uns morgen treffen?", "Shall we meet tomorrow?", "sich treffen becomes wir treffen uns. After wollen use the infinitive."],
    ["time", "Wann passt es dir?", "When works for you?", "passen takes the dative here. du → dir."],
    ["half", "Es ist halb acht.", "It's half past seven.", "halb acht means halfway to eight. Viertel nach sieben means 7:15."],
    ["late", "Tut mir leid, ich komme zu spät.", "Sorry, I'm running late.", "Es tut mir leid is the full expression. Spoken German often drops Es."],
    ["opinion", "Was hältst du davon?", "What do you think of that?", "etwas von etwas halten asks for an opinion. halten → du hältst."],
    ["because", "Ich bleibe zu Hause, weil es regnet.", "I'm staying home because it's raining.", "weil introduces a subordinate clause. The conjugated verb comes last."],
    ["although", "Obwohl es kalt ist, gehe ich raus.", "Although it's cold, I'm going out.", "The whole obwohl clause takes first position. The main verb gehe follows it."],
    ["yet", "Ich bin noch nicht fertig.", "I'm not ready yet.", "noch nicht means not yet. nicht mehr means no longer."],
    ["idea", "Das klingt nach einer guten Idee.", "That sounds like a good idea.", "die Idee · nach takes the dative. einer guten Idee shows the adjective ending."],
    ["help", "Kann ich dir helfen?", "Can I help you?", "helfen takes a dative object. In formal speech use Ihnen."],
    ["where", "Ich weiß nicht, wo er wohnt.", "I don't know where he lives.", "In an indirect question the conjugated verb moves to the end."],
    ["depends", "Das kommt darauf an.", "That depends.", "auf etwas ankommen · The particle an moves to the end of this main clause."],
    ["used", "Daran muss ich mich erst gewöhnen.", "I need to get used to that first.", "sich an etwas gewöhnen · daran stands in for an + a thing."],
    ["wish", "Wenn ich mehr Zeit hätte, würde ich öfter lesen.", "If I had more time, I'd read more often.", "hätte and würde express a hypothetical situation. The infinitive lesen goes last."],
    ["notice", "Das ist mir gar nicht aufgefallen.", "I didn't notice that at all.", "auffallen takes the dative and forms the perfect with sein."],
    ["looking", "Ich freue mich darauf.", "I'm looking forward to it.", "sich auf etwas freuen refers to the future. sich über etwas freuen is to be glad about it."],
    ["supposed", "Was soll ich jetzt machen?", "What am I supposed to do now?", "sollen can express an expectation or ask for instructions."],
    ["heard", "Hast du schon davon gehört?", "Have you heard about it yet?", "von etwas hören · davon replaces von + a thing or topic."],
    ["remember", "Ich kann mich nicht daran erinnern.", "I can't remember that.", "sich an etwas erinnern · Keep the reflexive pronoun mich with ich."]
].map(row => ({id: row[0], front: row[1], back: row[2], hint: row[3], lang: "de", other: "en"}));

function empty() { return {v: 1, saved: [], reviews: {}, hidden: []}; }

function decode(text) {
    const data = JSON.parse(text);
    if (!data || data.v !== 1 || !Array.isArray(data.saved) || !Array.isArray(data.hidden)
            || !data.reviews || typeof data.reviews !== "object" || Array.isArray(data.reviews)
            || !data.saved.every(c => c && ["front","back","id","lang","other"].every(k => typeof c[k] === "string" && c[k].length))
            || !Object.values(data.reviews).every(r => r && Number.isFinite(r.due) && Number.isFinite(r.last)
                && Number.isInteger(r.days) && r.days >= 0 && Number.isFinite(r.first)))
        throw new Error("Invalid study data");
    return data;
}

function cards(data) {
    return data.saved.concat(starter.filter(card => !data.hidden.includes(card.id)));
}

function language(value) {
    const code = String(value || "").toLowerCase().trim().split(/[-_]/)[0];
    if (["german","deutsch","deu","ger"].includes(code)) return "de";
    if (["english","englisch","eng"].includes(code)) return "en";
    return /^[a-z]{2,3}$/.test(code) ? code : "auto";
}

function phrase(source, translation, sourceLang, targetLang, now) {
    const a = String(source || "").trim(), b = String(translation || "").trim();
    const from = language(sourceLang), to = language(targetLang);
    if (!a || !b || a.length > 2000 || b.length > 2000 || from === to) return null;
    const reverse = to === "de";
    return {id: "user-" + now + "-" + Math.random().toString(36).slice(2,8), personal: true,
        front: reverse ? b : a, back: reverse ? a : b,
        lang: reverse ? to : from, other: reverse ? from : to, hint: ""};
}

function insert(data, card) {
    function key(text) { return text.trim().replace(/\s+/g, " ").toLowerCase(); }
    if (!card || cards(data).some(c => c.lang === card.lang && c.other === card.other
            && key(c.front) === key(card.front) && key(c.back) === key(card.back))) return null;
    return Object.assign({}, data, {saved: [card].concat(data.saved)});
}

function remove(data, id) {
    const reviews = Object.assign({}, data.reviews);
    delete reviews[id];
    return Object.assign({}, data, {saved: data.saved.filter(c => c.id !== id), reviews,
        hidden: starter.some(c => c.id === id) ? data.hidden.concat(id) : data.hidden});
}

function localDay(now, offset) {
    const d = new Date(now);
    return new Date(d.getFullYear(), d.getMonth(), d.getDate() + (offset || 0)).getTime();
}

function grade(data, id, remembered, now) {
    const old = data.reviews[id];
    const previous = old?.days || 0;
    const days = !remembered ? 0 : previous === 0 ? 1 : previous === 1 ? 3 : Math.min(90, 2 * previous + 1);
    const due = days ? localDay(now, days) : now + 300000;
    const review = {days, due, first: old?.first ?? now, last: now};
    return Object.assign({}, data, {reviews: Object.assign({}, data.reviews, {[id]: review})});
}

function reviewed(data, now) {
    const start = localDay(now);
    return Object.values(data.reviews).filter(item => item.last >= start).length;
}

function queue(data, now) {
    const start = localDay(now);
    const shown = starter.filter(c => data.reviews[c.id]?.first >= start).length;
    const all = cards(data), due = [], fresh = [];
    for (const c of all) {
        const old = data.reviews[c.id];
        if (old ? old.due <= now : c.personal) due.push(c);
        else if (!old) fresh.push(c);
    }
    due.sort((a, b) => (data.reviews[a.id]?.due || 0) - (data.reviews[b.id]?.due || 0));
    return due.concat(fresh.slice(0, Math.max(0, 5 - shown)));
}

function matches(a, b, lang) {
    function clean(value) {
        let text = value.trim().toLowerCase().replace(/[.,!?:;…“”„"]/g, "").replace(/[’‘]/g, "'").replace(/\s+/g, " ");
        if (lang === "de") text = text.replace(/ä/g,"ae").replace(/ö/g,"oe").replace(/ü/g,"ue").replace(/ß/g,"ss");
        return text;
    }
    return !!clean(a) && clean(a) === clean(b);
}
