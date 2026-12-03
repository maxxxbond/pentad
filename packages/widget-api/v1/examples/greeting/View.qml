import QtQuick
import qs.components
import qs.theme

// A complete external widget: a greeting, a button and a count.
// Copy this folder to ~/.config/pentad/plugins/example.greeting/ to try it.
Item {
    id: root

    // The host sets these five properties on every view.
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller

    // State that may be lost when the view is closed stays in the view.
    property int waves: 0
    readonly property string name: String(settings.name || "")

    implicitWidth: column.implicitWidth
    implicitHeight: column.implicitHeight

    Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Metrics.space2

        PentadText {
            width: parent.width
            // Whole English sentences with {placeholders}; a catalog translates them.
            text: root.name ? root.services.text("Hello, {name}", { name: root.name }) : root.services.text("Hello")
            textFormat: Text.PlainText
            role: "section"
        }

        PentadText {
            width: parent.width
            visible: root.settings.showCount === true
            text: root.waves === 0 ? root.services.text("No waves yet")
                : root.services.plural(root.waves, "{count} wave", "{count} waves")
            textFormat: Text.PlainText
            role: "caption"
            color: Theme.tokens.textMuted
        }

        PentadButton {
            text: root.services.text("Wave")
            // In preview the layout editor shows the widget; it must not act.
            requestedEnabled: !root.context.preview
            onClicked: root.waves += 1
        }
    }
}
