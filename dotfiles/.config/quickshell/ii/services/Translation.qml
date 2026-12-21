pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    property var translations: ({})
    property var generatedTranslations: ({})
    property var availableLanguages: ["en_US"]
    property var availableGeneratedLanguages: []
    property var allAvailableLanguages: {
        const combined = new Set(["en_US", ...root.availableLanguages, ...root.availableGeneratedLanguages]
            .map(code => root.normalizeLanguageCode(code)).filter(Boolean));
        return Array.from(combined).sort();
    }
    property bool isScanning: scanLanguagesProcess.running || scanGeneratedLanguagesProcess.running
    property bool isLoading: false
    property string translationKeepSuffix: "/*keep*/"
    property string translationsDir: Quickshell.shellPath("translations")
    property string generatedTranslationsDir: Directories.shellConfig + "/translations"

    property string languageCode: {
        const configured = Config?.options.language.ui ?? "auto";
        return root.normalizeLanguageCode(configured === "auto" ? Qt.locale().name : configured) || "en_US";
    }
    readonly property var locale: Qt.locale(languageCode)

    function normalizeLanguageCode(value) {
        const parts = String(value ?? "").split(/[.@]/, 1)[0].replace(/-/g, "_").split("_");
        const language = parts[0].toLowerCase();
        let territory = (parts[1] ?? "").toUpperCase();
        if (language === "he" && territory === "HE") territory = "IL";
        if (!/^[a-z]{2,3}$/.test(language) || (territory && !/^[A-Z]{2}$/.test(territory))) return "";
        return territory ? `${language}_${territory}` : language;
    }

    function catalogueCode(code, available, fallbackByLanguage = true) {
        const normalized = root.normalizeLanguageCode(code) || "en_US";
        if (available.includes(normalized)) return normalized;
        const exact = available.find(candidate => root.normalizeLanguageCode(candidate) === normalized);
        if (exact) return exact;
        const languagePrefix = normalized.split("_")[0] + "_";
        return fallbackByLanguage
            ? available.find(candidate => root.normalizeLanguageCode(candidate).startsWith(languagePrefix)) ?? normalized
            : normalized;
    }

    TranslationScanner {
        id: scanLanguagesProcess
        translationsDir: root.translationsDir
        onLanguagesScanned: (languages) => {
            root.availableLanguages = [...languages];
        }
    }

    TranslationScanner {
        id: scanGeneratedLanguagesProcess
        translationsDir: root.generatedTranslationsDir
        onLanguagesScanned: (languages) => {
            root.availableGeneratedLanguages = [...languages];
        }
    }

    onLanguageCodeChanged: {
        print("[Translation] Language changed to", root.languageCode);
    }

    TranslationReader {
        id: translationFileView
        translationsDir: root.translationsDir
        languageCode: root.catalogueCode(root.languageCode, root.availableLanguages)
        onContentLoaded: (data) => {
            root.translations = data;
            root.isLoading = false;
        }
    }

    TranslationReader {
        id: generatedTranslationFileView
        translationsDir: root.generatedTranslationsDir
        languageCode: root.catalogueCode(root.languageCode, root.availableGeneratedLanguages, false)
        printErrors: false
        onContentLoaded: (data) => {
            root.generatedTranslations = data;
            root.isLoading = false;
        }
    }

    function languageDisplayName(code) {
        if (!code) return "…";
        if (code === "auto") return root.tr("Auto (System)");
        if (code === "en_GB") return "English (United Kingdom)";
        if (code === "en_US") return "English (United States)";
        const languageLocale = Qt.locale(root.normalizeLanguageCode(code));
        const language = languageLocale.nativeLanguageName;
        const territory = languageLocale.nativeTerritoryName;
        if (!language || language === "C") return root.tr("Unknown language");
        return territory ? `${language} (${territory})` : language;
    }

    function tr(text) {
        if (!text) return "";
        const key = String(text);
        const hasKey = Object.prototype.hasOwnProperty;
        const bundled = hasKey.call(root.translations, key) ? root.translations[key] : "";
        const generated = hasKey.call(root.generatedTranslations, key) ? root.generatedTranslations[key] : "";
        let translation = typeof bundled === "string" && bundled || typeof generated === "string" && generated || key;
        if (translation.endsWith(root.translationKeepSuffix)) {
            translation = translation.substring(0, translation.length - root.translationKeepSuffix.length).trim();
        }
        return translation;
    }

    component TranslationScanner: Process {
        id: translationScanner
        required property string translationsDir
        signal languagesScanned(var languages)

        command: ["find", "-L", translationScanner.translationsDir, "-maxdepth", "1", "-type", "f", "-name", "*.json", "-printf", "%f\\n"]
        running: true

        stdout: StdioCollector {
            id: languagesCollector
            onStreamFinished: {
                const output = languagesCollector.text;
                const files = output.trim().split('\n').map(f => f.trim())
                    .filter(f => /^[a-z]{2,3}(_[A-Z]{2})?\.json$/.test(f))
                    .map(f => f.slice(0, -5)).sort();
                translationScanner.languagesScanned(files);
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                translationScanner.languagesScanned(["en_US"]);
            }
        }
    }

    component TranslationReader: FileView {
        id: translationReader
        required property string translationsDir
        property string languageCode: root.languageCode
        signal contentLoaded(var data)

        path: `${translationReader.translationsDir}/${translationReader.languageCode}.json`
        watchChanges: true
        onFileChanged: reload()

        onLoaded: {
            var textContent = "";
            try {
                textContent = text();
                var jsonData = JSON.parse(textContent);
                translationReader.contentLoaded(jsonData && typeof jsonData === "object" && !Array.isArray(jsonData) ? jsonData : {});
            } catch (e) {
                console.log("[Translation] Failed to load translations:", e);
                translationReader.contentLoaded({});
            }
        }
        onLoadFailed: error => {
            translationReader.contentLoaded({});
        }
    }
}
