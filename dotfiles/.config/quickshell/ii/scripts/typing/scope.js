.pragma library

// Only the chosen mode leaves Quickshell. All titles stay in the shell.
// Native clients must also supply suitable text-input metadata and a caret.
function classify(appId, title) {
    const id = String(appId || "").toLowerCase();
    if (!id) return "";
    if (/(?:terminal|console|konsole|kitty|foot|alacritty|wezterm|ghostty|xterm|tilix|terminator|rio-terminal|blackbox|ptyxis|kgx|contour|guake|yakuake|warp-terminal|tmux|zellij|tabby|termite|terminology)/.test(id))
        return "";
    if (/(?:^|[._-])(?:code|codium|vscodium|vscode|cursor|zed|atom|emacs|vim|nvim|geany|sublime|kate|kdevelop|jetbrains|android-studio|eclipse|lapce|godot|qtcreator|neovide|positron|windsurf|codex)(?:$|[\s._-])/.test(id))
        return "";
    if (/(?:steam|virt-manager|libreoffice|soffice|gamescope|gameclient|wine|proton-game|lutris|heroic|bottles|minecraft|rpcs3|dolphin-emu|retroarch|sunshine|moonlight|remmina|anydesk|vnc|virtualbox|vmware|freerdp|password|polkit|pinentry|keepass|bitwarden|1password|authenticator|seahorse|vaultwarden|\.exe$)/.test(id))
        return "";
    if (/\b(?:Dockerfile|Makefile|CMakeLists\.txt|Cargo\.lock|PKGBUILD|Procfile|Justfile)\b/i.test(title))
        return "";
    if (/(?:^|[\w-])\.(?:[cm]?[jt]sx?|pyw?|sh|bash|fish|zsh|rb|rs|go|java|kt|php|lua|cpp|cc|cxx|[ch]|hpp|cs|swift|sql|xml|html?|css|scss|vue|svelte|qml|pl|ipynb|jsonc?|ya?ml|toml|conf|ini|env|ps1|properties|desktop|tf|lock|log|diff|patch|tex|asm|dart|scala|r|zig|nix|mdx)(?:$|[\s*·()—–-])/i.test(title))
        return "";
    if (/\b(?:codepen|codesandbox|code editor|source code|code mirror|codemirror|github codespaces|vscode|replit|stackblitz|jsfiddle|gitpod|github\.dev|jupyter|colab|monaco editor|devtools|terminal|web console|ssh|password|passwort|kennwort|passcode|one.time code|verification|two.factor|two.step|authentication|one.time password|payment|checkout|security code|otp|2fa|sign in|log in|anmelden|accedi)\b/i.test(title))
        return "";
    if (/^(org\.xfce\.mousepad|mousepad|gedit|org\.gnome\.gedit)$/.test(id)) {
        if (!/^(?:\*?\s*)(?:[^/]+\.txt|(?:untitled document|untitled|documento \d+ senza nome|unsaved document|ungespeichertes dokument|unbenannt|senza titolo|documento non salvato)(?:\s+\d+)?)(?:\s+[-–—(]|$)/i.test(title))
            return "";
        return "gtk";
    }
    if (/(?:^|[.-])lunar(?:[.-]|$)/.test(id))
        return "gtk-entry";
    // Web clients can reuse an auto-capitalisation hint for both forms
    // and chat. Outside writing contexts require a phrase or spellchecking.
    const writing = /\b(?:chat|chatgpt|claude|gemini|perplexity|messenger|compose|email|inbox|gmail|mail|outlook|messages?|whatsapp|telegram|discord|slack|signal|notion|notes?|writing|docs|writer|draft|proton mail|teams|reddit|youtube|twitter|linkedin|instagram|facebook|forum|comment|reply|post|thread|discussion|translate|deepl|notebooklm|amboss|anki|nachrichten|entwurf|verfassen|messaggi|scrivi|bozza|posta)\b/i.test(title);
    if (/^(?:crx_|brave-[a-z0-9]+-)|(?:^|[.-])(?:brave|chromium|google-chrome|chrome|microsoft-edge|vivaldi|thorium|opera|electron|epiphany)(?:[.-]|$)/.test(id))
        return writing ? "chromium-writing" : "chromium";
    if (/(?:firefox|librewolf|waterfox|zen-browser)/.test(id))
        return writing ? "firefox-writing" : "firefox";
    if (/(?:^|[.-])(?:discord|slack|signal|obsidian|whatsapp|element-desktop|vesktop|teams-for-linux|mailspring|phonelink|antigravity)(?:[.-]|$)/.test(id))
        return "chromium-writing";
    const prose = /(?:texteditor|text-editor|abiword|gnome-notes|apostrophe|journal|notes|thunderbird|evolution|geary|telegram|fractal|gajim|quassel|tokodon|neochat|paperwork|ghostwriter)/.test(id)
        || /\.(?:txt|md|rtf|odt|docx?)(?:$|[\s*·()])/i.test(title);
    return prose ? "prose" : "native";
}
