import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 760

    property int currentTab: 0
    property var defaults: ({})
    property var pendingDefaults: ({})
    property var installedDesktopIds: []
    property var pendingDesktopIds: []
    property var desktopMeta: ({})
    property var pendingDesktopMeta: ({})
    property var startupServices: []
    property var pendingStartupServices: []
    property var autostartEntries: []
    property var pendingAutostartEntries: []
    property bool defaultsLoading: false
    property bool startupLoading: false
    property string defaultStatus: ""
    property string startupStatus: ""

    readonly property var tabs: [
        { name: Translation.tr("Defaults"), icon: "apps" },
        { name: Translation.tr("Startup"), icon: "rocket_launch" }
    ]

    readonly property var defaultKinds: [
        {
            key: "web",
            title: Translation.tr("Web links"),
            icon: "language",
            mime: "x-scheme-handler/https",
            mimes: ["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml", "x-scheme-handler/about", "x-scheme-handler/unknown", "x-scheme-handler/webcal"],
            candidates: [
                { id: "brave-browser.desktop", name: "Brave", appIcon: "brave-desktop" },
                { id: "firefox.desktop", name: "Firefox", appIcon: "firefox" },
                { id: "chromium.desktop", name: "Chromium", appIcon: "chromium" },
                { id: "google-chrome.desktop", name: "Google Chrome", appIcon: "google-chrome" },
                { id: "com.google.Chrome.desktop", name: "Google Chrome", appIcon: "google-chrome" },
                { id: "org.gnome.Epiphany.desktop", name: "GNOME Web", appIcon: "org.gnome.Epiphany" },
                { id: "zen-browser.desktop", name: "Zen Browser", appIcon: "zen-browser" }
            ]
        },
        {
            key: "mail",
            title: Translation.tr("Email links"),
            icon: "mail",
            mime: "x-scheme-handler/mailto",
            mimes: ["x-scheme-handler/mailto", "message/rfc822"],
            candidates: [
                { id: "io.github.linmax.LightbirdMail.desktop", name: "Lightbird Mail", appIcon: "mail-unread" },
                { id: "io.github.MaxGiuP.QuickMail.desktop", name: "QuickMail", appIcon: "mail-unread" },
                { id: "com.getmailspring.Mailspring.desktop", name: "Mailspring", appIcon: "mailspring" },
                { id: "Mailspring.desktop", name: "Mailspring", appIcon: "mailspring" },
                { id: "thunderbird.desktop", name: "Thunderbird", appIcon: "thunderbird" },
                { id: "org.mozilla.Thunderbird.desktop", name: "Thunderbird", appIcon: "org.mozilla.Thunderbird" },
                { id: "org.gnome.Evolution.desktop", name: "Evolution", appIcon: "evolution" },
                { id: "org.kde.kmail2.desktop", name: "KMail", appIcon: "kmail" },
                { id: "org.gnome.Geary.desktop", name: "Geary", appIcon: "org.gnome.Geary" }
            ]
        },
        {
            key: "files",
            title: Translation.tr("Folders"),
            icon: "folder",
            mime: "inode/directory",
            mimes: ["inode/directory"],
            candidates: [
                { id: "lunar.desktop", name: "Lunar", appIcon: `${Quickshell.env("HOME")}/.local/opt/lunar/lunar.svg` },
                { id: "org.kde.dolphin.desktop", name: "Dolphin", appIcon: "org.kde.dolphin" },
                { id: "org.gnome.Nautilus.desktop", name: Translation.tr("Files"), appIcon: "org.gnome.Nautilus" },
                { id: "thunar.desktop", name: "Thunar", appIcon: "org.xfce.thunar" },
                { id: "pcmanfm-qt.desktop", name: "PCManFM-Qt", appIcon: "pcmanfm-qt" },
                { id: "pcmanfm.desktop", name: "PCManFM", appIcon: "system-file-manager" },
                { id: "yazi.desktop", name: "Yazi", appIcon: "yazi" },
                { id: "com.thisisgm.flea.desktop", name: "Flea", appIcon: "com.thisisgm.flea" }
            ]
        },
        {
            key: "pdf",
            title: Translation.tr("PDF documents"),
            icon: "picture_as_pdf",
            mime: "application/pdf",
            mimes: ["application/pdf", "application/x-bzpdf", "application/x-gzpdf", "application/x-xzpdf", "application/x-ext-pdf", "image/vnd.djvu", "image/vnd.djvu+multipage", "application/vnd.comicbook+zip", "application/vnd.comicbook-rar", "application/x-cbz", "application/x-cbr", "application/x-cb7", "application/x-cbt"],
            candidates: [
                { id: "org.gnome.Papers.desktop", name: Translation.tr("Document Viewer"), appIcon: "org.gnome.Papers" },
                { id: "org.kde.okular.desktop", name: "Okular", appIcon: "okular" },
                { id: "org.pwmt.zathura.desktop", name: "Zathura", appIcon: "org.pwmt.zathura" },
                { id: "xreader.desktop", name: "Xreader", appIcon: "xreader" },
                { id: "com.github.xournalpp.xournalpp.desktop", name: "Xournal++", appIcon: "com.github.xournalpp.xournalpp" },
                { id: "wps-office-pdf.desktop", name: "WPS PDF", appIcon: "wps-office2023-pdfmain" }
            ]
        },
        {
            key: "images",
            title: Translation.tr("Images"),
            icon: "image",
            mime: "image/png",
            mimes: ["image/png", "image/jpeg", "image/jpg", "image/pjpeg", "image/webp", "image/gif", "image/svg+xml", "image/svg+xml-compressed", "image/avif", "image/heif", "image/heic", "image/jxl", "image/bmp", "image/x-bmp", "image/tiff", "image/vnd.microsoft.icon", "image/x-icon", "image/qoi", "image/x-qoi", "image/apng", "image/x-portable-anymap", "image/x-portable-bitmap", "image/x-portable-graymap", "image/x-portable-pixmap", "image/x-tga", "image/x-exr", "image/x-dds"],
            candidates: [
                { id: "org.gnome.Loupe.desktop", name: Translation.tr("Image Viewer"), appIcon: "org.gnome.Loupe" },
                { id: "org.kde.gwenview.desktop", name: "Gwenview", appIcon: "gwenview" },
                { id: "satty.desktop", name: "Satty", appIcon: "satty" }
            ]
        },
        {
            key: "video",
            title: Translation.tr("Video"),
            icon: "movie",
            mime: "video/mp4",
            mimes: ["video/mp4", "video/x-matroska", "video/mkv", "video/webm", "video/quicktime", "video/x-msvideo", "video/avi", "video/vnd.avi", "video/mpeg", "video/x-mpeg2", "video/mp2t", "video/x-m4v", "video/x-flv", "video/3gp", "video/3gpp", "video/3gpp2", "video/ogg", "video/x-ogm+ogg", "video/x-theora+ogg", "video/x-ms-wmv", "video/x-ms-asf", "application/x-matroska", "application/x-extension-mp4", "application/vnd.apple.mpegurl"],
            candidates: [
                { id: "org.gnome.Showtime.desktop", name: "Showtime (Video Player)", appIcon: "org.gnome.Showtime" },
                { id: "io.github.celluloid_player.Celluloid.desktop", name: "Celluloid", appIcon: "io.github.celluloid_player.Celluloid" },
                { id: "mpv.desktop", name: "mpv", appIcon: "mpv" },
                { id: "vlc.desktop", name: "VLC", appIcon: "vlc" },
                { id: "org.kde.haruna.desktop", name: "Haruna", appIcon: "haruna" }
            ]
        },
        {
            key: "audio",
            title: Translation.tr("Audio & Music"),
            icon: "music_note",
            mime: "audio/mpeg",
            mimes: ["audio/mpeg", "audio/mp3", "audio/x-mp3", "audio/mp2", "audio/x-mp2", "audio/flac", "audio/x-flac", "audio/wav", "audio/x-wav", "audio/x-pn-wav", "audio/vnd.wave", "audio/ogg", "audio/vorbis", "audio/x-vorbis", "audio/x-vorbis+ogg", "audio/opus", "audio/x-opus+ogg", "audio/mp4", "audio/m4a", "audio/x-m4a", "audio/x-m4b", "audio/aac", "audio/x-aac", "audio/webm", "audio/x-ape", "audio/x-wavpack", "audio/aiff", "audio/x-aiff", "audio/x-pn-aiff", "audio/x-speex", "audio/x-mpegurl", "audio/mpegurl", "audio/x-scpls"],
            candidates: [
                { id: "io.bassi.Amberol.desktop", name: "Amberol", appIcon: "io.bassi.Amberol" },
                { id: "org.gnome.Decibels.desktop", name: "Decibels", appIcon: "org.gnome.Decibels" },
                { id: "io.github.celluloid_player.Celluloid.desktop", name: "Celluloid", appIcon: "io.github.celluloid_player.Celluloid" },
                { id: "mpv.desktop", name: "mpv", appIcon: "mpv" },
                { id: "vlc.desktop", name: "VLC", appIcon: "vlc" }
            ]
        },
        {
            key: "archives",
            title: Translation.tr("Archives"),
            icon: "folder_zip",
            mime: "application/zip",
            mimes: ["application/zip", "application/x-zip-compressed", "application/x-7z-compressed", "application/x-tar", "application/x-compressed-tar", "application/gzip", "application/x-gzip", "application/x-bzip", "application/x-bzip2", "application/x-bzip-compressed-tar", "application/x-xz", "application/x-xz-compressed-tar", "application/zstd", "application/x-zstd-compressed-tar", "application/vnd.rar", "application/x-rar", "application/x-rar-compressed"],
            candidates: [
                { id: "org.gnome.FileRoller.desktop", name: "File Roller", appIcon: "org.gnome.FileRoller" },
                { id: "org.kde.ark.desktop", name: "Ark", appIcon: "ark" }
            ]
        },
        {
            key: "text",
            title: Translation.tr("Text & Code"),
            icon: "description",
            mime: "text/plain",
            mimes: ["text/plain", "text/markdown", "application/json", "application/ld+json", "application/x-yaml", "text/yaml", "text/x-yaml", "application/toml", "text/x-toml", "application/xml", "text/xml", "text/x-python", "text/x-shellscript", "application/x-shellscript", "text/x-c", "text/x-c++", "text/x-csrc", "text/x-c++src", "text/x-chdr", "text/x-c++hdr", "text/x-java", "text/x-rust", "text/x-go", "text/x-lua", "text/x-cmake", "text/x-makefile", "text/css", "text/javascript", "application/javascript", "text/x-tex", "application/x-docbook+xml"],
            candidates: [
                { id: "org.gnome.TextEditor.desktop", name: "Text Editor", appIcon: "org.gnome.TextEditor" },
                { id: "antigravity.desktop", name: "Antigravity", appIcon: "antigravity" },
                { id: "codium.desktop", name: "VSCodium", appIcon: "vscodium" },
                { id: "code-oss.desktop", name: "Code - OSS", appIcon: "code-oss" },
                { id: "org.neovim.nvim.desktop", name: "Neovim", appIcon: "nvim" }
            ]
        }
    ]

    function applySubTab(subTab, sectionId = "") {
        currentTab = Math.max(0, Math.min(Number(subTab), tabs.length - 1))
        contentY = 0
    }

    function refreshDefaults() {
        defaultsReadProc.running = false
        defaultsReadProc.running = true
    }

    function refreshStartup() {
        startupReadProc.running = false
        startupReadProc.running = true
    }

    function desktopLabel(desktopId) {
        return String(desktopId || "")
            .replace(/\.desktop$/i, "")
            .replace(/^org\.(kde|gnome|mozilla)\./i, "")
            .replace(/^io\.github\.[^.]+\./i, "")
            .replace(/[._-]+/g, " ")
    }

    function iconForDesktopId(desktopId, hintIcon = "") {
        const cleanId = String(desktopId || "").trim()
        if (cleanId.length === 0)
            return hintIcon || ""
        const meta = root.desktopMeta[cleanId]
        if (meta && meta.icon && Quickshell.iconPath(meta.icon, true))
            return meta.icon
        const stem = cleanId.replace(/\.desktop$/i, "")
        const de = DesktopEntries.byId(stem) ?? DesktopEntries.byId(cleanId)
        if (de && de.icon && Quickshell.iconPath(de.icon, true))
            return de.icon
        if (hintIcon && Quickshell.iconPath(hintIcon, true))
            return hintIcon
        if (Quickshell.iconPath(stem, true))
            return stem
        const shortStem = stem.split(".").pop() || ""
        if (shortStem.length > 0 && Quickshell.iconPath(shortStem.toLowerCase(), true))
            return shortStem.toLowerCase()
        const guessed = AppSearch.guessIcon(stem)
        if (guessed && Quickshell.iconPath(guessed, true))
            return guessed
        return (meta && meta.icon) ? meta.icon : (hintIcon || "")
    }

    function choicesFor(entry) {
        const current = defaults[entry.key] || ""
        const seen = ({})
        const seenNames = ({})
        const choices = []
        const pushChoice = (id, name, hintIcon, currentOnly = false) => {
            if (!id || seen[id])
                return
            const meta = root.desktopMeta[id]
            const resolvedName = name || (meta && meta.name) || desktopLabel(id)
            const nameKey = String(resolvedName).trim().toLowerCase()
            if (seenNames[nameKey] !== undefined && id !== current)
                return
            const item = {
                id: id,
                name: resolvedName,
                appIcon: root.iconForDesktopId(id, hintIcon),
                fallbackIcon: entry.icon,
                currentOnly: currentOnly
            }
            seen[id] = true
            if (seenNames[nameKey] !== undefined && id === current) {
                choices[seenNames[nameKey]] = item
                return
            }
            seenNames[nameKey] = choices.length
            choices.push(item)
        }

        for (const candidate of entry.candidates) {
            if (installedDesktopIds.indexOf(candidate.id) >= 0)
                pushChoice(candidate.id, candidate.name, candidate.appIcon)
        }

        for (const id of installedDesktopIds) {
            if (seen[id])
                continue
            const meta = root.desktopMeta[id]
            if (meta && Array.isArray(meta.keys) && meta.keys.indexOf(entry.key) >= 0)
                pushChoice(id, meta.name, meta.icon)
        }

        if (current.length > 0 && !seen[current]) {
            const meta = root.desktopMeta[current]
            choices.unshift({
                id: current,
                name: (meta && meta.name) ? meta.name : desktopLabel(current),
                appIcon: root.iconForDesktopId(current, ""),
                fallbackIcon: entry.icon,
                currentOnly: installedDesktopIds.indexOf(current) < 0
            })
        }
        return choices
    }

    function setDefault(entry, desktopId) {
        const current = defaults[entry.key] || ""
        if (desktopId === current)
            return
        const allowed = choicesFor(entry).some(candidate => candidate.id === desktopId && !candidate.currentOnly)
            && installedDesktopIds.indexOf(desktopId) >= 0
        if (!allowed || defaultWriteProc.running)
            return

        defaultStatus = Translation.tr("Setting %1…").arg(entry.title)
        defaultWriteProc.categoryTitle = entry.title
        defaultWriteProc.desktopId = desktopId
        defaultWriteProc.mimeTypes = (Array.isArray(entry.mimes) && entry.mimes.length > 0) ? entry.mimes : [entry.mime]
        defaultWriteProc.running = true
    }

    Component.onCompleted: {
        refreshDefaults()
        refreshStartup()
    }

    Process {
        id: defaultsReadProc
        command: ["python3", "-c",
            "import os, pathlib, subprocess\n" +
            "mimes = [('web','x-scheme-handler/https'),('mail','x-scheme-handler/mailto'),('files','inode/directory'),('pdf','application/pdf'),('images','image/png'),('video','video/mp4'),('audio','audio/mpeg'),('archives','application/zip'),('text','text/plain')]\n" +
            "for k, m in mimes:\n" +
            "    try:\n" +
            "        r = subprocess.run(['xdg-mime','query','default',m], capture_output=True, text=True, timeout=2)\n" +
            "        val = r.stdout.strip()\n" +
            "    except Exception:\n" +
            "        val = ''\n" +
            "    print(f'default\\t{k}\\t{val}')\n" +
            "dirs = [pathlib.Path.home()/'.local/share/applications', pathlib.Path('/var/lib/flatpak/exports/share/applications'), pathlib.Path('/usr/local/share/applications'), pathlib.Path('/usr/share/applications')]\n" +
            "seen = set()\n" +
            "for d in dirs:\n" +
            "    if not d.is_dir(): continue\n" +
            "    for p in sorted(d.glob('*.desktop')):\n" +
            "        if p.name in seen: continue\n" +
            "        seen.add(p.name)\n" +
            "        name = icon = mstr = cstr = nodisp = ''\n" +
            "        in_entry = False\n" +
            "        try:\n" +
            "            lines = p.read_text(encoding='utf-8', errors='ignore').splitlines()\n" +
            "        except Exception:\n" +
            "            continue\n" +
            "        for raw in lines:\n" +
            "            s = raw.strip()\n" +
            "            if s.startswith('['):\n" +
            "                if in_entry: break\n" +
            "                in_entry = (s == '[Desktop Entry]')\n" +
            "                continue\n" +
            "            if not in_entry or '=' not in s: continue\n" +
            "            k, v = s.split('=', 1)\n" +
            "            k, v = k.strip(), v.strip().replace('\\t', ' ')\n" +
            "            if k == 'Name' and not name: name = v\n" +
            "            elif k == 'Icon': icon = v\n" +
            "            elif k == 'MimeType': mstr = v\n" +
            "            elif k == 'Categories': cstr = v\n" +
            "            elif k == 'NoDisplay': nodisp = v.lower()\n" +
            "        ms = set(filter(None, mstr.split(';')))\n" +
            "        cs = set(filter(None, cstr.split(';')))\n" +
            "        keys = []\n" +
            "        if nodisp != 'true':\n" +
            "            if 'x-scheme-handler/https' in ms or 'WebBrowser' in cs: keys.append('web')\n" +
            "            if 'x-scheme-handler/mailto' in ms and 'WebBrowser' not in cs: keys.append('mail')\n" +
            "            if 'inode/directory' in ms and 'FileManager' in cs: keys.append('files')\n" +
            "            if 'application/pdf' in ms and ('Viewer' in cs or 'Office' in cs) and 'Graphics' not in cs: keys.append('pdf')\n" +
            "            if 'image/png' in ms and 'Viewer' in cs and 'WebBrowser' not in cs: keys.append('images')\n" +
            "            if 'video/mp4' in ms and ('Player' in cs or 'AudioVideo' in cs): keys.append('video')\n" +
            "            if ('audio/mpeg' in ms or 'audio/flac' in ms) and ('Audio' in cs or 'AudioVideo' in cs or 'Player' in cs): keys.append('audio')\n" +
            "            if 'application/zip' in ms and ('Archiving' in cs or 'Compression' in cs or 'Utility' in cs): keys.append('archives')\n" +
            "            if 'text/plain' in ms and ('TextEditor' in cs or 'IDE' in cs or 'Development' in cs): keys.append('text')\n" +
            "        print(f'desktop\\t{p.name}\\t{icon}\\t{name}\\t{\",\".join(keys)}')\n"
        ]

        onRunningChanged: {
            if (running) {
                root.defaultsLoading = true
                root.pendingDefaults = ({})
                root.pendingDesktopIds = []
                root.pendingDesktopMeta = ({})
            }
        }

        stdout: SplitParser {
            onRead: line => {
                const fields = line.split("\t")
                if (fields[0] === "default" && fields.length >= 3) {
                    const nextDefaults = Object.assign({}, root.pendingDefaults)
                    nextDefaults[fields[1]] = fields.slice(2).join("\t").trim()
                    root.pendingDefaults = nextDefaults
                } else if (fields[0] === "desktop" && fields[1]) {
                    const id = fields[1].trim()
                    if (id.length > 0 && root.pendingDesktopIds.indexOf(id) < 0) {
                        root.pendingDesktopIds = root.pendingDesktopIds.concat([id])
                        const nextMeta = Object.assign({}, root.pendingDesktopMeta)
                        nextMeta[id] = {
                            icon: (fields[2] || "").trim(),
                            name: (fields[3] || "").trim(),
                            keys: (fields[4] || "").split(",").map(s => s.trim()).filter(Boolean)
                        }
                        root.pendingDesktopMeta = nextMeta
                    }
                }
            }
        }

        onExited: exitCode => {
            root.desktopMeta = root.pendingDesktopMeta
            root.defaults = root.pendingDefaults
            root.installedDesktopIds = root.pendingDesktopIds.sort()
            root.defaultsLoading = false
            if (exitCode !== 0)
                root.defaultStatus = Translation.tr("XDG default-app service is unavailable.")
        }
    }

    Process {
        id: defaultWriteProc
        property string categoryTitle: ""
        property string desktopId: ""
        property var mimeTypes: []
        command: ["bash", "-lc",
            "set -e; desktop=\"$1\"; shift; " +
            "xdg-mime default \"$desktop\" \"$@\"; " +
            "update-desktop-database \"$HOME/.local/share/applications\" >/dev/null 2>&1 || true; " +
            "if command -v kbuildsycoca6 >/dev/null 2>&1; then XDG_MENU_PREFIX=arch- kbuildsycoca6 >/dev/null 2>&1 || true; fi",
            "--", desktopId].concat(mimeTypes)

        onExited: exitCode => {
            if (exitCode === 0) {
                root.defaultStatus = Translation.tr("%1 updated.").arg(categoryTitle)
                root.refreshDefaults()
            } else {
                root.defaultStatus = Translation.tr("Could not update %1.").arg(categoryTitle)
            }
        }
    }

    Process {
        id: startupReadProc
        command: ["bash", "-lc",
            "if command -v systemctl >/dev/null 2>&1; then " +
            "  systemctl --user --no-pager --plain list-unit-files --type=service --state=enabled --legend=no 2>/dev/null " +
            "    | awk 'NF >= 2 { printf \"service\\t%s\\t%s\\n\", $1, $2 }'; " +
            "fi; " +
            "if [ -d \"$HOME/.config/autostart\" ]; then " +
            "  find \"$HOME/.config/autostart\" -maxdepth 1 -type f -name '*.desktop' -printf 'autostart\\t%f\\n'; " +
            "fi"
        ]

        onRunningChanged: {
            if (running) {
                root.startupLoading = true
                root.pendingStartupServices = []
                root.pendingAutostartEntries = []
            }
        }

        stdout: SplitParser {
            onRead: line => {
                const fields = line.split("\t")
                if (fields[0] === "service" && fields[1]) {
                    root.pendingStartupServices = root.pendingStartupServices.concat([{
                        unit: fields[1].trim(),
                        state: fields[2]?.trim() || Translation.tr("enabled")
                    }])
                } else if (fields[0] === "autostart" && fields[1]) {
                    root.pendingAutostartEntries = root.pendingAutostartEntries.concat([fields[1].trim()])
                }
            }
        }

        onExited: exitCode => {
            root.startupServices = root.pendingStartupServices
            root.autostartEntries = root.pendingAutostartEntries
            root.startupLoading = false
            root.startupStatus = exitCode === 0
                ? ""
                : Translation.tr("User startup information is unavailable.")
        }
    }

    component DefaultCard: Rectangle {
        id: defaultCard
        required property var entry
        readonly property var choices: root.choicesFor(entry)
        readonly property string currentDesktop: root.defaults[entry.key] || ""

        Layout.fillWidth: true
        Layout.preferredWidth: 350
        implicitHeight: cardContent.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1

        ColumnLayout {
            id: cardContent
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: defaultCard.entry.icon
                    iconSize: 21
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: defaultCard.entry.title
                    color: Appearance.colors.colOnLayer1
                    font.weight: Font.Medium
                }
            }

            StyledComboBox {
                Layout.fillWidth: true
                enabled: defaultCard.choices.length > 0 && !defaultWriteProc.running
                textRole: "name"
                model: defaultCard.choices
                currentIndex: Math.max(0, defaultCard.choices.findIndex(choice => choice.id === defaultCard.currentDesktop))
                onActivated: index => root.setDefault(defaultCard.entry, defaultCard.choices[index].id)
            }

            StyledText {
                Layout.fillWidth: true
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
                elide: Text.ElideMiddle
                text: defaultCard.currentDesktop.length > 0
                    ? defaultCard.currentDesktop
                    : Translation.tr("No default is registered")
            }
        }
    }

    component StartupRow: Rectangle {
        id: startupRow
        property string iconName: "settings"
        property string appIcon: ""
        readonly property string resolvedAppIcon: {
            const raw = String(startupRow.appIcon ?? "").trim()
            if (raw.length === 0) return ""
            if (raw.startsWith("file://") || raw.startsWith("image://") || raw.startsWith("qrc:/")) return raw
            if (raw.startsWith("/")) return "file://" + raw
            return Quickshell.iconPath(raw, true) || ""
        }
        property string title: ""
        property string detail: ""

        Layout.fillWidth: true
        implicitHeight: startupContent.implicitHeight + 18
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1

        RowLayout {
            id: startupContent
            anchors.fill: parent
            anchors.margins: 9
            spacing: 10

            IconImage {
                id: startupAppIconImg
                visible: startupRow.resolvedAppIcon.length > 0 && status !== Image.Error
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                implicitSize: 20
                asynchronous: true
                source: startupRow.resolvedAppIcon
            }

            MaterialSymbol {
                visible: !startupAppIconImg.visible
                text: startupRow.iconName
                iconSize: 20
                color: Appearance.colors.colOnLayer1
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: startupRow.title
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideMiddle
                }

                StyledText {
                    Layout.fillWidth: true
                    text: startupRow.detail
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
        }
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentTab
        onCurrentIndexChanged: {
            root.currentTab = currentIndex
            root.contentY = 0
        }

        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    ContentSection {
        visible: root.currentTab === 0
        icon: "apps"
        title: Translation.tr("Default applications")
        description: Translation.tr("Uses the cross-desktop XDG MIME database")

        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "verified_user"
            text: Translation.tr("Only installed applications are offered. Changes are written through xdg-mime to your user MIME configuration; no KDE or GNOME settings service is involved.")
        }

        GridLayout {
            Layout.fillWidth: true
            columns: width >= 700 ? 2 : 1
            columnSpacing: 8
            rowSpacing: 8
            uniformCellWidths: true

            Repeater {
                model: root.defaultKinds
                delegate: DefaultCard {
                    required property var modelData
                    entry: modelData
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.defaultsLoading || root.defaultStatus.length > 0
            text: root.defaultsLoading ? Translation.tr("Reading XDG defaults…") : root.defaultStatus
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
            wrapMode: Text.Wrap
        }

        RippleButtonWithIcon {
            Layout.fillWidth: true
            enabled: !root.defaultsLoading && !defaultWriteProc.running
            materialIcon: "refresh"
            mainText: Translation.tr("Refresh defaults")
            onClicked: root.refreshDefaults()
        }
    }

    ContentSection {
        visible: root.currentTab === 1
        icon: "manufacturing"
        title: Translation.tr("User services")
        description: Translation.tr("%1 enabled systemd services").arg(root.startupServices.length)

        Repeater {
            model: root.startupServices
            delegate: StartupRow {
                required property var modelData
                iconName: "settings_suggest"
                title: modelData.unit
                detail: modelData.state
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !root.startupLoading && root.startupServices.length === 0
            text: Translation.tr("No enabled user services were reported.")
            color: Appearance.colors.colSubtext
        }
    }

    ContentSection {
        visible: root.currentTab === 1
        icon: "rocket_launch"
        title: Translation.tr("XDG autostart")
        description: Translation.tr("%1 desktop entries").arg(root.autostartEntries.length)

        Repeater {
            model: root.autostartEntries
            delegate: StartupRow {
                required property string modelData
                iconName: "desktop_windows"
                appIcon: root.iconForDesktopId(modelData, "")
                title: (root.desktopMeta[modelData]?.name) || root.desktopLabel(modelData)
                detail: modelData
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !root.startupLoading && root.autostartEntries.length === 0
            text: Translation.tr("No per-user XDG autostart entries were found.")
            color: Appearance.colors.colSubtext
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.startupLoading || root.startupStatus.length > 0
            text: root.startupLoading ? Translation.tr("Reading startup entries…") : root.startupStatus
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
            wrapMode: Text.Wrap
        }

        RippleButtonWithIcon {
            Layout.fillWidth: true
            enabled: !root.startupLoading
            materialIcon: "refresh"
            mainText: Translation.tr("Refresh startup list")
            onClicked: root.refreshStartup()
        }
    }
}
