import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// A 12 px sentence-case caption above one raised card. Rows inside are flattened onto the card
// and separated by thin inset lines drawn by the rows themselves; the card has no outline.
// With `prominent` (the Settings pages) the title is a 16 px heading: inside the card, on the rows'
// leading line, when the section is framed, and above it when the editors bring their own cards.
// A prominent card fills the height it is given, so two cards side by side end on one line.
Item {
    id: root
    property string title: ""
    property string helpText: ""
    property string infoAccessibleName: "About this setting"
    // Optional: the caption becomes a button with a chevron that hides the card.
    property bool collapsible: false
    property bool collapsed: false
    // `framed: false` drops the card for full-width editors that bring their own (the widget catalog).
    property bool framed: true
    property bool prominent: false
    // One muted line under a prominent heading inside the card.
    property string summary: ""
    default property alias content: fields.data
    // The room the card's body keeps (`bodyMin`, even while a list is short or still loading) and
    // the most it takes (`bodyMax`); rows past that scroll inside the card, so a long list never
    // stretches the page and one that fills in later never makes it jump. 0 sets no limit.
    property real bodyMin: 0
    property real bodyMax: 0
    readonly property real bodyHeight: Math.max(bodyMin, bodyMax > 0 ? Math.min(bodyMax, fields.implicitHeight) : fields.implicitHeight)
    readonly property bool bodyScrolls: bodyMax > 0 && fields.implicitHeight > bodyMax + 0.5
    // Controls on the heading's line, at its trailing edge: a panel's power switch or a quiet state
    // ("Searching…"). A panel puts its own item here (`parent: headerSlot`), so its state stays with it.
    readonly property alias accessorySlot: accessory
    readonly property real accessoryRoom: accessory.width > 0 ? accessory.width + Metrics.space2 : 0
    readonly property bool wide: width >= 560
    readonly property bool bodyVisible: !(collapsible && collapsed)
    readonly property bool mirrored: LayoutMirroring.enabled
    // The title sits inside the card: the caption row above is not drawn.
    readonly property bool titleInside: prominent && framed && !collapsible && (title !== "" || helpText !== "")
    // The heading block inside the card: 16 above the heading, the heading, then 4 before the rows.
    readonly property real insideHeight: titleInside
        ? Metrics.space4 + insideHeader.height + (insideSummary.visible ? insideSummary.height : 0) + Metrics.space1 : 0
    // No title and no help: the caption row takes no room.
    readonly property bool captioned: !titleInside && (title !== "" || helpText !== "" || collapsible)
    readonly property real captionGap: captioned ? Metrics.space2 : 0
    // The caption text starts on the rows' leading line: Metrics.settingsRowInset from the card
    // edge, less the caption button's own padding.
    readonly property real captionInset: Metrics.settingsRowInset - Metrics.space1
    // A titled card keeps 4 px under its last row, so the air below the rows matches the air above the heading.
    implicitHeight: titleInside ? insideHeight + bodyHeight + Metrics.space1
        : header.height + (bodyVisible && fields.implicitHeight > 0 ? captionGap + bodyHeight : 0)
    Accessible.name: title
    Accessible.role: Accessible.Grouping

    Row {
        id: header
        x: root.mirrored ? root.width - width - root.captionInset : root.captionInset
        y: 0
        visible: root.captioned
        height: root.captioned ? Math.max(captionButton.height, info.visible ? info.height : 0) : 0
        spacing: Metrics.space1
        layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
        Button {
            id: captionButton
            objectName: "settings-section-toggle"
            enabled: root.collapsible
            focusPolicy: root.collapsible ? Qt.StrongFocus : Qt.NoFocus
            leftPadding: Metrics.space1
            rightPadding: Metrics.space1
            topPadding: 0
            bottomPadding: 0
            implicitHeight: 24
            implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
            anchors.verticalCenter: parent.verticalCenter
            checkable: false
            Accessible.name: root.title
            Accessible.role: root.collapsible ? Accessible.Button : Accessible.StaticText
            Accessible.description: root.collapsible ? (root.collapsed ? "Collapsed" : "Expanded") : ""
            onClicked: root.collapsed = !root.collapsed
            // No fill: the edge is the keyboard focus ring and nothing else.
            background: ContinuousSurface {
                fill: "transparent"
                edge: captionButton.visualFocus ? Theme.tokens.accent : "transparent"
                edgeWidth: Metrics.focusRing
                extent: Metrics.radiusTag
            }
            contentItem: Row {
                spacing: Metrics.space1
                layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
                PentadChevron {
                    id: chevron
                    visible: root.collapsible
                    direction: root.collapsed ? (root.mirrored ? "left" : "right") : "down"
                    shown: root.collapsible
                    engaged: captionButton.hovered || captionButton.visualFocus
                    pixelSize: Metrics.panelIcon
                    anchors.verticalCenter: parent.verticalCenter
                }
                PentadText {
                    id: titleText
                    objectName: "settings-section-title"
                    width: Math.min(implicitWidth, Math.max(0, root.width - 2 * root.captionInset
                        - (chevron.visible ? chevron.width + Metrics.space1 : 0)
                        - (info.visible ? info.width + header.spacing : 0) - Metrics.space2 - root.accessoryRoom))
                    text: root.title
                    textFormat: Text.PlainText
                    role: root.prominent ? "section" : "caption"
                    font.weight: root.prominent ? Font.DemiBold : Font.Medium
                    color: root.prominent || (captionButton.hovered && root.collapsible) ? Theme.tokens.text : Theme.tokens.textMuted
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
        PentadInfoButton {
            id: info
            objectName: "settings-section-info"
            visible: root.helpText !== ""
            helpText: root.helpText
            accessibleName: root.infoAccessibleName
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    ContinuousSurface {
        id: card
        objectName: "settings-section-card"
        visible: root.framed && root.bodyVisible && fields.implicitHeight > 0
        x: 0
        y: root.titleInside ? 0 : header.height + root.captionGap
        width: root.width
        height: root.titleInside ? Math.max(root.height, root.implicitHeight) : root.bodyHeight
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }
    Row {
        id: insideHeader
        objectName: "settings-section-heading"
        visible: root.titleInside
        x: root.mirrored ? root.width - width - Metrics.settingsRowInset : Metrics.settingsRowInset
        y: Metrics.space4
        // One height with or without the info button, in whole pixels: the button is centred on the
        // title's line and does not push the rows down, so two cards side by side keep one heading
        // line and one first row.
        height: visible ? Math.ceil(insideTitle.implicitHeight) : 0
        spacing: Metrics.space1
        layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
        PentadText {
            id: insideTitle
            objectName: "settings-section-title"
            width: Math.min(implicitWidth, Math.max(0, root.width - 2 * Metrics.settingsRowInset
                - (insideInfo.visible ? insideInfo.width + insideHeader.spacing : 0) - root.accessoryRoom))
            text: root.title
            textFormat: Text.PlainText
            role: "section"
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            anchors.verticalCenter: parent.verticalCenter
            Accessible.role: Accessible.Heading
            Accessible.name: root.title
        }
        PentadInfoButton {
            id: insideInfo
            objectName: "settings-section-info"
            visible: root.helpText !== ""
            helpText: root.helpText
            accessibleName: root.infoAccessibleName
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    // Centred on the heading's line. It does not grow the heading: a 28 px switch fits in the air
    // around a 16 px title, so a card with a switch keeps the rhythm of one without.
    Row {
        id: accessory
        objectName: "settings-section-accessory"
        readonly property Item line: root.titleInside ? insideHeader : header
        visible: root.titleInside || root.captioned
        x: root.mirrored ? Metrics.settingsRowInset : root.width - width - Metrics.settingsRowInset
        y: line.y + (line.height - height) / 2
        spacing: Metrics.space2
        layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
    }
    PentadText {
        id: insideSummary
        objectName: "settings-section-summary"
        visible: root.titleInside && root.summary !== ""
        x: Metrics.settingsRowInset
        y: insideHeader.y + insideHeader.height
        width: root.width - 2 * Metrics.settingsRowInset
        height: visible ? Math.ceil(implicitHeight) : 0
        text: root.summary
        textFormat: Text.PlainText
        color: Theme.tokens.textMuted
        horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
        elide: Text.ElideRight
        wrapMode: Text.NoWrap
    }
    Flickable {
        id: bodyView
        objectName: "settings-section-body"
        x: 0
        y: root.titleInside ? root.insideHeight : header.height + root.captionGap
        width: root.width
        height: root.bodyHeight
        visible: root.bodyVisible
        contentWidth: width
        contentHeight: fields.implicitHeight
        interactive: root.bodyScrolls
        clip: root.bodyScrolls
        boundsBehavior: Flickable.StopAtBounds
        // A hairline under the body's top edge only while rows are scrolled underneath it.
        Rectangle {
            parent: bodyView
            z: 2
            x: Metrics.settingsRowInset
            width: bodyView.width - 2 * Metrics.settingsRowInset
            height: 1
            color: Theme.tokens.outline
            visible: root.bodyScrolls && bodyView.contentY > 0
        }
        ScrollBar.vertical: ScrollBar {
            id: bodyBar
            objectName: "settings-section-scrollbar"
            policy: root.bodyScrolls ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            implicitWidth: 10
            Accessible.name: "Vertical scroll bar"
            contentItem: Item {
                implicitWidth: 8
                implicitHeight: 36
                opacity: bodyBar.active || bodyBar.hovered ? 1 : 0
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Metrics.space1 / 2
                    radius: Metrics.radiusPill
                    color: bodyBar.pressed ? Theme.tokens.accent
                        : bodyBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                }
            }
            background: Item {}
        }
        Column {
            id: fields
            objectName: "settings-section-fields"
            x: 0
            y: 0
            width: bodyView.width
            spacing: 0
        }
    }
}
