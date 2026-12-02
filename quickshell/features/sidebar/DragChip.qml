import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme
import '../../logic/drag-chip.mjs' as Chip

// A held item as a lifted card: the first item's preview and name, a second card peeking out
// behind when more than one is carried, a lean and a deep shadow. The same card is the image a
// drag out of the shell carries and the follower that trails a drag over a shell surface.
// The item keeps `room` free around the card for the lean and the shadow, so a grab of it keeps
// both: place it so the card, not the item, sits where it should.
Item {
    id: root
    required property var services
    property var items: []
    property real tilt: Chip.REST_TILT
    readonly property real room: Metrics.heldShadowRoom
    readonly property var subject: Chip.chipSubject(items)
    readonly property string label: subject.count > 1 ? services.plural(subject.count, '{count} item', '{count} items')
        : subject.name || services.text('Dragged content')
    readonly property real cardWidth: Metrics.space2 + 40 + Metrics.space3 + Math.min(184, Math.ceil(name.implicitWidth)) + Metrics.space4
    readonly property real cardHeight: 40 + Metrics.space2 * 2
    implicitWidth: cardWidth + room * 2
    implicitHeight: cardHeight + room * 2
    width: implicitWidth
    height: implicitHeight
    Accessible.ignored: true

    // The shadow is drawn inside the item, under both cards, so it never turns with the lean.
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            shadowEnabled: true
            shadowColor: Theme.tokens.shadow
            shadowOpacity: Metrics.heldShadowOpacity
            shadowBlur: 1
            blurMax: Metrics.heldShadowBlur * 2
            shadowVerticalOffset: Metrics.heldShadowOffset
        }
        ContinuousSurface {
            visible: root.subject.count > 1
            x: root.room
            y: root.room
            width: root.cardWidth
            height: root.cardHeight
            rotation: root.tilt + 6
            antialiasing: true
            extent: Metrics.radiusLarge
            fill: Theme.tokens.surfaceRaised
            clipContent: false
        }
        // Concentric with the 40 px thumbnail at an 8 px inset: a 16 px card.
        ContinuousSurface {
            x: root.room
            y: root.room
            width: root.cardWidth
            height: root.cardHeight
            rotation: root.tilt
            antialiasing: true
            extent: Metrics.radiusLarge
            fill: Theme.tokens.surfaceOverlay
            clipContent: false
            FileThumb {
                id: thumb
                x: Metrics.space2
                y: Metrics.space2
                width: 40
                height: 40
                services: root.services
                uri: root.subject.uri
                mimeType: root.subject.mimeType
                kind: root.subject.kind
                iconSize: Metrics.statusIcon
                radius: Metrics.radiusMedium
            }
            // A held picture fills its tile edge to edge, the way it looked where it was picked up.
            ContinuousSurface {
                x: thumb.x
                y: thumb.y
                width: thumb.width
                height: thumb.height
                visible: cover.status === Image.Ready
                extent: Metrics.radiusMedium
                fill: Theme.tokens.surfaceRaised
                Image {
                    id: cover
                    anchors.fill: parent
                    source: thumb.source
                    sourceSize: Qt.size(160, 160)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                }
            }
            PentadText {
                id: name
                x: Metrics.space2 + 40 + Metrics.space3
                width: root.cardWidth - x - Metrics.space4
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                textFormat: Text.PlainText
                font.weight: Font.Medium
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
                solid: true
            }
        }
    }
}
