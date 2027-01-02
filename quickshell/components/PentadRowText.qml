import QtQuick
import qs.theme

// Align the typographic stack by its font metrics, never by a particular string's
// visible ink or by subtracting an arbitrary bottom padding. Stable in every state.
Item {
    id: root
    property bool rtl: false
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    property string title: ""
    property string subtitle: ""
    property color titleInk: Theme.tokens.text
    property color subtitleInk: Theme.tokens.textMuted
    property int titleElide: Text.ElideRight
    property int subtitleElide: Text.ElideRight
    property string titleObjectName: ""
    readonly property bool truncated: titleLabel.truncated || subtitleLabel.truncated
    readonly property bool hasSubtitle: subtitle !== ""
    // Body-sized baseline step; concept ink clearance is 5–8 px at 125%; native font metrics are the authority.
    readonly property real baselineGap: Metrics.textBody
    readonly property real pairHeight: titleMetrics.ascent + baselineGap + subtitleMetrics.descent
    readonly property real titleBaseline: height / 2 + (hasSubtitle
        ? titleMetrics.ascent - pairHeight / 2
        : (titleMetrics.ascent - titleMetrics.descent) / 2)
    // Size for the two-line family even if this item has only one visible line.
    implicitHeight: Math.max(Metrics.controlLarge, Math.ceil(pairHeight + 2 * Metrics.space1))

    FontMetrics { id: titleMetrics; font: titleLabel.font }
    FontMetrics { id: subtitleMetrics; font: subtitleLabel.font }
    PentadText {
        id: titleLabel
        objectName: root.titleObjectName
        width: parent.width
        horizontalAlignment: root.rtl ? Text.AlignRight : Text.AlignLeft
        y: root.titleBaseline - baselineOffset
        text: root.title
        color: root.titleInk
        font.weight: Font.Medium
        wrapMode: Text.NoWrap
        elide: root.titleElide
        maximumLineCount: 1
        Accessible.ignored: true
    }
    PentadText {
        id: subtitleLabel
        width: parent.width
        horizontalAlignment: root.rtl ? Text.AlignRight : Text.AlignLeft
        y: root.titleBaseline + root.baselineGap - baselineOffset
        visible: root.hasSubtitle
        text: root.subtitle
        role: "caption"
        color: root.subtitleInk
        wrapMode: Text.NoWrap
        elide: root.subtitleElide
        maximumLineCount: 1
        Accessible.ignored: true
    }
}
