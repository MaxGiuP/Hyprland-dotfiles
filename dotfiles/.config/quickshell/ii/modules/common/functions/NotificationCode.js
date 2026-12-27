// Match an adjacent verification label, never the first number in a message.
// Keep an unqualified "code" limited to a heading or "your code" wording.
const label = "(?:" + [
    /otp|[2m]fa|one[- ]time (?:password|passcode|pin|code)|passcode/,
    /(?:verification|confirmation|authentication|security|login|sign[- ]?in|access|auth|two[- ](?:factor|step)|temporary|password reset) (?:code|pin|passcode)/,
    /(?:apple id|steam guard|whatsapp|telegram|signal|google) code/,
    /codice (?:(?:di )?(?:verifica|accesso|sicurezza|conferma|autenticazione)|monouso)/,
    /(?:bestätigungs|sicherheits|anmelde|verifizierungs|einmal|zugangs|login)[- ]?(?:code|pin)|einmalpasswort/,
    /code de (?:vérification|sécurité|connexion|confirmation)|código de (?:verificación|seguridad|acceso|confirmación)/
].map(pattern => pattern.source).join("|") + ")"

const serviceQualifier = "(?:\\s+(?:(?:for|per|für|pour|para)\\s+)?(?!(?:failed|error|expired|expires|invalid|ending|scaduto|fehlgeschlagen|ungültig)\\b)[A-Za-z][\\w.+-]{1,24})?"

const beforeCode = new RegExp("(?:\\b" + label + serviceQualifier
    + "|\\b(?:your code|(?:il|tuo) codice|dein code|ihr code)|(?:^|[.!?:\\n]) *(?:code|codice))$", "i")
const afterCode = new RegExp("^ (?:is (?:your |the )?|ist (?:dein |ihr )?|è (?:il tuo |il )?|est (?:votre |le )?|es (?:tu |el )?)"
    + "(?:(?:[\\w-]+ ){0,2}" + label + "|code|codice)\\b", "i")

function plain(value) {
    return String(value ?? "")
        .replace(/&amp;/gi, "&")
        .replace(/&lt;/gi, "<").replace(/&gt;/gi, ">")
        .replace(/<[^<>]{1,512}>/g, " ")
        .replace(/&(?:nbsp|#160|#xA0);/gi, " ")
        .replace(/(?:https?:\/\/|www\.)\S+/gi, " URL ")
        .replace(/[\u200b-\u200f\u2066-\u2069\ufeff]/g, "")
        .replace(/[^\S\n]+/g, " ").trim()
}

function extract(summary, body) {
    // Bound work on long notifications and avoid cutting off a longer token.
    if ((summary?.length ?? 0) + (body?.length ?? 0) > 8192)
        return ""

    const text = plain(summary) + "\n" + plain(body)
    const tokens = /\b(?:\d{3}[ -]\d{3}|\d{4}[ -]\d{4}|\d{2}(?:[ -]\d{2}){1,3}|\d(?: \d){3,7}|\d{4,8}|[A-Z0-9]{5,8})\b/g
    let code = ""
    let match
    while ((match = tokens.exec(text)) !== null) {
        if (!/\d/.test(match[0]))
            continue

        const left = text.slice(Math.max(0, match.index - 100), match.index)
        const right = text.slice(tokens.lastIndex, tokens.lastIndex + 100)
        // Reject fragments of phone numbers, dates, prices and identifiers.
        if (/(?:\+|\d[ .,:/-])$/.test(left) || /^(?:[ .,:/-]\d|-[A-Za-z])/.test(right))
            continue

        const prefix = left.replace(/(?:\s+(?:is|ist|lautet|è|est|es))?\s*[:#-]?\s*(?:G-)?$/i, "")
        if (!beforeCode.test(prefix) && !afterCode.test(right))
            continue

        const candidate = match[0].replace(/[ -]/g, "")
        if (code && candidate !== code)
            return ""
        code = candidate
    }
    return code
}
