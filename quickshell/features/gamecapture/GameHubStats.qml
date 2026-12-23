pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/phone.mjs" as PhoneLogic

// The game hub's "Stats" tab: the week's play time per day and per game, compared with the week
// before, the sessions and their frame rate (services/GameHub.qml keeps both in play-time.json).
HubTab {
    id: root
    readonly property var gameHub: services.gameHub || null
    readonly property var playTime: gameHub ? gameHub.playTime : ({ games: {} })
    property string today: Library.dayOf(new Date())
    readonly property var week: Library.weekStats(playTime, today)
    readonly property var sessions: Library.sessionStats(playTime.recent || [], today)
    readonly property var locale: services.i18n ? services.i18n.locale : Qt.locale()
    readonly property bool counting: !!services.gameMode && !!services.gameMode.settings && services.gameMode.settings.playTime === true

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function short(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h', parts) : t('{minutes} min', parts);
    }
    function change() {
        if (!(week.lastWeek > 0))
            return '';
        const percent = Math.round((week.total - week.lastWeek) / week.lastWeek * 100);
        return percent >= 0 ? t('{percent}% more than last week', { percent: percent }) : t('{percent}% less than last week', { percent: -percent });
    }

    onPresentedChanged: {
        if (presented)
            today = Library.dayOf(new Date());
        holdPhone();
        if (presented && gameHub && gameHub.weekOpen) {
            focusOn(saveWeek);
            gameHub.weekOpen = false;
        }
    }

    // ---- last week, as a card to keep or send (GameHubWeekCard.qml) ----
    readonly property var recap: gameHub && gameHub.settings && gameHub.settings.weekCard !== false ? Library.weekRecap(playTime, today) : null
    readonly property var replay: services.instantReplay || null
    readonly property var phoneService: services.phone || null
    readonly property var phone: phoneService ? phoneService.primary : null
    rows: recap ? [[saveWeek].concat(phoneWeek.visible ? [phoneWeek] : [])] : []
    // The originating action owns the feedback even when sending first needs to render the card.
    property string weekPicture: ''
    property string weekState: ''
    property string weekAction: ''
    readonly property bool weekBusy: weekState === 'saving' || weekState === 'sending'
    function holdPhone() {
        if (!phoneService)
            return;
        if (presented)
            phoneService.acquire('game-week');
        else
            phoneService.release('game-week');
    }
    Component.onDestruction: if (phoneService) phoneService.release('game-week')
    Connections {
        target: root.gameHub
        ignoreUnknownSignals: true
        function onWeekOpenChanged() {
            if (root.presented && root.gameHub.weekOpen) {
                root.focusOn(saveWeek);
                root.gameHub.weekOpen = false;
            }
        }
    }
    // Draws the card at twice its size into the clips folder; `then(path)` runs once it is written.
    function saveCard(then) {
        const folder = replay && replay.directory ? String(replay.directory) : '';
        if (weekBusy) return false;
        weekAction = typeof then === 'function' ? 'phone' : 'save';
        weekPicture = '';
        if (!recap || !folder) {
            weekState = 'failed';
            return false;
        }
        const path = folder + '/week-' + recap.from + '.png';
        weekState = 'saving';
        const started = weekCard.grabToImage(function (result) {
            const ok = !!result && result.saveToFile(path);
            root.weekPicture = ok ? path : '';
            root.weekState = ok ? 'saved' : 'failed';
            if (ok && root.replay && typeof root.replay.refreshCaptures === 'function') root.replay.refreshCaptures();
            if (ok && typeof then === 'function') then(path);
        }, Qt.size(weekCard.width * 2, weekCard.height * 2));
        if (!started) weekState = 'failed';
        return started;
    }
    function sendCard() {
        if (weekBusy || !PhoneLogic.can(phone, 'share') || !phoneService)
            return false;
        const service = phoneService;
        const deviceId = phone.id;
        return saveCard(function (path) {
            const target = service.state?.devices?.find(item => item.id === deviceId)
                || (root.phone?.id === deviceId ? root.phone : null);
            if (!PhoneLogic.can(target, 'share')) {
                root.weekState = 'not-sent';
                return;
            }
            root.weekState = 'sending';
            service.share(deviceId, [Rules.fileUri(path)], function (result) {
                // The KDE Connect acknowledgement says it accepted the request, not that it arrived.
                root.weekState = result && result.ok ? 'requested' : 'not-sent';
            });
        });
    }

    // ---- the numbers ----
    Row {
        id: numbers
        width: parent.width
        spacing: Metrics.space4
        readonly property real cardWidth: (width - 3 * spacing) / 4
        Repeater {
            model: [
                { value: root.duration(root.week.total), label: root.t('Played this week'), detail: root.change() },
                { value: String(root.sessions.count), label: root.t('Sessions'), detail: root.sessions.longest ? root.t('Longest: {title}, {time}', { title: root.sessions.longest.title, time: root.short(root.sessions.longest.played) }) : '' },
                { value: root.week.top.length ? root.week.top[0].title : '—', label: root.t('Played most'), detail: root.week.top.length ? root.duration(root.week.top[0].seconds) : '' },
                { value: root.sessions.fps > 0 ? root.t('{fps} FPS', { fps: root.sessions.fps }) : '—', label: root.t('Average frame rate'), detail: root.sessions.fps > 0 ? '' : root.t('Needs MangoHud') }
            ]
            delegate: HubCard {
                id: number
                required property var modelData
                width: numbers.cardWidth
                PentadText {
                    width: parent.width
                    role: 'body'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: number.modelData.label
                }
                PentadText {
                    width: parent.width
                    role: 'display'
                    solid: true
                    font.weight: Font.Bold
                    color: Theme.tokens.textStrong
                    text: number.modelData.value
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    role: 'caption'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: number.modelData.detail || ' '
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
        }
    }

    // ---- the week, day by day ----
    HubCard {
        id: chart
        anchors.top: numbers.bottom
        anchors.topMargin: Metrics.space4
        anchors.left: parent.left
        width: Math.round((parent.width - Metrics.space4) * 0.6)
        title: root.t('This week')
        Row {
            id: bars
            width: parent.width
            height: 220
            spacing: Metrics.space3
            readonly property real barWidth: (width - 6 * spacing) / 7
            Repeater {
                model: root.week.days
                delegate: Item {
                    id: day
                    required property var modelData
                    required property int index
                    width: bars.barWidth
                    height: bars.height
                    Accessible.role: Accessible.StaticText
                    Accessible.name: dayName.text + ": " + (amount.text || (root.counting ? root.short(0) : '—'))
                    PentadText {
                        id: amount
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: bar.top
                        anchors.bottomMargin: Metrics.space1
                        role: 'caption'
                        solid: true
                        color: Theme.tokens.textMuted
                        text: day.modelData.seconds >= 60 ? root.short(day.modelData.seconds)
                            : day.modelData.seconds > 0 ? root.t('{seconds} s', {seconds: day.modelData.seconds}) : ''
                        Accessible.ignored: true
                    }
                    Rectangle {
                        id: bar
                        objectName: 'game-hub-day-bar-' + day.index
                        anchors.bottom: dayName.top
                        anchors.bottomMargin: Metrics.space2
                        width: parent.width
                        height: Library.dayBarHeight(day.modelData.seconds, root.week.peak,
                            parent.height - dayName.height - amount.height - 3 * Metrics.space2, Metrics.space1)
                        visible: height > 0
                        radius: Metrics.radiusSmall
                        color: day.index === 6 ? Theme.tokens.accent : Qt.alpha(Theme.tokens.accent, 0.55)
                        Accessible.ignored: true
                    }
                    // A neutral baseline tick locates an empty day without plotting phantom minutes.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: bar.bottom
                        width: Math.min(parent.width, Metrics.space3)
                        height: 1
                        visible: !bar.visible
                        color: Theme.tokens.layerHandle
                        Accessible.ignored: true
                    }
                    PentadText {
                        id: dayName
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: 'caption'
                        solid: true
                        font.weight: day.index === 6 ? Font.DemiBold : Font.Normal
                        color: day.index === 6 ? Theme.tokens.accent : Theme.tokens.textMuted
                        Accessible.ignored: true
                        text: {
                            const parts = day.modelData.day.split('-').map(Number);
                            return day.index === 6 ? root.t('Today') : new Date(parts[0], parts[1] - 1, parts[2]).toLocaleDateString(root.locale, 'ddd');
                        }
                    }
                }
            }
        }
    }

    // ---- the week, game by game ----
    HubCard {
        id: gamesCard
        anchors.top: numbers.bottom
        anchors.topMargin: Metrics.space4
        anchors.left: chart.right
        anchors.leftMargin: Metrics.space4
        anchors.right: parent.right
        title: root.t('Games this week')
        PentadText {
            width: parent.width
            visible: root.week.top.length === 0
            role: 'body'
            color: Theme.tokens.textMuted
            text: root.counting ? root.t('Play something and it shows up here.') : root.t('Play time is off in Settings → Games.')
        }
        Repeater {
            model: root.week.top
            delegate: Column {
                id: entry
                required property var modelData
                width: parent.width
                spacing: Metrics.space2
                Item {
                    width: parent.width
                    height: name.height
                    PentadText {
                        id: name
                        anchors.left: parent.left
                        anchors.right: time.left
                        anchors.rightMargin: Metrics.space3
                        role: 'body'
                        solid: true
                        color: Theme.tokens.text
                        text: entry.modelData.title
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        id: time
                        anchors.right: parent.right
                        role: 'body'
                        solid: true
                        color: Theme.tokens.textMuted
                        text: root.duration(entry.modelData.seconds)
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 6
                    radius: height / 2
                    color: Theme.tokens.layerWell
                    Rectangle {
                        width: parent.width * (root.week.top.length ? entry.modelData.seconds / root.week.top[0].seconds : 0)
                        height: parent.height
                        radius: height / 2
                        color: Theme.tokens.accent
                    }
                }
            }
        }
    }

    // ---- last week, under this week's games ----
    Column {
        id: weekBlock
        anchors.top: gamesCard.bottom
        anchors.topMargin: Metrics.space4
        anchors.left: gamesCard.left
        anchors.right: parent.right
        visible: !!root.recap
        spacing: Metrics.space3
        GameHubWeekCard {
            id: weekCard
            width: parent.width
            height: Math.round(width * 9 / 16)
            recap: root.recap
            text: root.t
            plural: typeof root.services.plural === 'function' ? root.services.plural : function (count, one, other) { return (count === 1 ? one : other).replace('{count}', count); }
            locale: root.locale
        }
        Row {
            spacing: Metrics.space3
            PentadButton {
                id: saveWeek
                iconRasterScale: root.zoom
                variant: 'primary'
                leadingIcon: Qt.resolvedUrl('../../assets/icons/material/screenshot/save-symbolic.svg')
                text: root.weekAction === 'save' && root.weekState === 'saved' ? root.t('Saved to clips')
                    : error ? root.t('Not saved') : root.t('Save picture')
                pending: root.weekAction === 'save' && root.weekBusy
                error: root.weekAction === 'save' && root.weekState === 'failed'
                requestedEnabled: !root.weekBusy
                Accessible.description: pending ? root.t('Saving…') : error ? root.t('Not saved') : ''
                onClicked: root.saveCard(null)
                HubFocusRing { shown: root.focusedItem === saveWeek }
            }
            PentadButton {
                id: phoneWeek
                iconRasterScale: root.zoom
                variant: 'quiet'
                visible: PhoneLogic.can(root.phone, 'share') || (root.weekAction === 'phone' && root.weekState !== '')
                leadingIcon: Qt.resolvedUrl('../../assets/icons/material/devices/smartphone-symbolic.svg')
                text: root.weekState === 'requested' ? root.t('Share requested') : error ? root.t('Not sent') : root.t('To phone')
                accessibleName: root.phone ? root.t('Send this file to {name}', { name: root.phone.name }) : root.t('To phone')
                pending: root.weekAction === 'phone' && root.weekBusy
                error: root.weekAction === 'phone' && (root.weekState === 'failed' || root.weekState === 'not-sent')
                requestedEnabled: !root.weekBusy && PhoneLogic.can(root.phone, 'share')
                Accessible.description: pending ? root.t('Sending…') : error ? root.t('Not sent')
                    : root.weekState === 'requested' ? root.t('Share requested') : ''
                onClicked: root.sendCard()
                HubFocusRing { shown: root.focusedItem === phoneWeek }
            }
        }
        Timer {
            running: root.presented && (root.weekState === 'saved' || root.weekState === 'failed' || root.weekState === 'requested' || root.weekState === 'not-sent')
            interval: 3000
            onTriggered: root.weekState = ''
        }
    }
}
