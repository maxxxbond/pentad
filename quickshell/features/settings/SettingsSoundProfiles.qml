pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-profiles.mjs" as Rules

// Settings → Sound → Profiles: what Music, Games and Calls change, and whether games and calls switch
// by themselves (services/SoundProfiles.qml). The profiles are saved with the sound filters.
Item {
    id: root
    required property var services
    // The heading slot of the section around this panel (SettingsSection.accessorySlot).
    property Item headerSlot: null
    readonly property var filters: services.soundFilters || null
    readonly property var switcher: services.soundProfiles || null
    readonly property var profiles: filters && filters.document.profiles ? filters.document.profiles : Rules.profileDefaults
    readonly property bool editable: !!filters && filters.writable
    property string opened: ""
    objectName: "settings-panel-sound-profiles"
    implicitHeight: cards.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }

    Column {
        id: cards
        width: root.width
        PentadToggle {
            objectName: "settings-profiles-auto"
            parent: root.headerSlot ? root.headerSlot : switchFallback
            implicitHeight: Metrics.controlSmall
            accessibleName: root.t("Automatic switching")
            checked: root.profiles.auto
            requestedEnabled: root.editable
            onToggled: {
                root.filters.setProfile("", {
                    auto: checked
                });
                checked = Qt.binding(function () {
                    return root.profiles.auto;
                });
            }
        }
        SettingsRow {
            visible: !root.headerSlot
            width: cards.width
            label: root.t("Automatic switching")
            Row {
                id: switchFallback
            }
        }
        SettingsRow {
            visible: !!root.filters && root.filters.saveError !== ""
            width: cards.width
            label: root.t("Could not save the profiles.")
        }
        Repeater {
            model: ["music", "game", "call"]
            delegate: SettingsProfileCard {
                required property string modelData
                required property int index
                width: cards.width
                services: root.services
                kind: modelData
                profile: root.profiles[modelData]
                editable: root.editable
                divided: index > 0
                active: !!root.switcher && root.switcher.current === modelData
                chosen: !!root.switcher && root.switcher.chosen === modelData
                expanded: root.opened === modelData
                onFolded: root.opened = root.opened === modelData ? "" : modelData
                onEdited: function (change) {
                    root.filters.setProfile(modelData, change);
                }
                onUsed: function (on) {
                    root.switcher.choose(on ? modelData : "");
                }
            }
        }
    }
}
