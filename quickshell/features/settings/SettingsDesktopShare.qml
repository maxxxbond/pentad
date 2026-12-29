pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme

SettingsSection {
    id: root
    required property var services
    readonly property var setup: services.desktopSetup
    // `tiled`: the tiles above the card (SettingsDesktopActions.qml) share and import, so the card
    // only shows what follows: where the file went, the review of an imported setup and Undo.
    property bool tiled: false
    title: tiled ? "" : services.text("Share desktop")
    objectName: "settings-desktop-share"
    prominent: true

    Item {
        width: parent.width
        visible: !root.tiled
        implicitHeight: copy.implicitHeight + 2 * Metrics.space2
        height: implicitHeight
        PentadText {
            id: copy
            x: Metrics.settingsRowInset
            y: Metrics.space2
            width: Math.max(0, parent.width - 2 * x)
            wrapMode: Text.Wrap
            color: Theme.tokens.textMuted
            role: "caption"
            text: root.services.text("Export your colors, bar and built-in widget arrangement. No accounts, widget settings, files or screenshots are included.")
        }
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled
        label: root.services.text("Share a setup")
        helpText: root.services.text("Save a public setup file, then choose where to share it.")
        PentadButton {
            objectName: "desktop-share-export"
            text: root.services.text("Export")
            pending: !!root.setup && root.setup.busy && root.setup.ioStep === "export"
            keepPendingLabel: true
            requestedEnabled: !!root.setup && root.setup.ready && !root.setup.busy
            controlHeight: Metrics.controlSmall
            onClicked: root.setup.saveExport()
        }
    }
    PentadText {
        width: Math.max(0, parent.width - 2 * Metrics.settingsRowInset)
        x: Metrics.settingsRowInset
        visible: !!root.setup && root.setup.savedPath !== ''
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        role: "caption"
        color: Theme.tokens.textMuted
        text: root.setup && root.setup.savedPath ? root.services.text("Saved to {path}. Nothing was uploaded.", { path: root.setup.savedPath }) : ''
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled
        label: root.services.text("Try another setup")
        helpText: root.services.text("Review a downloaded setup before applying it.")
        PentadButton {
            objectName: "desktop-share-import"
            text: root.setup && root.setup.chosen ? root.services.text("Choose another") : root.services.text("Choose file")
            pending: !!root.setup && root.setup.busy && ["choose", "inspect"].includes(root.setup.ioStep)
            keepPendingLabel: true
            requestedEnabled: !!root.setup && root.setup.ready && !root.setup.busy
            controlHeight: Metrics.controlSmall
            onClicked: root.setup.chooseImport()
        }
    }
    SettingsRow {
        width: parent.width
        visible: !root.tiled
        label: root.services.text("Desktop gallery")
        helpText: root.services.text("Browse setup files and create a remix.")
        PentadButton {
            objectName: "desktop-share-gallery"
            text: root.services.text("Browse")
            controlHeight: Metrics.controlSmall
            onClicked: Qt.openUrlExternally("https://pentad.one/setups/")
        }
    }
    Column {
        id: review
        objectName: "desktop-share-review"
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * x)
        visible: !!root.setup && !!root.setup.chosenSummary
        spacing: Metrics.space2
        readonly property var summary: root.setup ? root.setup.chosenSummary : null
        PentadText {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            role: "section"
            text: review.summary ? review.summary.name : ''
        }
        RowLayout {
            width: parent.width
            spacing: Metrics.space2
            Rectangle {
                implicitWidth: Metrics.controlSmall
                implicitHeight: Metrics.controlSmall
                radius: width / 2
                color: review.summary ? review.summary.theme.accent : Theme.tokens.surfaceOverlay
            }
            PentadText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                role: "caption"
                text: review.summary ? root.services.text("{appearance} · {color} · {edge} bar · {height} px", {
                    appearance: review.summary.theme.appearance, color: review.summary.theme.accent,
                    edge: review.summary.barEdge, height: review.summary.barHeight }) : ''
            }
        }
        PentadText {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            role: "caption"
            color: Theme.tokens.textMuted
            text: review.summary ? root.services.text("Clock: {time}, {size} px · {count} workspaces · {motion} motion", {
                time: review.summary.layout.clockFormat, size: review.summary.layout.clockSize,
                count: review.summary.layout.workspaceCount, motion: review.summary.theme.motionStyle }) : ''
        }
        Repeater {
            model: review.summary ? ['left', 'center', 'right', 'right-menu'] : []
            delegate: PentadText {
                required property string modelData
                width: review.width
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                role: "caption"
                text: root.services.text("{section}: {widgets}", { section: root.services.text(({ left: "Left section", center: "Center", right: "Right section", "right-menu": "Right menu" })[modelData]),
                    widgets: review.summary?.zones[modelData]?.length
                        ? review.summary.zones[modelData].map(entry => {
                            const name = root.services.plugins.catalog[entry.moduleId]?.manifest.name || entry.moduleId;
                            return entry.size ? name + " (" + entry.size + ")" : name;
                        }).join(", ")
                        : root.services.text("Empty") })
            }
        }
        PentadText {
            width: parent.width
            visible: !!review.summary?.skippedFont
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            role: "caption"
            color: Theme.tokens.textMuted
            text: review.summary ? root.services.text("Font {font} is not installed. Your current font will remain.", { font: review.summary.skippedFont }) : ''
        }
        PentadText {
            width: parent.width
            wrapMode: Text.Wrap
            role: "caption"
            color: Theme.tokens.textMuted
            text: root.services.text("Changes only the appearance and built-in widget layout. Your private widget settings and third-party widgets stay on this computer.")
        }
        RowLayout {
            width: parent.width
            spacing: Metrics.space2
            Item { Layout.fillWidth: true }
            PentadButton {
                text: root.services.text("Cancel")
                variant: "quiet"
                controlHeight: Metrics.controlSmall
                onClicked: root.setup.cancelImport()
            }
            PentadButton {
                objectName: "desktop-share-apply"
                variant: "primary"
                text: root.services.text("Apply setup")
                controlHeight: Metrics.controlSmall
                requestedEnabled: !!root.setup && root.setup.ready && !root.setup.busy
                onClicked: root.setup.applyChosen()
            }
        }
    }
    SettingsRow {
        width: parent.width
        visible: !!root.setup && !!root.setup.lastUndo && !root.setup.chosen
        label: root.services.text("Previous desktop")
        helpText: root.services.text("Undo the last setup if it has not been edited since.")
        PentadButton {
            objectName: "desktop-share-undo"
            text: root.services.text("Undo")
            requestedEnabled: !!root.setup && root.setup.ready && !root.setup.busy
            controlHeight: Metrics.controlSmall
            onClicked: {
                const result = root.setup.undo(true);
                if (!result.ok) root.setup.error = result.reason;
            }
        }
    }
    PentadText {
        width: Math.max(0, parent.width - 2 * Metrics.settingsRowInset)
        x: Metrics.settingsRowInset
        visible: !!root.setup && (root.setup.error !== '' || !!root.setup.receipt)
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        role: "caption"
        color: root.setup?.error ? Theme.tokens.error : Theme.tokens.textMuted
        text: {
            if (!root.setup) return '';
            const error = root.setup.error;
            if (error === 'partial') return root.services.text("Some changes could not be reverted safely. Review the current appearance before retrying.");
            if (error === 'conflict') return root.services.text("The desktop changed while you were reviewing it. Choose the file again.");
            if (error) return root.services.text("This desktop setup could not be used. No remaining changes will be applied.");
            const receipt = root.setup.receipt;
            if (!receipt) return '';
            if (receipt.pending) return root.services.text("Saving setup…");
            if (receipt.reason === 'undone') return root.services.text("Previous setup restored.");
            if (receipt.reason === 'unchanged') return root.services.text("Nothing changed.");
            return receipt.ok ? root.services.text("Desktop setup applied.") : '';
        }
    }
}
