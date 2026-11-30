import QtQuick
import QtQml
import Quickshell.Io
import "../logic/i18n.mjs" as Rules

// Interface translations: English in the code, other languages in quickshell/catalogs.
// See logic/i18n.mjs for the catalog format and the fallback rules.
QtObject {
    id: i18n
    // The interface.language setting: "auto", "en" or a catalog code.
    property string choice: "auto"
    property string systemLocale: Qt.locale().name
    readonly property string catalogRoot: Qt.resolvedUrl("../catalogs/").toString()
    property var languages: []
    readonly property var codes: languages.map(function(entry) { return entry.code; })
    readonly property string language: Rules.resolveLanguage(choice, systemLocale, codes)
    property var catalog: Rules.emptyCatalog
    readonly property var locale: Qt.locale(catalog.code === language ? catalog.locale : Rules.sourceLocale)

    function text(source, args) { return Rules.translate(i18n.catalog, source, args); }
    function plural(count, one, other, args) { return Rules.plural(i18n.catalog, count, one, other, args); }
    function keywords(id) { return Rules.keywords(i18n.catalog, id); }

    property FileView indexFile: FileView {
        path: i18n.catalogRoot + "index.json"
        blockLoading: true
        printErrors: false
        onLoaded: i18n.languages = Rules.parseIndex(text())
    }
    property FileView catalogFile: FileView {
        path: i18n.language === Rules.sourceLanguage ? "" : i18n.catalogRoot + i18n.language + ".json"
        blockLoading: true
        printErrors: false
        onPathChanged: if (path === "") i18n.catalog = Rules.emptyCatalog
        onLoaded: i18n.catalog = Rules.parseCatalog(i18n.language, text())
        onLoadFailed: i18n.catalog = Rules.emptyCatalog
    }
}
