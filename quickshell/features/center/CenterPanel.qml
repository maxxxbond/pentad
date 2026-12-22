pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.components
import qs.features.media
import qs.features.system
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/continuous-corners.mjs" as CornerGeometry
import "../../logic/floating-notch.mjs" as FloatingGeometry
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/firewall.mjs" as FirewallLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/shelf.mjs" as ShelfLogic

// The island's menu, built from the control center's own parts: one card per widget, 8 px apart, sized
// by what it holds (logic/center-panel.mjs cardLayout). It shows what goes on now: the player stands in
// the middle with its song text inside it; under it one card lists what runs now (a recording, a match,
// a download) with a quiet line of batteries and weather; a running focus session and the small widgets
// fill the room left beside the player and then make a row below. The calendar and tasks are in the right panel and
// the Stash in the left one. A widget with nothing to show (no player, nothing to send with, no weather
// city, no focus session running) takes no room.
Item {
    id: root
    // The activity facade: media, artwork, the karaoke switch.
    required property var services
    // The full shell services: Stash, phone, focus, weather, organizer, audio, text.
    required property var stashServices
    property string outputId: "default"
    property bool readOnly: true
    // The widest the sheet may grow, in pixels; outer lists drop first beyond it.
    property real maxWidth: Infinity
    property string message: ""
    // The bar holds a file over the activity side: the drop targets are awake before the pointer arrives.
    property bool dragAwake: false
    signal closeRequested
    readonly property alias musicCard: musicPlayer
    readonly property bool dragHovered: sendCard.dragHovered
    readonly property bool dragOutActive: false
    readonly property bool presented: visible && !readOnly

    readonly property var phoneService: stashServices && stashServices.phone ? stashServices.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property string phoneConsumer: "center-phone:" + outputId
    readonly property bool phoneWanted: presented && !!phoneService
    onPhoneWantedChanged: if (phoneService) {
        if (phoneWanted)
            phoneService.acquire(phoneConsumer);
        else
            phoneService.release(phoneConsumer);
    }
    Component.onDestruction: {
        if (phoneService)
            phoneService.release(phoneConsumer);
        if (firewallService)
            firewallService.release(firewallConsumer);
    }

    // With KDE Connect running and no phone in reach, a firewall that keeps KDE Connect out is the
    // likely reason; the firewall is read only then, while the panel is open.
    readonly property var firewallService: stashServices && stashServices.firewall ? stashServices.firewall : null
    readonly property string firewallConsumer: "center-firewall:" + outputId
    readonly property bool firewallWanted: presented && !!firewallService && !!phoneService && phoneService.state.kind === "ready" && !phone
    onFirewallWantedChanged: if (firewallService) {
        if (firewallWanted)
            firewallService.acquire(firewallConsumer);
        else
            firewallService.release(firewallConsumer);
    }
    readonly property bool phoneBlocked: firewallWanted && FirewallLogic.blocks(firewallService.state, "kdeconnect")
    property string firewallRequest: ""
    Connections {
        target: root.firewallService
        function onCommandFinished(requestId, result) {
            if (requestId !== root.firewallRequest)
                return;
            root.firewallRequest = "";
            if (result.ok) {
                // Ask KDE Connect to look for phones again now that they can answer.
                if (root.phoneService)
                    root.phoneService.discover();
            } else if (result.reason !== "denied") {
                root.sendDoneText = root.tr(FirewallLogic.errorText(result.reason));
                root.sendPhase = "done";
                sendDoneShown.restart();
            }
        }
    }
    function allowPhone() {
        if (readOnly || !firewallService || firewallRequest !== "")
            return;
        firewallRequest = firewallService.allow("kdeconnect");
    }

    // How a drop on the send card leaves: Settings → Network → Sending files, or the way that works.
    readonly property string sendMethod: stashServices && stashServices.config && stashServices.config.documents.interface ? stashServices.config.documents.interface.sendFiles || CenterLogic.SEND_DEFAULT : CenterLogic.SEND_DEFAULT
    property bool localSendInstalled: false
    property string localSendExecutable: "localsend"
    readonly property string sendTarget: CenterLogic.sendTarget(sendMethod, PhoneLogic.can(phone, "share"), localSendInstalled, phoneBlocked)
    // LocalSend is looked up each time the panel opens, so installing it needs no restart.
    Process {
        id: localSendProbe
        command: ["sh", "-c", "command -v \"$1\" >/dev/null", "pentad", root.localSendExecutable]
        onExited: code => root.localSendInstalled = code === 0
    }
    function probeLocalSend() {
        if (presented && !localSendProbe.running)
            localSendProbe.running = true;
    }
    onPresentedChanged: {
        probeLocalSend();
        // A fresh press on the island asks for its scene again; nothing is remembered between openings.
        if (!presented && services.activity)
            services.activity.scene = "";
    }
    Component.onCompleted: probeLocalSend()
    // What the send card says once the files are on their way.
    property string sendDoneText: ""
    property string sendFailureMessage: ""

    readonly property var organizer: stashServices ? stashServices.organizer || null : null
    readonly property date now: stashServices && stashServices.clock ? stashServices.clock.date : new Date()
    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            // With nothing playing the player keeps its place to start music, unless that is switched off.
            music: !!musicPlayer.player || !(stashServices && stashServices.config && stashServices.config.documents.interface && stashServices.config.documents.interface.idlePlayer === false),
            agenda: !!organizer,
            // A focus session is one of the row's items with a scene of its own, as the timer is.
            focus: false,
            stash: false,
            weather: !!weatherSettings && !!stashServices.weather,
            send: sendTarget !== "",
            "sound-mix": soundMix.groups.length > 0
        })
    // The song text takes the room under the player while it is switched on and there is some.
    // Set from the player's own signals: bound straight to it, the sheet would wait on a player that
    // waits on the sheet for its box.
    property bool lyricsShown: false
    // Set from the agenda's own count, which does not depend on its box.
    property int agendaCount: 0
    readonly property var layout: CenterLogic.cardLayout(CenterLogic.nowSheet(), available, {
        // Nothing playing: no song text either, so the idle player stays short.
        lyricsHeight: 0,
        // The full player with its own card, wave and song text sets its height; idle, the short row.
        playerHeight: musicPlayer.player ? Math.ceil(musicPlayer.implicitHeight) : CenterLogic.PLAYER_HEIGHT,
        listRows: {
            agenda: agendaCount
        },
        // One 44 px level per sound role, 4 px apart, with the sheet's inset above and below.
        underHeight: soundMix.groups.length * (Metrics.controlLarge + Metrics.space1) - Metrics.space1 + 2 * Metrics.space3,
        maxWidth: maxWidth,
        playerWidth: rowWidth,
        inset: cardInset
    })
    readonly property string shownMessage: message
    // The notch is the player's card. Every other card stands in from its edge by the room the notch
    // keeps under its content, with a corner drawn from the same centre as the notch's.
    readonly property real cardInset: Metrics.space3
    readonly property real cardRadius: Metrics.radiusBlock - cardInset

    // The notch: the island's row lists what runs now (the music first, then the processes most
    // urgent first) and one of them is shown here. The island asks for a scene when it is pressed
    // (services.activity.scene); the row switches it in place. With only one thing there is no row.
    readonly property var processes: services.activity && services.activity.processes ? services.activity.processes : []
    // Important notifications wait as the row's last item (logic/important.mjs importantLight).
    readonly property var importantLight: stashServices && stashServices.notifications && stashServices.notifications.importantLight
        ? stashServices.notifications.importantLight : null
    // What the row can start beside what runs (logic/center-panel.mjs withStarters).
    readonly property var focusSessions: stashServices && stashServices.focusSessions ? stashServices.focusSessions : null
    readonly property var starterAbilities: ({
            focus: !!focusSessions,
            timer: !!services.activity && typeof services.activity.timerCommand === "function",
            recording: !!(stashServices && stashServices.desktop)
        })
    readonly property var tabs: CenterLogic.withStarters(CenterLogic.notchTabs(processes, available.music, importantLight),
        starterAbilities, { focus: !!focusSessions && focusSessions.phase !== "idle" })
    readonly property string requestedScene: services.activity && services.activity.scene ? services.activity.scene : ""
    readonly property string sceneKey: CenterLogic.notchScene(tabs, requestedScene)
    readonly property bool musicScene: sceneKey === "music"
    readonly property bool importantScene: sceneKey === "important"
    readonly property var sceneActivity: {
        for (let i = 0; i < tabs.length; i++)
            if (tabs[i].key === sceneKey) {
                const activity = tabs[i].activity;
                // A starter shows the length it would start with.
                if (activity && activity.kind === "start")
                    return Object.assign({}, activity, {
                        totalSeconds: activity.start === "focus" && focusSessions ? (focusSessions.focusLength || 25) * 60 : activity.start === "timer" && services.activity && services.activity.timerSeconds > 0 ? services.activity.timerSeconds : 0
                    });
                return activity;
            }
        return null;
    }
    // Two layers and no more: the host wraps the panel in the bar's colour, and inside it one card
    // hangs from the row's lit item like a folder from its tab (continuous-corners.mjs notchGeometry).
    // The item, its joins and the card are one colour (`notchFill`), tinted by the cover or the
    // process's state. Under a filled strip the tab meets the card at the bar seam. On a
    // transparent bar FloatingNotch owns both fills from top to bottom; the crown holds only
    // the row controls. Both variants read the lit item's live bounds from the row.
    readonly property bool drawsOwnSurface: true
    // From the host: the strip over the bar that the row stands in (as wide as this panel, the bar's
    // height, clipped at the bar's edge), the bar's height, and whether the notch is asked open.
    property Item crownHost: null
    // Host at the inner card origin, in front of this output's bar and behind the content.
    property var floatingHost: null
    // The painted island plate, relative to floatingHost. Both items slide with the bar.
    readonly property rect sourcePlate: floatingHost ? floatingHost.plateRect : Qt.rect(0, 0, 0, 0)
    readonly property bool joined: floatsFree && !!floatingHost && sourcePlate.width > 0
    readonly property Item floatingSurface: joined ? chrome : null
    property real barHeight: 0
    property bool notchShown: true
    // How far the tab's top stands above the bar's edge: the tab is centred in the bar's height.
    readonly property real tabRise: joined ? Math.max(0, -sourcePlate.y - capsulePad) : barHeight > 0 ? (barHeight + tabHeight) / 2 : tabHeight + Metrics.space1
    readonly property real rowWidth: Math.ceil(notchRow.implicitWidth)
    // The card's top under the bar's edge: the item's foot plus the gap, less what of it the bar holds.
    readonly property real neck: Math.max(0, tabHeight + cardGap - tabRise)
    // Under a transparent bar two layers flow (floatsFree): the island's capsule (as tall as the bar's
    // capsules, `capsuleHeight`) into an outer card in the bar's colour, `outerPad` round the inner
    // card, and the lit item into the inner card, which starts `outerPad` under the capsule's foot.
    readonly property real capsuleHeight: joined ? sourcePlate.height : barHeight > 4 ? Math.min(36, barHeight - 4) : 36
    // One layer padding for both layers, in the capsule and round the card alike.
    readonly property real capsulePad: Metrics.space1
    readonly property real outerPad: capsulePad
    readonly property real tabHeight: floatsFree ? capsuleHeight - 2 * capsulePad : CenterLogic.TAB_HEIGHT
    // The outer card stands a plate's gap under the bar's capsules, so it never touches the telemetry's
    // or the tools' plates beside the island.
    readonly property real outerGap: Metrics.space2
    readonly property real cardGap: floatsFree ? capsuleHeight - capsulePad + outerGap + outerPad - tabHeight : CenterLogic.NOTCH_GAP
    // The outer layer, from the capsule's top (`outerTop` above the lit item's) to the outer card's foot.
    readonly property real outerTop: tabRise + capsulePad
    readonly property real tabsHeight: neck
    readonly property color notchFill: Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(musicScene ? musicPlayer.artAccent : importantScene ? importantView.toneColor : processScene.toneColor, 0.24))
    readonly property real contentWidth: Math.round(musicScene ? layout.width : Math.max(importantScene ? importantView.implicitWidth : processScene.implicitWidth, rowWidth))
    readonly property real contentHeight: musicScene ? layout.height : importantScene ? importantView.implicitHeight : processScene.implicitHeight
    function pickScene(key) {
        if (services.activity)
            services.activity.scene = key;
    }
    // Focus starts from its own band (the knob, or a pull to a length): the notch then follows the
    // session to its own item, as the starter's Start button does.
    Connections {
        target: root.focusSessions
        function onPhaseChanged() {
            if (root.requestedScene === "start-focus" && root.focusSessions.phase === "focus")
                root.pickScene("focus");
        }
    }
    implicitWidth: contentWidth
    // The island widens to the notch, or under a transparent bar only to the row it holds.
    readonly property real notchWidth: presented ? (floatsFree ? rowWidth : implicitWidth) : 0
    onNotchWidthChanged: if (services.activity && services.activity.notchWidth !== undefined)
        services.activity.notchWidth = notchWidth
    readonly property url notchCover: presented && musicPlayer.artState && musicPlayer.artState.kind === "ready" ? musicPlayer.artState.source : ""
    implicitHeight: tabsHeight + contentHeight + (messageText.visible ? Metrics.space2 + messageText.implicitHeight : 0) + (musicScene ? cardInset : 0)
    // How much of the panel its host shows while it opens or closes (-1: all). The card ends there with
    // its own corners, so it grows out of the bar instead of sliding.
    property real revealHeight: -1
    readonly property real shownHeight: revealHeight >= 0 ? Math.min(height, revealHeight) : height
    readonly property var notchShape: joined ? ({path: "", cardTop: 0}) : CornerGeometry.notchGeometry(width, tabRise + shownHeight, Metrics.radiusBlock,
        notchRow.litX, Math.max(0, notchRow.litWidth), tabHeight, cardGap)
    // BarWindow supplies the effective mode: the keyboard and karaoke restore the filled strip.
    readonly property bool floatsFree: floatingHost ? floatingHost.capsuleMode : !!(stashServices && stashServices.config && stashServices.config.documents.layout
        && stashServices.config.documents.layout.barTransparent === true)
    FloatingNotch {
        id: chrome
        objectName: "center-floating-notch"
        parent: root.floatingHost || root
        visible: root.joined && root.visible
        x: -root.outerPad
        y: -root.outerTop
        pad: root.outerPad
        surfaceColor: Theme.tokens.surface
        topColor: root.notchFill
        bottomColor: Theme.tokens.surfaceRaised
        gradientEnd: root.tabRise + root.height
        tintOpacity: root.readOnly || root.revealHeight < 0 ? 1 : CenterLogic.rowFace(root.lead)
        frame: FloatingGeometry.floatingNotchFrame({
            width: chrome.visible ? root.width : 0,
            shown: root.shownHeight, rise: root.tabRise, wipe: root.headShown,
            pad: root.outerPad, capsule: root.capsuleHeight, gap: root.outerGap, radius: Metrics.radiusBlock,
            sourceX: root.sourcePlate.x, sourceWidth: root.sourcePlate.width,
            rowX: notchRow.rowX, rowWidth: notchRow.rowWidth,
            tabX: notchRow.litX, tabWidth: notchRow.litWidth
        })
    }
    Shape {
        objectName: "center-notch-surface"
        visible: !root.joined
        // From the tab's top. The host shows this from the bar's edge down; the row draws the part on
        // the bar.
        y: -root.tabRise
        width: root.width
        height: root.tabRise + root.shownHeight
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            // The island's part is the colour itself; from the card's top it deepens to the bottom.
            fillGradient: LinearGradient {
                x1: 0
                y1: root.notchShape.cardTop
                x2: 0
                y2: root.tabRise + root.height
                GradientStop {
                    position: 0
                    color: root.notchFill
                }
                GradientStop {
                    position: 1
                    color: Theme.tokens.surfaceRaised
                }
            }
            PathSvg {
                path: root.notchShape.path || "M 0 0"
            }
        }
    }

    // The row of what runs now, on the bar: the music first, then the processes. Its lit item is the
    // notch's tab; another item switches the scene in place, the lit one again closes the notch.
    // The row shows only as wide as the island has made room on the bar (`barReveal`), so on the way out
    // and back it never stands over the island's neighbours: it spreads with the island's capsule.
    readonly property real barReveal: CenterLogic.barReveal(lead, services.activity ? services.activity.notchRoom : 0,
        floatsFree ? capsuleHeight / 2 - capsulePad * lead : tabHeight / 2 * (1 - lead), width)
    // Under a transparent bar the island's capsule is what spreads, so the row shows inside its height.
    readonly property bool revealInCapsule: barReveal >= 0 && floatsFree && !!crownHost
    Item {
        id: crownClip
        parent: root.crownHost || root
        z: 1
        x: root.barReveal < 0 ? 0 : (root.width - width) / 2
        width: root.barReveal < 0 ? root.width : root.barReveal
        y: root.revealInCapsule ? Math.max(0, (root.barHeight - root.capsuleHeight) / 2) : 0
        height: root.revealInCapsule ? root.capsuleHeight : parent ? parent.height : 0
        clip: root.barReveal >= 0
    }
    NotchTabs {
        id: notchRow
        parent: crownClip
        x: -crownClip.x
        faceShown: CenterLogic.rowFace(root.lead)
        wipe: root.headShown
        floating: root.floatsFree
        cardGap: root.cardGap
        tabHeight: root.tabHeight
        drawTab: !root.joined
        rowShown: root.revealHeight < 0 ? 1 : root.travelShown >= 0 ? CenterLogic.rowShare(root.travelShown, 1) : CenterLogic.rowShare(root.shownHeight, root.height)
        y: (root.crownHost ? root.crownHost.height : 0) - root.tabRise - crownClip.y
        width: root.width
        height: implicitHeight
        visible: root.presented
        enabled: root.notchShown
        tabFill: root.notchFill
        tabs: root.tabs
        current: root.sceneKey
        musicCover: root.notchCover
        musicTitle: musicPlayer.player ? musicPlayer.player.title || "" : ""
        sharing: !!root.stashServices && !!root.stashServices.notifications && root.stashServices.notifications.importantHidden === true
        text: root.tr
        plural: function (count, one, other) {
            return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
        }
        onPicked: key => {
            if (key === root.sceneKey)
                root.closeRequested();
            else
                root.pickScene(key);
        }
    }

    // What a scene's buttons can reach in this shell, and what they do.
    readonly property var replay: stashServices ? stashServices.instantReplay || null : null
    readonly property var sceneAbilities: ({
            stopRecording: !!(replay && replay.recording) || !!(stashServices && stashServices.desktop),
            replay: !!replay && replay.active === true,
            resume: !!(stashServices && stashServices.gameMode),
            timer: !!services.activity && typeof services.activity.timerCommand === "function",
            activity: !!(stashServices && stashServices.toolWorkspace && stashServices.popups),
            notifications: !!(stashServices && stashServices.popups),
            steam: !!(stashServices && stashServices.gameHub),
            report: !!(stashServices && stashServices.gameDiagnostics),
            focus: !!focusSessions,
            recording: !!(stashServices && stashServices.desktop)
        })
    // A starter's Start: focus and the timer then show as their own items; a
    // recording first picks what to record, so the notch steps out of its way.
    // "timer:900" starts the timer for a length pulled on its band.
    function startFromRow(what) {
        if (readOnly)
            return;
        const pulledSeconds = what.indexOf("timer:") === 0 ? Number(what.slice(6)) || 0 : 0;
        if (pulledSeconds > 0)
            what = "timer";
        if (what === "focus" && focusSessions) {
            focusSessions.start();
            pickScene("focus");
        } else if (what === "timer" && services.activity) {
            services.activity.timerCommand("start", pulledSeconds);
            pickScene("timer");
        } else if (what === "recording" && stashServices.desktop) {
            pickScene("recording");
            closeRequested();
            stashServices.desktop.command("record");
        }
    }
    function runSceneAction(id) {
        if (readOnly)
            return;
        if (id.indexOf("start-") === 0) {
            startFromRow(id.slice(6));
        } else if (id === "stop-recording") {
            if (replay && replay.recording)
                replay.toggleRecording();
            else if (stashServices.desktop)
                stashServices.desktop.command("record");
        } else if (id === "save-replay" && replay) {
            if (typeof replay.saveLast === "function")
                replay.saveLast(30, "");
            else
                replay.save();
        } else if (id === "open-steam-downloads") {
            Quickshell.execDetached(["xdg-open", "steam://open/downloads"]);
        } else if (id === "resume-game" && stashServices.gameMode) {
            stashServices.gameMode.resume();
            closeRequested();
        } else if (id.indexOf("timer-") === 0 && services.activity) {
            services.activity.timerCommand(id.slice(6));
        } else if (id === "end-focus" && focusSessions) {
            focusSessions.toggle();
        } else if (id === "show-notifications" && stashServices.popups) {
            stashServices.popups.open("right", outputId);
            if (stashServices.gameMode)
                stashServices.gameMode.clearMissed();
        } else if (id === "copy-game-report" && stashServices.gameDiagnostics && sceneActivity) {
            stashServices.gameDiagnostics.copyReport(sceneActivity);
        } else if (id === "open-game-report" && stashServices.gameDiagnostics && sceneActivity) {
            stashServices.gameDiagnostics.openReport(sceneActivity);
            closeRequested();
        } else if (id === "dismiss-game-report" && stashServices.gameDiagnostics && sceneActivity) {
            stashServices.gameDiagnostics.dismiss(sceneActivity);
        } else if (id === "show-activity" && stashServices.toolWorkspace) {
            stashServices.toolWorkspace.showActivity();
            stashServices.popups.open("left", outputId);
        }
    }

    // The activity facade has no text(); the full services carry the shell language.
    function tr(source, args) {
        return stashServices.text(source, args);
    }
    function card(id) {
        const cards = layout.cards;
        for (let i = 0; i < cards.length; i++)
            if (cards[i].id === id)
                return cards[i];
        return null;
    }

    // idle, working, done: the send card shows it after a drop.
    property string sendPhase: "idle"
    function sendToPhone(uris) {
        if (readOnly || !phone || !PhoneLogic.can(phone, "share") || sendPhase === "working")
            return false;
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) {
            message = tr("Only files and links can go to the phone.");
            return false;
        }
        message = "";
        sendPhase = "working";
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function (result) {
            root.sendDoneText = root.tr("Sent");
            root.sendPhase = result && result.ok ? "done" : "idle";
            if (result && result.ok)
                sendDoneShown.restart();
            else {
                root.sendFailureMessage = root.tr("Could not send to {name}.", {
                    name: name
                });
                root.message = root.sendFailureMessage;
            }
        });
        return true;
    }
    function phoneAction(action) {
        if (readOnly || !phone || !PhoneLogic.can(phone, action))
            return;
        const name = phone.name;
        const done = function (result) {
            if (!result || !result.ok)
                root.message = root.tr("Could not reach {name}.", {
                    name: name
                });
        };
        message = "";
        if (action === "ring")
            phoneService.ring(phone.id, done);
        else if (action === "clipboard")
            phoneService.sendClipboard(phone.id, done);
    }
    // LocalSend opens with the files as separate decoded paths; the user picks the device there.
    function openLocalSend(uris) {
        if (readOnly || !localSendInstalled)
            return false;
        let paths = [];
        if (uris && uris.length) {
            const parsed = ShelfLogic.localFilePaths(uris);
            if (!parsed.ok) {
                message = tr("Only local files can go to LocalSend.");
                return false;
            }
            paths = parsed.paths;
        }
        message = "";
        Quickshell.execDetached([localSendExecutable].concat(paths));
        sendDoneText = tr("Opened in LocalSend");
        sendPhase = "done";
        sendDoneShown.restart();
        return true;
    }
    function sendWith(target, uris) {
        return target === "localsend" ? openLocalSend(uris) : sendToPhone(uris);
    }
    function receiveSendDrop(drop) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : {
            ok: false
        };
        if (!parsed.ok || readOnly) {
            drop.accepted = false;
            return;
        }
        if (sendTarget === "ask") {
            sendCard.waiting = parsed.uris;
            askExpiry.restart();
            drop.accept(Qt.CopyAction);
            return;
        }
        if (sendWith(sendTarget, parsed.uris))
            drop.accept(Qt.CopyAction);
        else
            drop.accepted = false;
    }
    // Files left waiting for a choice are let go after a while, and when the panel closes.
    Timer {
        id: askExpiry
        interval: 20000
        onTriggered: sendCard.waiting = []
    }
    Timer {
        id: sendDoneShown
        interval: 2600
        onTriggered: root.sendPhase = "idle"
    }
    onVisibleChanged: if (!visible) {
        message = "";
        sendCard.waiting = [];
    }

    // While the notch opens or closes its content rides the card's lower edge out of the bar and back,
    // cut off at the card's top, instead of being uncovered in place.
    readonly property real contentShift: shownHeight - height
    // The notch's start, ahead of the card. The island of this output follows it (LiveIsland notchProgress).
    // From the host: how far the notch has travelled, 0..1 (-1: no host says). The lead follows it and
    // not the shown height, which never falls under the card's corners and so began with a jump.
    property real travelShown: -1
    readonly property real lead: !presented ? 0 : revealHeight < 0 || height <= 0 ? 1
        : travelShown >= 0 ? CenterLogic.notchLead(travelShown, 1)
        : CenterLogic.notchLead(Math.max(0, headShown) + shownHeight, notchHead + height)
    // The notch unrolls from its tab's top (shell/ActivityStage.qml): how tall the part on the bar is,
    // and how much of it shows so far (-1: all).
    readonly property real notchHead: tabRise
    property real headShown: -1
    onLeadChanged: publishLead()
    function publishLead() {
        const shared = services.activity;
        if (!shared || shared.notchLead === undefined)
            return;
        if (lead > 0) {
            shared.notchOutput = outputId;
            shared.notchLead = lead;
        } else if (shared.notchOutput === outputId) {
            shared.notchLead = 0;
        }
    }
    Item {
        id: cardBody
        y: root.tabsHeight
        width: root.width
        height: Math.max(0, root.shownHeight - root.tabsHeight)
        clip: root.contentShift < 0
    }
    ProcessScene {
        id: processScene
        parent: cardBody
        y: root.contentShift
        width: root.width
        visible: !root.musicScene && !root.importantScene && !!scene
        activity: root.sceneActivity
        can: root.sceneAbilities
        visualizer: root.services.visualizer || null
        sessions: root.readOnly ? null : root.focusSessions
        timer: root.readOnly ? null : root.services.activity || null
        text: root.tr
        plural: function (count, one, other) {
            return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
        }
        onActionRequested: id => root.runSceneAction(id)
    }

    ImportantScene {
        id: importantView
        parent: cardBody
        y: root.contentShift
        width: root.width
        visible: root.importantScene
        services: root.stashServices
        outputId: root.outputId
        shown: root.presented && root.importantScene
        onCloseRequested: root.closeRequested()
    }

    Item {
        id: grid
        objectName: "center-grid"
        parent: cardBody
        x: Math.round((root.width - width) / 2)
        y: root.contentShift
        width: root.layout.width
        height: root.layout.height
        // The player and its widgets are the music's scene; a process's scene stands in their place.
        visible: root.musicScene

        // One raised card under each widget, as the control center draws its own. The corners are
        // concentric with the panel's: its radius less the padding between them.
        Repeater {
            model: root.layout.cards
            // The same continuous corners as the player's own card and the panel, not round ones.
            delegate: ContinuousSurface {
                required property var modelData
                // The notch itself is the player's card, playing or idle: a second card in the bar's
                // colour would cover it and cut the lit tab off from it.
                visible: modelData.id !== "music"
                x: modelData.x
                y: modelData.y
                width: modelData.width
                height: modelData.height
                extent: root.cardRadius
                fill: Theme.tokens.surface
                clipContent: false
            }
        }
        // The full player on its card: cover, title, seek, transport, and the song text inside it.
        Item {
            id: musicBox
            objectName: "center-card-music"
            readonly property var box: root.card("music")
            visible: !!box
            x: box ? box.x : 0
            y: box ? box.y : 0
            width: box ? box.width : 0
            height: box ? box.height : 0
            clip: true
            MusicCard {
                id: musicPlayer
                width: parent.width
                // The notch is the player's card: no second fill inside it.
                cardFill: "transparent"
                // The full player: its card takes the cover's colour with the live sound wave behind
                // the controls, the source on top, the song text with its search and timing below.
                sheet: false
                // No source row above it: the sources show over the cover on hover.
                coverSources: true
                // The song text keeps one room from track to track (its tools, then three lines), so the
                // panel does not jump while it loads or between songs.
                lyricsSteadyHeight: 36 + Metrics.space1 + 3 * 26
                services: root.services
                outputId: root.outputId
                karaokeEnabled: root.services.activity ? root.services.activity.karaoke : false
                function syncLyrics() {
                    root.lyricsShown = lyricsOpen && (lyricsMode === "synced" || lyricsMode === "plain");
                }
                onLyricsOpenChanged: syncLyrics()
                onLyricsModeChanged: syncLyrics()
                Component.onCompleted: syncLyrics()
                onKaraokeChanged: enabled => {
                    if (root.services.activity)
                        root.services.activity.karaoke = enabled;
                }
            }
            // Nothing playing: the song that played last, ready to go on, and the music sources.
            IdlePlayer {
                visible: !musicPlayer.player
                width: parent.width
                height: CenterLogic.PLAYER_HEIGHT
                services: root.services
                stashServices: root.stashServices
                readOnly: root.readOnly
                outputId: root.outputId
                text: root.tr
                shown: visible && root.presented
                onLaunched: root.closeRequested()
            }
        }
        // The game, voice chat and music, one level each: under the player while the song text is off.
        Item {
            id: mixCard
            objectName: "center-card-sound-mix"
            readonly property var box: root.card("sound-mix")
            visible: !!box
            x: box ? box.x : 0
            y: box ? box.y : 0
            width: box ? box.width : 0
            height: box ? box.height : 0
            clip: true
            Accessible.role: Accessible.Grouping
            Accessible.name: root.tr("Sound mix")
            SoundMix {
                id: soundMix
                x: Metrics.space4 + Metrics.space1
                y: Math.max(Metrics.space2, Math.round((mixCard.height - implicitHeight) / 2))
                width: mixCard.width - 2 * x
                services: root.stashServices
                consumerId: "center-sound-mix:" + root.outputId
                presented: root.presented
            }
        }
        AgendaList {
            objectName: "center-card-agenda"
            box: root.card("agenda")
            organizer: root.organizer
            text: root.tr
            plural: function (count, one, other) {
                return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
            }
            now: root.now
            readOnly: root.readOnly
            onCalendarOpened: root.closeRequested()
            onCountChanged: root.agendaCount = count
            Component.onCompleted: root.agendaCount = count
        }
        FocusTile {
            objectName: "center-card-focus"
            cornerRadius: root.cardRadius
            box: root.card("focus")
            sessions: root.stashServices.focusSessions || null
            text: root.tr
            enabled: !root.readOnly
        }
        WeatherTile {
            objectName: "center-card-weather"
            cornerRadius: root.cardRadius
            box: root.card("weather")
            weather: root.stashServices.weather || null
            settings: root.weatherSettings
            now: root.now
            text: root.tr
            presented: root.presented && !!root.weatherSettings
        }
        SendTile {
            id: sendCard
            objectName: "center-card-send"
            cornerRadius: root.cardRadius
            box: root.card("send")
            target: root.sendTarget || "phone"
            phone: root.phone
            text: root.tr
            readOnly: root.readOnly
            dragAwake: root.dragAwake
            phase: root.sendPhase === "idle" && root.message && root.message === root.sendFailureMessage ? "failed" : root.sendPhase
            doneText: root.sendDoneText
            allowing: root.firewallRequest !== ""
            onAction: name => root.phoneAction(name)
            onAllowRequested: root.allowPhone()
            onFilesDropped: drop => root.receiveSendDrop(drop)
            onChosen: target => {
                const uris = sendCard.waiting;
                sendCard.waiting = [];
                askExpiry.stop();
                root.sendWith(target, uris);
            }
            onLocalSendRequested: if (root.openLocalSend([]))
                root.closeRequested()
        }
    }
    PentadText {
        id: messageText
        parent: cardBody
        y: root.contentShift + root.contentHeight + Metrics.space2
        x: grid.x
        width: grid.width
        visible: !!root.shownMessage
        text: root.shownMessage
        role: "caption"
        color: Theme.tokens.error
        renderType: Text.NativeRendering
    }
}
