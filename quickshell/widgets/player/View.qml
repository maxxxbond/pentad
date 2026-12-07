import QtQuick
import qs.features.media

// The full player as a widget: sources, cover, seek, transport and the synced lyrics. It stands on the
// island panel (an XXL card) or in either menu. The karaoke switch is the island's, so turning it on
// here shows the lyrics on the island wherever the player stands.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller
    // The live island's facade (widgets/activity/Controller.qml) carries the media source the island
    // follows and its karaoke switch; without an island the shared services stand in.
    readonly property var island: {
        const plugins = services ? services.plugins : null;
        const layout = services && services.config ? services.config.documents.layout : null;
        if (!plugins || !layout)
            return null;
        const placement = layout.widgets.find(item => item.enabled && item.moduleId === 'pentad.activity');
        const wrapper = placement ? plugins.controllers[placement.instanceId] : null;
        return wrapper && wrapper.item ? wrapper.item.serviceFacade : null;
    }
    readonly property var playerServices: island || services
    readonly property bool onPanel: !!context && context.slot === 'island-panel'
    readonly property alias player: music.player
    readonly property alias card: music
    implicitWidth: onPanel ? width : 350
    implicitHeight: onPanel ? height : music.implicitHeight
    clip: true

    MusicCard {
        id: music
        width: root.width
        services: root.playerServices
        outputId: (root.context && root.context.outputId || 'default') + '-' + root.instanceId
        karaokeEnabled: root.playerServices.activity ? root.playerServices.activity.karaoke : false
        onKaraokeChanged: enabled => {
            if (root.playerServices.activity)
                root.playerServices.activity.karaoke = enabled;
        }
    }
}
