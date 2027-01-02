pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/game-recap-palette.mjs" as RecapPalette

// The game hub's "Stats" tab: the week's play time per day and per game, compared with the week
// before, the sessions and their frame rate (services/GameHub.qml keeps both in play-time.json).
HubTab {
    id: root
    readonly property var gameHub: services.gameHub || null
    readonly property var playTime: gameHub && gameHub.playTime ? gameHub.playTime : ({
            games: {}
        })
    property string today: Library.dayOf(new Date())
    readonly property var week: Library.weekStats(playTime, today)
    readonly property var sessions: Library.sessionStats(playTime.recent || [], today)
    readonly property var locale: services.i18n ? services.i18n.locale : Qt.locale()
    readonly property bool counting: !!services.gameMode && !!services.gameMode.settings && services.gameMode.settings.playTime === true

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function shortDurationText(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h', parts) : t('{minutes} min', parts);
    }
    onPresentedChanged: {
        if (presented)
            today = Library.dayOf(new Date());
        holdPhone();
        if (presented && gameHub && gameHub.weekOpen) {
            focusOn(saveWeek);
            recapExpanded = true;
            gameHub.weekOpen = false;
            Qt.callLater(viewport.revealPreview);
        } else if (presented) {
            recapExpanded = false;
            Qt.callLater(function () { viewport.contentY = 0; });
        }
    }

    // ---- last week, as a card to keep or send (GameHubWeekCard.qml) ----
    readonly property var recap: gameHub && gameHub.settings && gameHub.settings.weekCard !== false ? Library.weekRecap(playTime, today) : null
    readonly property var replay: services.instantReplay || null
    readonly property var phoneService: services.phone || null
    readonly property var phone: phoneService ? phoneService.primary : null
    rows: recap ? [[saveWeek].concat(phoneWeek.visible ? [phoneWeek] : [], [recapToggle])] : []
    property bool recapExpanded: false
    onRecapChanged: if (!recap) recapExpanded = false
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
    Component.onDestruction: if (phoneService)
        phoneService.release('game-week')
    Connections {
        target: root.gameHub
        ignoreUnknownSignals: true
        function onWeekOpenChanged() {
            if (root.presented && root.gameHub.weekOpen) {
                root.focusOn(saveWeek);
                root.recapExpanded = true;
                Qt.callLater(viewport.revealPreview);
                root.gameHub.weekOpen = false;
            }
        }
    }
    // Draws the card at twice its size into the clips folder; `then(path)` runs once it is written.
    function saveCard(then) {
        const folder = replay && replay.directory ? String(replay.directory) : '';
        if (weekBusy)
            return false;
        weekAction = typeof then === 'function' ? 'phone' : 'save';
        weekPicture = '';
        if (!recap || !folder) {
            weekState = 'failed';
            return false;
        }
        const path = folder + '/week-' + recap.from + '.png';
        weekState = 'saving';
        const started = exportCard.grabToImage(function (result) {
            const ok = !!result && result.saveToFile(path);
            root.weekPicture = ok ? path : '';
            root.weekState = ok ? 'saved' : 'failed';
            if (ok && root.replay && typeof root.replay.refreshCaptures === 'function')
                root.replay.refreshCaptures();
            if (ok && typeof then === 'function')
                then(path);
        }, Qt.size(exportCard.width * 2, exportCard.height * 2));
        if (!started)
            weekState = 'failed';
        return started;
    }
    function sendCard() {
        if (weekBusy || !PhoneLogic.can(phone, 'share') || !phoneService)
            return false;
        const service = phoneService;
        const deviceId = phone.id;
        return saveCard(function (path) {
            const target = service.state?.devices?.find(item => item.id === deviceId) || (root.phone?.id === deviceId ? root.phone : null);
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

    // The chosen Story composition: one bold poster and one continuous detail ledger.
    property var library: []
    readonly property bool wide: width >= 820
    readonly property var story: RecapPalette.gameStoryPalette(tokens)
    readonly property int trendPercent: week.lastWeek > 0 ? Math.round((week.total - week.lastWeek) / week.lastWeek * 100) : 0
    readonly property bool hasTrend: week.lastWeek > 0
    function compactDuration(seconds) {
        const parts = Library.durationParts(seconds);
        if (parts.hours > 0)
            return parts.minutes > 0 ? t('{hours}h {minutes}m', parts) : t('{hours}h', parts);
        return t('{minutes}m', parts);
    }
    function dateOf(day) {
        const parts = String(day).split('-').map(Number);
        return new Date(parts[0], parts[1] - 1, parts[2]);
    }
    function span(from, to) {
        const start = dateOf(from), end = dateOf(to);
        return start.toLocaleDateString(locale, start.getMonth() === end.getMonth() && start.getFullYear() === end.getFullYear() ? 'd' : 'd MMM') + '–' + end.toLocaleDateString(locale, 'd MMM');
    }
    function coverFor(entry) {
        const game = library.find(item => item.key === entry.key || item.title === entry.title);
        return game ? game.cover || game.image || game.hero || '' : '';
    }
    function share(seconds) {
        return week.total > 0 ? Math.round(seconds / week.total * 100) : 0;
    }
    onFocusColChanged: if (presented) Qt.callLater(viewport.revealFocus)
    function scrollCommand(name) {
        if (viewport.contentHeight <= viewport.height) return false;
        if (name === 'up' || name === 'down') {
            const step = Math.max(Metrics.controlLarge, viewport.height * 0.75);
            viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height, viewport.contentY + (name === 'down' ? step : -step)));
            return true;
        }
        if (name === 'accept' && focusedItem) {
            const top = focusedItem.mapToItem(viewport.contentItem, 0, 0).y;
            if (top < viewport.contentY || top + focusedItem.height > viewport.contentY + viewport.height) {
                viewport.revealFocus();
                return true;
            }
        }
        return false;
    }
    backHandler: function() {
        if (!recapExpanded) return false;
        recapExpanded = false;
        focusOn(recapToggle);
        Qt.callLater(viewport.revealFocus);
        return true;
    }
    Rectangle {
        anchors.fill: parent
        color: root.story.canvas
    }
    Flickable {
        id: viewport
        objectName: 'game-hub-stats-viewport'
        anchors.fill: parent
        contentWidth: width
        contentHeight: Math.max(height, pageBody.height)
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        clip: true
        function revealFocus() {
            const item = root.focusedItem;
            if (!item || !item.visible || !height || !root.presented) return;
            const top = item.mapToItem(contentItem, 0, 0).y;
            if (top < contentY + Metrics.space2) contentY = Math.max(0, top - Metrics.space2);
            else if (top + item.height > contentY + height - Metrics.space2)
                contentY = Math.min(contentHeight - height, top + item.height + Metrics.space2 - height);
        }
        function revealPreview() {
            if (!root.recapExpanded || !root.recap) return;
            const top = shareControls.mapToItem(contentItem, 0, 0).y;
            contentY = Math.max(0, Math.min(contentHeight - height, top - Metrics.space2));
        }
        onContentHeightChanged: if (contentY > contentHeight - height) contentY = Math.max(0, contentHeight - height)
        Item {
            id: pageBody
            readonly property real inset: root.wide ? Metrics.space5 : Metrics.space4
            readonly property real gutter: root.wide ? Metrics.space6 : Metrics.space5
            width: viewport.width
            readonly property real usable: width - 2 * inset
            readonly property real storyWidth: root.wide ? Math.round((usable - gutter) * 0.49) : usable
            readonly property real detailX: root.wide ? inset + storyWidth + gutter : inset
            readonly property real detailWidth: usable - (root.wide ? storyWidth + gutter : 0)
            readonly property real posterBottom: root.recap ? shareControls.y + shareControls.height + (root.recapExpanded ? Metrics.space4 + previewFrame.height : 0) : poster.y + poster.height
            height: Math.max(ledger.y + ledger.height, posterBottom) + inset
            Item {
                id: poster
                objectName: 'game-hub-week-hero'
                x: pageBody.inset
                y: pageBody.inset
                width: pageBody.storyWidth
                height: root.wide ? Math.max(topContent.height + width * 0.45, viewport.height - 2 * pageBody.inset - (root.recap ? shareControls.height + Metrics.space4 : 0))
                    : topContent.height + Math.round(width * 0.55)
                Column {
                    id: topContent
                    width: parent.width
                    spacing: Metrics.space3
                    Item {
                        id: headingRow
                        width: parent.width
                        height: headingText.height + (width < 380 ? dateRange.height + Metrics.space1 : 0)
                        PentadText {
                            id: headingText
                            width: parent.width - (parent.width >= 380 ? dateRange.implicitWidth + Metrics.space3 : 0)
                            solid: true
                            font.pixelSize: Math.min(Metrics.textDisplay, Math.max(Metrics.textTitle, parent.width * 0.052))
                            font.weight: Font.Bold
                            font.variableAxes: ({'wght': 700})
                            color: root.story.foreground
                            text: root.t('Your week in games')
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: Metrics.textSection
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        PentadText {
                            id: dateRange
                            x: parent.width >= 380 ? parent.width - width : 0
                            y: parent.width >= 380 ? headingText.baselineOffset - baselineOffset : headingText.height + Metrics.space1
                            solid: true
                            font.pixelSize: root.wide ? Metrics.textTitle : Metrics.textBody
                            font.weight: Font.Medium
                            font.letterSpacing: 0.65
                            color: root.story.muted
                            text: root.span(root.week.days[0].day, root.today).toLocaleUpperCase()
                            wrapMode: Text.NoWrap
                        }
                    }
                    GameHubDuration {
                        id: metric
                        objectName: 'game-hub-playtime-value'
                        width: parent.width
                        numberSize: Math.max(Metrics.textHero, parent.width * 0.265)
                        height: Math.round(numberSize * 0.93)
                        ink: root.story.foreground
                        value: root.week.total > 0 || root.counting ? root.duration(root.week.total) : '—'
                        displayValue: root.week.total > 0 || root.counting ? root.compactDuration(root.week.total) : '—'
                    }
                    Item {
                        width: parent.width
                        height: root.hasTrend ? Math.max(trend.height, trendCaption.height) : noTrend.height
                        PentadText {
                            id: trend
                            visible: root.hasTrend
                            solid: true
                            font.pixelSize: Math.min(Metrics.textHero, Math.max(Metrics.textTitle, parent.width * 0.085))
                            font.weight: Font.Black
                            font.variableAxes: ({'wght': 800})
                            color: root.story.trend
                            text: (root.trendPercent > 0 ? '+' : '') + root.trendPercent + '%'
                        }
                        PentadText {
                            id: trendCaption
                            visible: root.hasTrend
                            anchors.left: trend.right
                            anchors.leftMargin: Metrics.space3
                            anchors.right: parent.right
                            anchors.baseline: trend.baseline
                            solid: true
                            font.pixelSize: Math.min(Metrics.textDisplay, Math.max(Metrics.textBody, parent.width * 0.048))
                            color: root.story.foreground
                            text: root.t('vs last week')
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        PentadText {
                            id: noTrend
                            visible: !root.hasTrend
                            width: parent.width
                            role: 'body'
                            color: root.story.muted
                            text: root.week.total ? root.t('Played this week') : root.counting ? root.t('Play something and it shows up here.') : root.t('Play time is off in Settings → Games.')
                        }
                    }
                }
                GameHubStoryArt {
                    objectName: 'game-hub-story-art'
                    anchors.top: topContent.bottom
                    anchors.topMargin: Metrics.space4
                    anchors.bottom: poster.bottom
                    width: parent.width
                    violet: root.story.violet
                    peach: root.story.peach
                }
            }
            // The share actions always refer to the finished Monday–Sunday week shown here.
            Flow {
                id: shareControls
                objectName: 'game-hub-share-controls'
                x: poster.x
                y: poster.y + poster.height + Metrics.space4
                width: poster.width
                spacing: Metrics.space2
                visible: !!root.recap
                PentadButton {
                    id: saveWeek
                    objectName: 'game-hub-save-week'
                    variant: 'secondary'
                    controlHeight: Metrics.controlLarge
                    restFill: root.story.buttonFill
                    ink: root.story.buttonInk
                    text: root.weekAction === 'save' && root.weekState === 'saved' ? root.t('Saved to clips') : error ? root.t('Not saved') : root.t('Save picture')
                    pending: root.weekAction === 'save' && root.weekBusy
                    error: root.weekAction === 'save' && root.weekState === 'failed'
                    requestedEnabled: !root.weekBusy
                    Accessible.description: root.recap ? root.t('Save the finished week ({date})', {date: root.span(root.recap.from, root.recap.to)}) : ''
                    onClicked: root.saveCard(null)
                    HubFocusRing { shown: root.focusedItem === saveWeek }
                }
                PentadButton {
                    id: phoneWeek
                    objectName: 'game-hub-phone-week'
                    variant: 'quiet'
                    controlHeight: Metrics.controlLarge
                    ink: root.story.foreground
                    visible: PhoneLogic.can(root.phone, 'share') || (root.weekAction === 'phone' && root.weekState !== '')
                    text: root.weekState === 'requested' ? root.t('Share requested') : error ? root.t('Not sent') : root.t('To phone')
                    accessibleName: root.phone ? root.t('Send this file to {name}', {name: root.phone.name}) : root.t('To phone')
                    pending: root.weekAction === 'phone' && root.weekBusy
                    error: root.weekAction === 'phone' && (root.weekState === 'failed' || root.weekState === 'not-sent')
                    requestedEnabled: !root.weekBusy && PhoneLogic.can(root.phone, 'share')
                    Accessible.description: pending ? root.t('Sending…') : error ? root.t('Not sent') : root.weekState === 'requested' ? root.t('Share requested') : ''
                    onClicked: root.sendCard()
                    HubFocusRing { shown: root.focusedItem === phoneWeek }
                }
                PentadButton {
                    id: recapToggle
                    objectName: 'game-hub-recap-toggle'
                    variant: 'secondary'
                    controlHeight: Metrics.controlLarge
                    restFill: root.story.quietFill
                    ink: root.story.foreground
                    width: Math.min(implicitWidth, shareControls.width)
                    text: root.recap ? root.span(root.recap.from, root.recap.to) + ' · ' + root.compactDuration(root.recap.total) : ''
                    accessibleName: root.recapExpanded ? root.t('Hide finished week') : root.t('Show finished week')
                    onClicked: {
                        root.recapExpanded = !root.recapExpanded;
                        if (root.recapExpanded) Qt.callLater(viewport.revealPreview);
                    }
                    HubFocusRing { shown: root.focusedItem === recapToggle }
                }
            }
            // The preview is never drawn while collapsed. A separate offscreen instance shares
            // its exact composition for immediate, flash-free export at canonical resolution.
            Item {
                id: previewFrame
                objectName: 'game-hub-recap-preview'
                x: poster.x
                y: shareControls.y + shareControls.height + Metrics.space4
                width: poster.width
                height: root.recapExpanded && root.recap ? width * 9 / 16 : 0
                visible: root.recapExpanded && !!root.recap
                clip: true
                GameHubWeekCard {
                    id: weekCard
                    objectName: 'game-hub-week-card'
                    width: 800
                    height: 450
                    scale: previewFrame.width / width
                    transformOrigin: Item.TopLeft
                    recap: root.recap
                    tokens: root.tokens
                    text: root.t
                    plural: typeof root.services.plural === 'function' ? root.services.plural : function (count, one, other) { return (count === 1 ? one : other).replace('{count}', count); }
                    locale: root.locale
                    Accessible.ignored: !root.recapExpanded
                }
            }
            GameHubWeekCard {
                id: exportCard
                x: -width - Metrics.space6
                y: -height - Metrics.space6
                width: 800
                height: 450
                visible: !!root.recap
                recap: root.recap
                tokens: root.tokens
                text: root.t
                plural: typeof root.services.plural === 'function' ? root.services.plural : function (count, one, other) { return (count === 1 ? one : other).replace('{count}', count); }
                locale: root.locale
                Accessible.ignored: true
            }
            // A single, open ledger. Rules separate the groups; not a card in sight.
            Column {
                id: ledger
                objectName: 'game-hub-stats-ledger'
                x: pageBody.detailX
                y: root.wide ? pageBody.inset : pageBody.posterBottom + Metrics.space5
                width: pageBody.detailWidth
                spacing: 0
                PentadText {
                    width: parent.width
                    visible: !root.wide || root.week.top.length === 0
                    solid: true
                    font.pixelSize: Metrics.textTitle
                    font.weight: Font.DemiBold
                    color: root.story.foreground
                    text: root.t('Top games')
                    bottomPadding: Metrics.space3
                }
                PentadText {
                    width: parent.width
                    visible: root.week.top.length === 0
                    role: 'body'
                    color: root.story.muted
                    text: root.counting ? root.t('Play something and it shows up here.') : root.t('Play time is off in Settings → Games.')
                    bottomPadding: Metrics.space4
                }
                Repeater {
                    model: root.week.top
                    delegate: Item {
                        id: rank
                        required property var modelData
                        required property int index
                        width: ledger.width
                        height: root.wide ? Math.max(58, Math.min(88, viewport.height * 0.108)) : 62
                        readonly property bool compact: width < 440
                        readonly property real coverSide: root.wide ? Math.min(52, height - 18) : 38
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (index + 1) + '. ' + modelData.title + ', ' + root.duration(modelData.seconds) + ', ' + root.t('{percent}% of the time', {percent: root.share(modelData.seconds)})
                        PentadText {
                            id: rankNumber
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.wide ? Metrics.space6 + Metrics.space4 : Metrics.space6
                            solid: true
                            font.pixelSize: root.wide ? 36 : Metrics.textTitle
                            font.weight: Font.Bold
                            font.variableAxes: ({'wght': 700})
                            color: root.story.foreground
                            text: String(rank.index + 1).padStart(2, '0')
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                        Rectangle {
                            id: art
                            x: rankNumber.width + Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            width: rank.coverSide
                            height: width
                            radius: Metrics.radiusSmall
                            color: root.story.tile
                            clip: true
                            Accessible.ignored: true
                            PentadText {
                                anchors.centerIn: parent
                                role: 'title'
                                font.weight: Font.Bold
                                color: root.story.tileInk
                                text: rank.modelData.title.charAt(0).toLocaleUpperCase()
                                visible: artImage.status !== Image.Ready
                                Accessible.ignored: true
                            }
                            Image {
                                id: artImage
                                anchors.fill: parent
                                source: root.presented ? root.coverFor(rank.modelData) : ''
                                sourceSize: Qt.size(art.width * root.zoom, art.height * root.zoom)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                Accessible.ignored: true
                            }
                        }
                        PentadText {
                            id: shareLabel
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.wide ? 60 : 38
                            horizontalAlignment: Text.AlignRight
                            solid: true
                            font.pixelSize: root.wide ? Metrics.textTitle : Metrics.textBody
                            color: root.story.muted
                            text: root.share(rank.modelData.seconds) + '%'
                            Accessible.ignored: true
                        }
                        Column {
                            anchors.left: art.right
                            anchors.leftMargin: Metrics.space3
                            anchors.right: shareLabel.left
                            anchors.rightMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Metrics.space1
                            PentadText {
                                id: nameLabel
                                width: parent.width - (rank.compact ? 0 : durationLabel.implicitWidth + Metrics.space4)
                                solid: true
                                font.pixelSize: root.wide ? 24 : Metrics.textSection
                                font.weight: Font.Bold
                                font.variableAxes: ({'wght': 700})
                                color: root.story.foreground
                                text: rank.modelData.title
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                                Accessible.ignored: true
                            }
                            PentadText {
                                id: compactTime
                                width: parent.width
                                visible: rank.compact
                                role: 'caption'
                                color: root.story.muted
                                text: root.compactDuration(rank.modelData.seconds)
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                        }
                        PentadText {
                            id: durationLabel
                            anchors.right: shareLabel.left
                            anchors.rightMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !rank.compact
                            solid: true
                            font.pixelSize: root.wide ? Metrics.textTitle : Metrics.textBody
                            font.weight: Font.DemiBold
                            font.variableAxes: ({'wght': 650})
                            color: root.story.foreground
                            text: root.compactDuration(rank.modelData.seconds)
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: root.story.divider
                        }
                    }
                }
                Item { width: parent.width; height: Metrics.space5 }
                PentadText {
                    width: parent.width
                    visible: !root.wide
                    solid: true
                    font.pixelSize: Metrics.textTitle
                    font.weight: Font.DemiBold
                    color: root.story.foreground
                    text: root.t('Day by day')
                    bottomPadding: Metrics.space3
                }
                Item {
                    id: chartPanel
                    objectName: 'game-hub-week-chart'
                    width: parent.width
                    height: root.wide ? Math.max(132, Math.min(260, viewport.height * 0.31)) : 210
                    Accessible.role: Accessible.StaticText
                    Accessible.name: root.t('Day by day')
                    Row {
                        id: bars
                        anchors.fill: parent
                        anchors.leftMargin: Metrics.space1
                        anchors.rightMargin: Metrics.space1
                        spacing: width < 380 ? Metrics.space1 : Metrics.space2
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
                                Accessible.name: dayName.text + ': ' + (day.modelData.seconds > 0 ? root.duration(day.modelData.seconds) : (root.counting ? root.shortDurationText(0) : '—'))
                                PentadText {
                                    id: amount
                                    width: parent.width
                                    anchors.bottom: bar.top
                                    anchors.bottomMargin: Metrics.space1
                                    horizontalAlignment: Text.AlignHCenter
                                    solid: true
                                    font.pixelSize: root.wide ? 18 : Metrics.textCaption
                                    minimumPixelSize: 10
                                    fontSizeMode: Text.HorizontalFit
                                    font.weight: Font.DemiBold
                                    font.variableAxes: ({'wght': 650})
                                    color: root.story.foreground
                                    text: day.modelData.seconds > 0 ? root.compactDuration(day.modelData.seconds) : ''
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
                                }
                                Rectangle {
                                    id: bar
                                    objectName: 'game-hub-day-bar-' + day.index
                                    anchors.bottom: dayName.top
                                    anchors.bottomMargin: Metrics.space2
                                    width: parent.width
                                    height: Library.dayBarHeight(day.modelData.seconds, root.week.peak, parent.height - dayName.height - amount.height - 3 * Metrics.space2, Metrics.space1)
                                    visible: height > 0
                                    radius: Metrics.radiusSmall
                                    bottomLeftRadius: 0
                                    bottomRightRadius: 0
                                    color: day.index === 6 ? root.story.today : root.story.chart
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    id: dayName
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    solid: true
                                    font.pixelSize: root.wide ? Metrics.textSection : Metrics.textCaption
                                    minimumPixelSize: 10
                                    fontSizeMode: Text.HorizontalFit
                                    color: root.story.foreground
                                    text: day.index === 6 ? root.t('Today') : root.dateOf(day.modelData.day).toLocaleDateString(root.locale, 'ddd')
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
                                }
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: (root.wide ? Metrics.textSection : Metrics.textCaption) + Metrics.space2
                        width: parent.width
                        height: 1
                        color: root.story.divider
                    }
                }
                Item { width: parent.width; height: Metrics.space5 }
                Rectangle { width: parent.width; height: 1; color: root.story.divider }
                Item { width: parent.width; height: Metrics.space5 }
                Grid {
                    id: facts
                    objectName: 'game-hub-session-receipts'
                    width: parent.width
                    columns: width < 440 ? 1 : 3
                    spacing: Metrics.space4
                    Repeater {
                        model: [
                            {label: root.t('Sessions'), value: root.sessions.count > 0 || root.counting ? String(root.sessions.count) : '—', detail: ''},
                            {label: root.t('Longest session'), value: root.sessions.longest ? root.compactDuration(root.sessions.longest.played) : '—', detail: root.sessions.longest ? root.sessions.longest.title : ''},
                            {label: root.t('Average frame rate'), value: root.sessions.fps > 0 ? root.t('{fps} FPS', {fps: root.sessions.fps}) : '—', detail: root.sessions.fps > 0 ? '' : root.t('Needs MangoHud')}
                        ]
                        delegate: Item {
                            id: fact
                            required property var modelData
                            required property int index
                            width: (facts.width - (facts.columns - 1) * facts.spacing) / facts.columns
                            height: factText.height + Metrics.space2
                            Accessible.role: Accessible.StaticText
                            Accessible.name: modelData.label + ': ' + modelData.value + (modelData.detail ? ', ' + modelData.detail : '')
                            Rectangle {
                                anchors.right: parent.left
                                anchors.rightMargin: Metrics.space2
                                width: 1
                                height: parent.height
                                visible: facts.columns > 1 && fact.index > 0
                                color: root.story.divider
                            }
                            Column {
                                id: factText
                                width: parent.width
                                spacing: Metrics.space2
                                PentadText {
                                    width: parent.width
                                    font.pixelSize: root.wide ? 17 : Metrics.textBody
                                    color: root.story.foreground
                                    text: fact.modelData.label
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    width: parent.width
                                    height: Math.min(Metrics.textHero * 1.15, Math.max(Metrics.textDisplay, parent.width * 0.34))
                                    solid: true
                                    font.pixelSize: height
                                    font.weight: Font.Bold
                                    font.variableAxes: ({'wght': 760})
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: Metrics.textSection
                                    color: root.story.foreground
                                    text: fact.modelData.value
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    width: parent.width
                                    visible: fact.modelData.detail !== ''
                                    role: 'caption'
                                    color: root.story.muted
                                    text: fact.modelData.detail
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                    Accessible.ignored: true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Timer {
        running: root.presented && (root.weekState === 'saved' || root.weekState === 'failed' || root.weekState === 'requested' || root.weekState === 'not-sent')
        interval: 3000
        onTriggered: root.weekState = ''
    }
}
