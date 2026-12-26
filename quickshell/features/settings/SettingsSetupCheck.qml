pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/self-check.mjs" as Rules
import "../../logic/keybinds.mjs" as Keybinds

// What Pentad can do, and what of it does not work on this computer yet (services/SelfCheck.qml,
// logic/self-check.mjs): the features that need something first, each with its fix, then the ones
// that are ready, with the key that opens them. The welcome tour and Settings → Setup check show the
// same list. Opening it checks again.
Column {
    id: root
    required property var services
    readonly property var check: services.selfCheck || null
    readonly property var issues: check ? check.issues : []
    readonly property var rows: Rules.rows(issues, services.hotkeys ? services.hotkeys.status : null)
    readonly property var general: Rules.generalIssues(issues)
    // Until the first answer nothing is called ready.
    readonly property bool known: !!check && check.ready
    readonly property var broken: !known ? [] : general.map(issue => ({
                icon: "tabler/keyboard-symbolic.svg",
                label: Rules.title(issue, root.t),
                purpose: "",
                combo: "",
                issue: issue
            })).concat(rows.filter(row => row.issue !== null))
    readonly property var working: known ? rows.filter(row => row.issue === null) : rows
    readonly property var packages: Rules.allPackages(issues)
    // Inside a Settings card the first label needs room above it; the tour's own spacing is enough.
    property bool inCard: false
    readonly property bool busy: !!check && check.fixing !== ""
    readonly property string superIcon: {
        const cheatsheet = root.services.cheatsheet;
        const file = Keybinds.superLogoFile(cheatsheet && cheatsheet.superKeyLogo ? cheatsheet.superKeyLogo : "pentad");
        return file !== "" ? Qt.resolvedUrl("../../assets/icons/keys/" + file) : "";
    }
    objectName: "setup-check"
    width: parent ? parent.width : 320
    topPadding: inCard ? Metrics.space3 : 0
    spacing: Metrics.space2

    function t(source, args) {
        return root.services.text(source, args);
    }
    Component.onCompleted: if (check)
        check.check(root.seen)
    // The person has the list in front of them, so no notification repeats it.
    function seen() {
        if (root.check)
            root.check.markShown();
    }

    PentadText {
        objectName: "setup-check-status"
        visible: text !== ""
        width: root.width
        leftPadding: Metrics.settingsRowInset
        rightPadding: Metrics.settingsRowInset
        color: root.check && root.check.lastError !== "" ? Theme.tokens.error : Theme.tokens.textMuted
        text: !root.check ? "" : root.check.lastError !== "" ? root.check.lastError : root.known ? "" : root.check.checking ? root.t("Checking…") : root.check.failed ? root.t("Could not check this computer.") : ""
    }

    PentadText {
        visible: brokenCard.visible
        leftPadding: Metrics.settingsRowInset
        role: "caption"
        font.weight: Font.Medium
        color: Theme.tokens.textMuted
        text: root.t("Needs setup")
    }
    SettingsRowCard {
        id: brokenCard
        objectName: "setup-check-broken"
        visible: root.broken.length > 0
        width: root.width
        Repeater {
            model: root.broken.length
            delegate: FeatureRow {
                required property int index
                width: brokenCard.width
                row: root.broken[index]
                first: index === 0
            }
        }
    }
    Item {
        visible: root.packages.length > 1
        width: root.width
        height: installAll.height + Metrics.space2
        PentadButton {
            id: installAll
            objectName: "setup-check-install-all"
            x: Metrics.settingsRowInset
            y: Metrics.space1
            controlHeight: Metrics.controlMedium
            variant: "primary"
            pending: !!root.check && root.check.fixing === "all"
            keepPendingLabel: true
            requestedEnabled: !root.busy
            text: pending ? root.t("Installing…") : root.t("Install everything missing")
            onClicked: root.check.installAll()
        }
    }

    PentadText {
        visible: root.known && workingCard.visible
        leftPadding: Metrics.settingsRowInset
        topPadding: brokenCard.visible ? Metrics.space2 : 0
        role: "caption"
        font.weight: Font.Medium
        color: Theme.tokens.textMuted
        text: root.t("Ready to use")
    }
    SettingsRowCard {
        id: workingCard
        objectName: "setup-check-working"
        visible: root.working.length > 0
        width: root.width
        Repeater {
            model: root.working.length
            delegate: FeatureRow {
                required property int index
                width: workingCard.width
                row: root.working[index]
                first: index === 0
            }
        }
    }

    // The feature's icon, its name over one line about it (or what is wrong), then its key or fixes.
    component FeatureRow: Item {
        id: feature
        property var row: ({})
        property bool first: false
        readonly property var issue: row && row.issue ? row.issue : null
        readonly property var buttons: issue ? Rules.fixes(issue, root.t) : []
        readonly property bool fixing: !!issue && !!root.check && root.check.fixing === issue.id
        readonly property real inner: Math.max(0, width - 2 * Metrics.settingsRowInset)
        readonly property real textStart: glyph.x + glyph.width + Metrics.space4
        // Buttons that would squeeze the text go under it.
        readonly property bool stacked: end.implicitWidth > inner * 0.5
        objectName: "setup-feature-" + (row && row.id ? row.id : issue ? issue.id : "")
        implicitHeight: Math.max(Metrics.settingsRowMinHeight, lines.implicitHeight + (stacked ? end.implicitHeight + Metrics.space2 : 0) + 2 * Metrics.space3)
        Accessible.role: Accessible.Grouping
        Accessible.name: name.text
        Accessible.description: about.text

        Rectangle {
            visible: !feature.first
            x: Metrics.settingsRowInset
            width: feature.inner
            height: 1
            color: Theme.tokens.outline
        }
        PentadIcon {
            id: glyph
            x: Metrics.settingsRowInset
            y: Math.round(lines.y + (lines.implicitHeight - height) / 2)
            pixelSize: Metrics.panelIcon
            color: Theme.tokens.textMuted
            source: feature.row && feature.row.icon ? Qt.resolvedUrl("../../assets/icons/" + feature.row.icon) : ""
            Accessible.ignored: true
        }
        Column {
            id: lines
            x: feature.textStart
            y: feature.stacked ? Metrics.space3 : Math.round((feature.height - implicitHeight) / 2)
            width: Math.max(0, feature.width - x - Metrics.settingsRowInset - (feature.stacked || end.implicitWidth === 0 ? 0 : end.implicitWidth + Metrics.space4))
            PentadText {
                id: name
                width: parent.width
                text: root.t(feature.row && feature.row.label ? feature.row.label : "")
            }
            PentadText {
                id: about
                width: parent.width
                role: "caption"
                color: Theme.tokens.textMuted
                text: feature.issue ? Rules.detail(feature.issue, root.t) : root.t(feature.row && feature.row.purpose ? feature.row.purpose : "")
            }
        }
        Row {
            id: end
            x: feature.stacked ? feature.textStart : feature.width - Metrics.settingsRowInset - implicitWidth
            y: feature.stacked ? lines.y + lines.implicitHeight + Metrics.space2 : Math.round((feature.height - implicitHeight) / 2)
            spacing: feature.issue ? Metrics.space2 : Metrics.space1
            Repeater {
                model: feature.buttons.length
                delegate: PentadButton {
                    id: button
                    required property int index
                    readonly property var choice: feature.buttons[index] || ({
                            id: "",
                            label: ""
                        })
                    objectName: feature.objectName + "-" + choice.id
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    pending: feature.fixing && index === 0
                    requestedEnabled: !root.busy
                    text: choice.label
                    accessibleName: text + ": " + name.text
                    onClicked: root.check.fix(feature.issue.id, button.choice.id, false)
                }
            }
            Repeater {
                model: feature.row && feature.row.combo && !feature.issue ? feature.row.combo.split("+") : []
                delegate: PentadKeycap {
                    required property string modelData
                    readonly property bool logo: modelData === "Super" && root.superIcon !== ""
                    size: Metrics.controlSmall
                    width: logo ? size + Metrics.space2 : Math.max(size, Math.ceil(legend.implicitWidth) + 2 * Metrics.space2)
                    text: modelData
                    icon: logo ? root.superIcon : ""
                }
            }
        }
    }
}
