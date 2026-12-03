pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtQml.Models
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import "../logic/i18n.mjs" as Rules

// Interface translations: English in the code, other languages in quickshell/catalogs and in
// the user's own folder. See logic/i18n.mjs for the catalog format and the fallback rules.
QtObject {
    id: i18n
    // The interface.language setting: "auto", "en" or a catalog code.
    property string choice: "auto"
    property string systemLocale: Qt.locale().name
    readonly property string catalogRoot: Qt.resolvedUrl("../catalogs/").toString()
    // Catalogs the user added without touching Pentad: <code>.json files in this folder. One for
    // a language Pentad ships is layered over the shipped catalog; any other adds a language.
    property string userRoot: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/pentad/catalogs"
    property var shipped: []
    property var userCatalogs: ({})
    readonly property var languages: Rules.mergeLanguages(shipped, userCatalogs)
    readonly property var codes: languages.map(function(entry) { return entry.code; })
    readonly property string language: Rules.resolveLanguage(choice, systemLocale, codes)
    property var shippedCatalog: Rules.emptyCatalog
    readonly property var catalog: Rules.mergeCatalogs(shippedCatalog.code === language ? shippedCatalog : null, userCatalogs[language] || null)
    readonly property var locale: Qt.locale(catalog.code === language ? catalog.locale : Rules.sourceLocale)

    function text(source, args) { return Rules.translate(i18n.catalog, source, args); }
    function plural(count, one, other, args) { return Rules.plural(i18n.catalog, count, one, other, args); }
    function keywords(id) { return Rules.keywords(i18n.catalog, id); }
    function setUserCatalog(code, parsed) {
        const next = Object.assign({}, userCatalogs);
        if (Rules.isLanguageCode(code) && code !== Rules.sourceLanguage && parsed && parsed !== Rules.emptyCatalog) next[code] = parsed;
        else if (next[code] !== undefined) delete next[code];
        else return;
        userCatalogs = next;
    }

    property FileView indexFile: FileView {
        path: i18n.catalogRoot + "index.json"
        blockLoading: true
        printErrors: false
        onLoaded: i18n.shipped = Rules.parseIndex(text())
    }
    property FileView catalogFile: FileView {
        path: i18n.shipped.some(function(entry) { return entry.code === i18n.language; }) ? i18n.catalogRoot + i18n.language + ".json" : ""
        blockLoading: true
        printErrors: false
        onPathChanged: if (path === "") i18n.shippedCatalog = Rules.emptyCatalog
        onLoaded: i18n.shippedCatalog = Rules.parseCatalog(i18n.language, text())
        onLoadFailed: i18n.shippedCatalog = Rules.emptyCatalog
    }
    property FolderListModel userFiles: FolderListModel {
        folder: "file://" + i18n.userRoot
        nameFilters: ["*.json"]
        showDirs: false
        showDotAndDotDot: false
        showHidden: false
    }
    property Instantiator userReaders: Instantiator {
        model: i18n.userFiles
        delegate: FileView {
            id: reader
            required property url fileUrl
            required property string fileBaseName
            // The language code, where onObjectRemoved can read it.
            objectName: reader.fileBaseName
            path: String(reader.fileUrl)
            watchChanges: true
            printErrors: false
            onFileChanged: reader.reload()
            onLoaded: i18n.setUserCatalog(reader.fileBaseName, Rules.parseCatalog(reader.fileBaseName, reader.text()))
            onLoadFailed: i18n.setUserCatalog(reader.fileBaseName, null)
        }
        onObjectRemoved: function(index, object) { i18n.setUserCatalog(object.objectName, null); }
    }
}
