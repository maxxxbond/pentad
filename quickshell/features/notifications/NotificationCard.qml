pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import "../../logic/notifications.mjs" as Policy
import "../../logic/important.mjs" as Important
import "../../logic/local-file-uri.mjs" as LocalFile

FocusScope {
    id: root
    objectName: root.popup ? "notification-popup-card" : "notification-center-card"
    required property var services
    required property var record
    property bool expanded: false
    property bool popup: false
    property string outputId: ""
    property real now: Date.now()
    property bool replyOpen: false
    property bool readerAvailable: false
    property bool primaryLookupEnabled: !popup || engaged
    readonly property bool summary: record.summary === true
    readonly property bool summaryRoute: summary && !!services.popups && typeof services.popups.open === "function"
    readonly property bool primaryAction: summary ? summaryRoute : Policy.hasDefaultAction(record)
        || (visible && primaryLookupEnabled && canActivate())
    readonly property bool canReadFull: readerAvailable && !popup && !hidden && expanded
        && (headlineLabel.truncated || detailLabel.truncated)
    signal fullTextRequested(Item origin)
    // The lead card of a folded stack stands for its whole group: a badge on its icon counts the group,
    // its chevron unfolds it, and its close button clears it. In the list look (Settings >
    // Notifications) it also lists the next notifications, one line each, and a quiet link unfolds it.
    property int groupCount: 1
    property var stackPreview: []
    readonly property bool stackList: groupCount > 1 && stackPreview.length > 0
    property int groupUnread: 0
    property string groupKey: ""
    readonly property bool hidden: !!services.notifications && services.notifications.privacy === true && !!record.body
    readonly property bool live: record && record.wireId !== null
    readonly property bool critical: record.urgency === "critical"
    readonly property var buttons: Policy.notificationButtons(record)
    readonly property bool canReply: live && !!record.reply
    readonly property bool engaged: hover.hovered || root.activeFocus
    readonly property bool clickable: hover.hovered && (root.primaryAction || root.canActivate())
    // The look chosen in Settings → Notifications; every look keeps the same behaviour.
    readonly property string variant: {
        const style = services.notifications ? String(services.notifications.cardStyle || "") : "";
        return Policy.notificationStyles.indexOf(style) >= 0 ? style : "toast";
    }
    readonly property bool bold: variant === "bold"
    readonly property bool source: variant === "source"
    // The one-line look opens to the full card while the pointer or focus is on it.
    // A notice says it all in its title (see Policy.isNotice) and rests as a one-line capsule in every look.
    readonly property bool notice: !summary && groupCount <= 1 && message.detail === "" && Policy.isNotice(record)
    readonly property bool compact: !summary && !markOpen && (notice || (variant === "line" && !engaged && !expanded && !replyOpen))
    // Cards without app buttons get one Open button, so a request can be answered without reading it all.
    // A desktop entry is only launched outside preview and safe mode, so the button needs a live default there.
    readonly property bool offersOpen: !notice && Policy.offersOpen(record)
        && (Policy.hasDefaultAction(record) || (visible && canActivate()))
    // The close button and the expand chevron appear on hover or focus; at rest the card shows its time.
    readonly property bool showControls: engaged
    // The star was pressed and the record has more than one thing to mark: the action row offers them
    // (its sender, its whole app) in place of its buttons, so nothing covers the card.
    property bool markOpen: false
    readonly property var markOptions: markOpen ? Important.markChoices(record) : []
    onEngagedChanged: if (!engaged) markOpen = false
    // Why the record is important (logic/important.mjs), and whether its star can change that: calls and
    // critical records are always important, and hidden or preview cards keep their rules as they are.
    readonly property var importance: services.notifications && typeof services.notifications.importanceOf === "function"
        ? services.notifications.importanceOf(record) : null
    readonly property bool markable: !summary && !hidden && !services.preview && !services.safeMode && !!services.notifications
        && typeof services.notifications.setImportant === "function"
        && !(importance && (importance.reason === "call" || importance.reason === "critical"))
    readonly property int pad: notice ? 8 : bold ? 20 : 12
    // The app icon holds the left column in every look, so the sender reads first.
    readonly property int iconSize: notice ? 24 : bold ? 44 : variant === "line" ? 32 : 36
    readonly property int indent: iconSize + (notice ? 10 : bold ? 16 : 12)
    // A one-line card is exactly as tall as its icon.
    readonly property int band: iconSize
    // Fixed line boxes: the app name, the title, and the detail (caption in the compact look, body elsewhere).
    readonly property int metaLine: 16
    readonly property int titleLine: bold && !notice ? 24 : 20
    readonly property int detailLine: variant === "toast" ? 16 : 20
    readonly property int thumbSize: 40
    readonly property string appName: record.app || services.text("Unknown app")
    readonly property var message: hidden
        ? ({ headline: record.title || appName, detail: services.text("Content hidden") })
        : Policy.notificationText(record)
    function localMediaSource(path) {
        try {
            return LocalFile.fileUri(path);
        } catch (error) {
            if (!(error instanceof URIError)) throw error;
            // Ingress can truncate a path between UTF-16 surrogates. Clear the old image.
            return "";
        }
    }
    readonly property string appIconSource: {
        const icon = String(record.icon || "");
        if (!icon) return "";
        if (Quickshell.hasThemeIcon(icon)) return Quickshell.iconPath(icon, true);
        if (icon.startsWith("file://")) return icon;
        if (icon.startsWith("/")) return root.localMediaSource(icon);
        return "";
    }
    readonly property url glyphSource: Qt.resolvedUrl("../../assets/icons/material/notifications/notifications-symbolic.svg")
    readonly property string imageSource: {
        // A local file or the server's own pixmap; an app's image-path is never fetched from the network.
        const image = String(record.image || "");
        if (image.startsWith("/")) return root.localMediaSource(image);
        return /^(?:file|image):\/\//.test(image) ? image : "";
    }
    readonly property bool hasImage: imageSource !== "" && thumbImage.status !== Image.Error
    // From the data, never from child visibility: a card built inside a hidden popup window would
    // otherwise read its children as invisible and keep the body hidden after the window shows.
    readonly property bool hasBody: message.detail !== "" || hasImage
    readonly property bool hasActions: summaryRoute || buttons.length > 0 || (canReply && !replyOpen) || offersOpen
    // A folded stack with nothing to press keeps its unfold chevron at the end of the last text line
    // instead of on a row of its own, so the stack is no taller than one card.
    readonly property bool inlineUnfold: groupCount > 1 && !stackList && !compact && !hasActions && !hasImage
    readonly property int inlineUnfoldRoom: Metrics.controlSmall + Metrics.space2
    readonly property var timeLabels: ({
        now: services.text("now"), minutes: services.text("min"),
        hours: services.text("h"), yesterday: services.text("Yesterday"),
        clock: function(date) { return Qt.formatTime(date, "HH:mm"); },
        date: function(date) { return Qt.formatDate(date, "d MMM"); }
    })
    readonly property string timeText: Policy.formatNotificationTime(record.receivedAt, now, timeLabels)
    readonly property bool replyRequested: !popup && canReply && services.notifications.replyRequest === record.key
    signal expandedChangedByUser(bool expanded)
    signal activated()
    signal groupExpandRequested()
    // The card's corner, so sheets peeking out under a folded stack share its shape.
    readonly property real cornerRadius: card.extent
    width: parent ? parent.width : 320
    implicitHeight: card.height
    height: implicitHeight
    activeFocusOnTab: !popup
    Accessible.role: primaryAction && !summary ? Accessible.Button : Accessible.Grouping
    // Qt Quick dispatches the Button role's advertised Press here. A permanent
    // Accessible.onPressAction would also advertise Press on a passive Grouping.
    function accessiblePressAction() { if (primaryAction && !summary) activate(); }
    Accessible.name: summary ? message.headline : appName + ": " + message.headline + (message.detail ? ". " + message.detail : "")
    Keys.onReturnPressed: function(event) {
        event.accepted = root.canActivate();
        if (event.accepted) root.activate();
    }
    Keys.onEnterPressed: function(event) {
        event.accepted = root.canActivate();
        if (event.accepted) root.activate();
    }
    Keys.onDeletePressed: root.dismiss()
    Keys.onEscapePressed: function(event) {
        event.accepted = root.markOpen;
        root.markOpen = false;
    }

    function dismiss() {
        if (groupKey !== "") services.notifications.clearGroup(groupKey);
        else services.notifications.dismiss(record.key);
    }
    function toggleExpanded() {
        if (popup) expanded = !expanded;
        else expandedChangedByUser(!expanded);
    }
    function canActivate() {
        if (summary) return summaryRoute;
        const state = services.hyprland?.state; // re-evaluate while the displayed desktop changes
        return Policy.hasDefaultAction(record) || !!services.notifications?.activationFor?.(record);
    }
    function activate() {
        const key = record.key;
        // The summary after automatic Do not disturb stands for what waits in the center.
        if (summary) {
            if (!summaryRoute) return;
            if (typeof services.notifications.requestInbox === "function") services.notifications.requestInbox(outputId);
            services.notifications.dismiss(key);
            services.popups.open("right", outputId);
            root.activated();
            return;
        }
        const hostKey = popup ? '' : JSON.stringify([outputId, 'right']);
        if (services.notifications.activateSource(record, services.popups, hostKey)) root.activated();
    }
    function openReply() {
        if (popup) {
            services.notifications.requestReply(record.key);
            if (services.popups) services.popups.open("right", outputId);
            return;
        }
        replyOpen = true;
        replyField.forceActiveFocus();
    }
    function sendReply() {
        if (!services.notifications.reply(record.key, replyField.text)) return;
        replyField.text = "";
        replyOpen = false;
    }
    function consumeReplyRequest() {
        if (!replyRequested || !services.notifications.takeReplyRequest(record.key)) return;
        Qt.callLater(function() { root.openReply(); });
    }
    onReplyRequestedChanged: consumeReplyRequest()
    onCanReplyChanged: if (!canReply) replyOpen = false
    Component.onCompleted: consumeReplyRequest()

    component HeaderButton: PentadButton {
        id: headerButton
        width: Metrics.controlSmall - 6
        controlHeight: Metrics.controlSmall - 6
        iconSize: Metrics.panelIcon
        background: Rectangle {
            radius: Math.min(width, height) / 2
            color: headerButton.down || headerButton.hovered ? Theme.tokens.layerHover : "transparent"
            border.width: headerButton.visualFocus ? Metrics.focusRing : 0
            border.color: Theme.tokens.accent
            Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.state } }
        }
    }
    component ActionPill: PentadButton {
        id: pill
        property bool primary: false
        // Quiet actions are text until hovered: the large look and the source look's action row.
        property bool quiet: false
        property url glyph: ""
        controlHeight: Metrics.controlSmall
        leftPadding: Metrics.space3
        rightPadding: Metrics.space3
        contentItem: Item {
            // From the label's natural width, so a pill sized to its content never loops through availableWidth.
            implicitWidth: (pill.glyph.toString() !== "" ? pillIcon.width + pillRow.spacing : 0) + pillLabel.implicitWidth
            implicitHeight: Metrics.controlSmall
            Row {
                id: pillRow
                anchors.centerIn: parent
                spacing: Metrics.space2
                PentadIcon {
                    id: pillIcon
                    anchors.verticalCenter: parent.verticalCenter
                    visible: pill.glyph.toString() !== ""
                    source: pill.glyph
                    pixelSize: Metrics.panelIcon
                    color: pillLabel.color
                }
                Text {
                    id: pillLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, pill.availableWidth - (pill.glyph.toString() !== "" ? pillIcon.width + pillRow.spacing : 0)))
                    text: pill.text
                    textFormat: Text.PlainText
                    color: pill.enabled && (pill.primary || pill.hovered) ? Theme.tokens.text : Theme.tokens.textMuted
                    font.family: Theme.tokens.fontFamily
                    font.pixelSize: pill.quiet ? Metrics.textBody : Metrics.textCaption
                    font.weight: pill.quiet ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                }
            }
        }
        // The primary action is a tonal capsule, the rest are quiet text until hovered; accent never fills.
        background: Rectangle {
            radius: Math.min(width, height) / 2
            color: Qt.alpha(Theme.tokens.text, (pill.primary && !pill.quiet ? Metrics.stateSelected : 0)
                + (pill.down ? Metrics.statePressed : pill.hovered ? Metrics.stateHover : 0))
            border.width: pill.visualFocus ? Metrics.focusRing : 0
            border.color: Theme.tokens.accent
            Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.state } }
        }
    }

    ContinuousSurface {
        id: card
        objectName: "notification-card-surface"
        readonly property real swipeX: swipe.active ? Math.max(0, swipe.activeTranslation.x) : 0
        // Set once a swipe is released past the threshold: the card keeps flying out, then dismisses.
        property bool leaving: false
        x: card.leaving ? card.width + 24 : card.swipeX
        width: root.width
        height: content.height + root.pad * 2
        opacity: 1 - Math.min(card.leaving ? 1 : 0.8, Math.max(0, card.x) / Math.max(1, card.width))
        // Concentric with the icon well: its radius plus the inset, never past a capsule.
        extent: root.compact ? card.height / 2 : Math.min(card.height / 2, root.iconSize / 2 + root.pad)
        castsShadow: root.popup
        fill: root.clickable || swipe.active ? Theme.tokens.surfaceOverlay
            : root.critical ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.error, 0.07))
            : Theme.tokens.surfaceRaised
        edge: root.critical ? Qt.alpha(Theme.tokens.error, 0.5)
            : root.activeFocus && !replyField.activeFocus ? Theme.tokens.accent
            : "transparent"
        Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.state } }
        onXChanged: if (card.leaving && card.x >= card.width + 24) root.dismiss()
        Behavior on x { enabled: !swipe.active && !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.medium; easing.type: Motion.easeStandard } }

        HoverHandler {
            id: hover
            cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        }
        // Below the content, so buttons keep their own clicks.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: function(mouse) {
                if (mouse.button === Qt.MiddleButton) root.dismiss();
                else root.activate();
            }
        }
        // Popups swipe away to the right, toward the screen edge they arrived from.
        // activeTranslation is already reset when active turns false, so the release reads the last
        // offset seen during the drag. A fast flick dismisses before the distance threshold; its speed
        // (px/s, smoothed) is measured on the wall clock because centroid.velocity is unreliable.
        DragHandler {
            id: swipe
            property real lastX: 0
            property real lastVelocity: 0
            property real lastTime: 0
            enabled: root.popup && !card.leaving
            target: null
            yAxis.enabled: false
            onActiveTranslationChanged: {
                if (!active) return;
                const now = Date.now(), dt = Math.max(1, now - lastTime);
                lastVelocity = 0.5 * lastVelocity + 0.5 * (activeTranslation.x - lastX) * 1000 / dt;
                lastX = activeTranslation.x;
                lastTime = now;
            }
            onActiveChanged: {
                if (active) { lastX = 0; lastVelocity = 0; lastTime = Date.now(); return; }
                if (lastX >= card.width * 0.35 || (lastX > 24 && lastVelocity > 900)) card.leaving = true;
            }
        }

        Column {
            id: content
            x: root.pad
            y: root.pad
            width: card.width - root.pad * 2
            spacing: root.bold ? Metrics.space3 : Metrics.space2

            // The grid: one inset (root.pad) on every side; a round icon well, then the text column at
            // root.indent. Text sits on fixed line boxes (meta 16, title 20, detail 16 or 20), so the icon
            // spans exactly the first two lines: app name + title in the source look, title + first detail
            // line in the others. Time, count and the hover close button share the first line's baseline.
            Item {
                id: lead
                readonly property Item topLine: root.source && !root.compact ? appLabel : headlineLabel
                // The time slot keeps one width at rest and on hover, so nothing beside it moves.
                readonly property real slot: Math.max(timeLabel.implicitWidth + (unreadDot.visible ? unreadDot.width + 6 : 0),
                    clearButton.width + (root.markable ? starButton.width : 0))
                readonly property real chipRoom: repeatChip.visible ? repeatChip.width + Metrics.space2 : 0
                // What the first text line may use, left of the count and the time slot.
                readonly property real lineRoom: Math.max(0, lead.width - root.indent - lead.trailInset - slot - Metrics.space2 - chipRoom)
                // A capsule's end is round, so its time keeps further from the edge than the icon does.
                readonly property real trailInset: root.notice ? Metrics.space1 : 0
                width: content.width
                height: root.compact ? root.band
                    : Math.max(root.iconSize, root.hasBody ? bodyRow.y + bodyRow.height : headlineLabel.y + headlineLabel.height)

                Item {
                    id: appIconBox
                    // Centred on a one-line capsule; otherwise level with the first text line.
                    y: root.compact ? Math.round((root.band - root.iconSize) / 2) : 0
                    width: root.iconSize
                    height: root.iconSize
                    // Every sender sits in the same round well, whatever shape its own icon has.
                    Rectangle {
                        anchors.fill: parent
                        radius: Math.min(width, height) / 2
                        color: root.critical ? Qt.alpha(Theme.tokens.error, 0.14) : Theme.tokens.layerWell
                    }
                    // A folded stack counts itself on the icon, where an app's count is looked for. In the
                    // list look the count is a quieter tonal badge on the icon's lower edge, so the unread
                    // dot stays the card's only accent.
                    Rectangle {
                        objectName: "notification-group-badge"
                        z: 1
                        visible: root.groupCount > 1
                        x: parent.width - width + 5
                        y: root.stackList ? parent.height - height + 5 : -5
                        width: Math.max(height, groupBadgeLabel.implicitWidth + 10)
                        height: root.stackList ? 18 : 20
                        radius: Math.min(width, height) / 2
                        // Read: an opaque chip a clear step above the icon well, not a wash that muddies it.
                        color: root.stackList ? Qt.tint(card.fill, Qt.alpha(Theme.tokens.accent, 0.3))
                            : root.groupUnread > 0 ? Theme.tokens.accent : Qt.tint(card.fill, Theme.tokens.layerTrack)
                        // A ring of the card's own colour cuts the badge out of the icon well.
                        border.width: 2
                        border.color: card.fill
                        Accessible.role: Accessible.StaticText
                        Accessible.name: root.services.plural(root.groupCount, "{count} notification", "{count} notifications",
                            { count: root.groupCount })
                        PentadText {
                            id: groupBadgeLabel
                            anchors.centerIn: parent
                            text: root.groupCount
                            textFormat: Text.PlainText
                            role: "caption"
                            color: root.groupUnread > 0 && !root.stackList ? Theme.tokens.onAccent : Theme.tokens.text
                            font.weight: Font.DemiBold
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                    }
                    PentadIcon {
                        id: appIcon
                        objectName: "notification-app-icon"
                        anchors.centerIn: parent
                        pixelSize: Math.round(root.iconSize * 2 / 3)
                        symbolic: false
                        source: root.appIconSource
                        visible: imageStatus === Image.Ready
                        accessibleName: visible ? root.appName : ""
                    }
                    // An archived icon can point to a temporary file its app removed on exit.
                    // Keep the failed image's source intact, so showing the glyph cannot reset its status.
                    PentadIcon {
                        objectName: "notification-app-icon-fallback"
                        anchors.centerIn: parent
                        pixelSize: root.notice ? Metrics.panelIcon
                            : root.variant === "line" ? Metrics.exposedIcon : Metrics.statusIcon
                        color: root.critical ? Theme.tokens.error : Theme.tokens.text
                        source: appIcon.imageStatus === Image.Ready ? "" : root.glyphSource
                        visible: appIcon.imageStatus !== Image.Ready
                        accessibleName: visible ? root.appName : ""
                    }
                }

                // The source look names the app on its own line above the title.
                PentadText {
                    id: appLabel
                    objectName: "notification-source-line"
                    x: root.indent
                    width: Math.min(implicitWidth, lead.lineRoom)
                    visible: root.source && !root.compact
                    text: root.appName
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                    font.weight: Font.Medium
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.metaLine
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }

                // The title's natural width, measured apart from the label so sizing it never loops through wrapping.
                TextMetrics {
                    id: headlineNatural
                    font: headlineLabel.font
                    text: root.message.headline
                }
                PentadText {
                    id: headlineLabel
                    objectName: "notification-headline"
                    x: root.indent
                    y: root.compact ? Math.round((root.band - root.titleLine) / 2)
                        : root.source ? root.metaLine : 0
                    // On one line the title keeps its natural width while the detail still gets a readable share.
                    width: (root.compact && root.message.detail !== ""
                        ? Math.min(Math.ceil(headlineNatural.advanceWidth), Math.max(lead.lineRoom * 0.5, lead.lineRoom - 96))
                        : root.source && !root.compact ? lead.width - root.indent : lead.lineRoom)
                        - (root.inlineUnfold && !root.hasBody ? root.inlineUnfoldRoom : 0)
                    text: root.message.headline
                    textFormat: Text.PlainText
                    role: root.bold && !root.notice ? "section" : "body"
                    color: root.critical ? Theme.tokens.error : Theme.tokens.text
                    font.weight: root.notice ? Font.Medium : Font.DemiBold
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.titleLine
                    wrapMode: root.compact ? Text.NoWrap : Text.Wrap
                    maximumLineCount: root.compact ? 1 : root.expanded ? 4 : 2
                    elide: Text.ElideRight
                }
                // The one-line look continues the title with the detail on the same line.
                PentadText {
                    id: inlineDetail
                    objectName: "notification-inline-detail"
                    x: headlineLabel.x + headlineLabel.width + Metrics.space2
                    anchors.baseline: headlineLabel.baseline
                    width: Math.max(0, lead.lineRoom - headlineLabel.width - Metrics.space2)
                    visible: root.compact && root.message.detail !== ""
                    text: root.message.detail
                    textFormat: Text.PlainText
                    color: Theme.tokens.textMuted
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }

                // Time and the unread dot at rest; the close button takes their place on hover or focus.
                Rectangle {
                    id: unreadDot
                    anchors.right: parent.right
                    anchors.rightMargin: lead.trailInset
                    anchors.verticalCenter: timeLabel.verticalCenter
                    width: 6
                    height: 6
                    radius: Math.min(width, height) / 2
                    // A popup is new by definition; the dot marks what is still unread in the center.
                    visible: !root.popup && !root.record.read
                    opacity: root.showControls ? 0 : 1
                    color: root.critical ? Theme.tokens.error : Theme.tokens.accent
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.state } }
                }
                PentadText {
                    id: timeLabel
                    objectName: "notification-time"
                    anchors.right: unreadDot.visible ? unreadDot.left : parent.right
                    anchors.rightMargin: unreadDot.visible ? 6 : lead.trailInset
                    anchors.baseline: lead.topLine.baseline
                    text: root.timeText
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    opacity: root.showControls ? 0 : 1
                    Accessible.name: new Date(root.record.receivedAt).toLocaleString(Qt.locale(), Locale.ShortFormat)
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.state } }
                }
                HeaderButton {
                    id: clearButton
                    anchors.right: parent.right
                    anchors.verticalCenter: timeLabel.verticalCenter
                    opacity: root.showControls ? 1 : 0
                    visible: opacity > 0
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/notifications/close-symbolic.svg")
                    accessibleName: root.groupKey !== "" ? root.services.text("Clear ") + root.appName
                        : root.services.text("Dismiss notification")
                    onClicked: root.dismiss()
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.state } }
                }

                // Mark as important: the sender or the app joins the list, so it lights the notch until
                // seen. The star is accent while the record is important, and then takes it off the list.
                HeaderButton {
                    id: starButton
                    objectName: "notification-important-button"
                    anchors.right: clearButton.left
                    anchors.verticalCenter: timeLabel.verticalCenter
                    opacity: root.showControls && root.markable ? 1 : 0
                    visible: opacity > 0
                    ink: root.importance ? Theme.tokens.accent : Theme.tokens.textMuted
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/notifications/star-symbolic.svg")
                    accessibleName: root.importance ? root.services.text("Not important") : root.services.text("Mark as important")
                    onClicked: {
                        if (root.importance) {
                            root.services.notifications.setImportant(root.record, false);
                            return;
                        }
                        const choices = Important.markChoices(root.record);
                        if (choices.length === 1) root.services.notifications.setImportant(root.record, true, choices[0].kind);
                        else root.markOpen = !root.markOpen;
                    }
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.state } }
                }

                // The same notification sent again folds into this card and counts here.
                Rectangle {
                    id: repeatChip
                    objectName: "notification-repeat-chip"
                    anchors.right: parent.right
                    anchors.rightMargin: lead.trailInset + lead.slot + Metrics.space2
                    anchors.verticalCenter: timeLabel.verticalCenter
                    width: Math.max(height, repeatLabel.implicitWidth + 12)
                    height: 20
                    radius: Math.min(width, height) / 2
                    visible: root.record.repeat > 1 && root.groupCount <= 1
                    color: Theme.tokens.layerWell
                    Accessible.role: Accessible.StaticText
                    Accessible.name: root.services.text("Repeats: ") + root.record.repeat
                    PentadText {
                        id: repeatLabel
                        anchors.centerIn: parent
                        text: root.record.repeat
                        textFormat: Text.PlainText
                        role: "caption"
                        color: Theme.tokens.textMuted
                        font.weight: Font.Medium
                        wrapMode: Text.NoWrap
                    }
                }
                HeaderButton {
                    id: inlineUnfoldButton
                    objectName: "notification-inline-unfold"
                    readonly property real lastLineCentre: root.message.detail !== ""
                        ? bodyRow.y + bodyRow.height - root.detailLine / 2
                        : headlineLabel.y + headlineLabel.height - root.titleLine / 2
                    anchors.right: parent.right
                    y: Math.round(lastLineCentre - height / 2)
                    width: Metrics.controlSmall
                    controlHeight: Metrics.controlSmall
                    visible: root.inlineUnfold
                    chevron: "down"
                    accessibleName: root.services.text("Show all {count}", { count: root.groupCount })
                    onClicked: root.groupExpandRequested()
                }
                // The detail sits under the title; a picture the app sent becomes a thumbnail beside it.
                Item {
                    id: bodyRow
                    x: root.indent
                    y: headlineLabel.y + headlineLabel.height
                    width: lead.width - root.indent
                    height: Math.max(root.message.detail !== "" ? detailLabel.height : 0, root.hasImage ? thumbnail.height : 0)
                    visible: root.hasBody && !root.compact
                    PentadText {
                        id: detailLabel
                        objectName: "notification-detail"
                        width: Math.max(0, bodyRow.width - (root.hasImage ? thumbnail.width + 8 : 0)
                            - (root.inlineUnfold ? root.inlineUnfoldRoom : 0))
                        visible: text !== ""
                        text: root.message.detail
                        textFormat: Text.PlainText
                        role: root.variant === "toast" ? "caption" : "body"
                        color: Theme.tokens.textMuted
                        lineHeightMode: Text.FixedHeight
                        lineHeight: root.detailLine
                        wrapMode: Text.Wrap
                        maximumLineCount: root.expanded ? 12 : 2
                        elide: Text.ElideRight
                    }
                    ContinuousSurface {
                        id: thumbnail
                        anchors.right: parent.right
                        width: root.thumbSize
                        height: root.thumbSize
                        visible: root.hasImage
                        extent: Metrics.radiusSmall
                        fill: Theme.tokens.layerWell
                        Image {
                            id: thumbImage
                            anchors.fill: parent
                            source: root.imageSource
                            sourceSize.width: root.thumbSize * 2
                            sourceSize.height: root.thumbSize * 2
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            Accessible.ignored: true
                        }
                    }
                }
            }

            // The list look of a folded stack: the next notifications as one line each, under a
            // separator, then a quiet link that unfolds the stack. A line drops a title the card above
            // already shows, so it starts with what differs; hidden content stays hidden.
            Column {
                id: stackLines
                objectName: "notification-stack-preview"
                x: root.indent
                width: content.width - root.indent
                visible: root.stackList && !root.compact
                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.tokens.layerWell
                }
                Item {
                    width: 1
                    height: Metrics.space1
                }
                Repeater {
                    model: root.stackList ? root.stackPreview : []
                    delegate: Item {
                        id: stackLine
                        required property var modelData
                        readonly property bool lineHidden: root.hidden || (!!root.services.notifications
                            && root.services.notifications.privacy === true && !!modelData.body)
                        readonly property var message: lineHidden
                            ? ({ headline: modelData.title || root.appName, detail: "" })
                            : Policy.notificationText(modelData)
                        readonly property bool repeatsTitle: message.detail !== "" && message.headline === root.message.headline
                        width: stackLines.width
                        height: 24
                        Accessible.role: Accessible.StaticText
                        Accessible.name: message.headline + (message.detail ? ". " + message.detail : "")
                        PentadText {
                            id: stackTitle
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, stackLine.width - stackTime.width - Metrics.space2)
                            visible: !stackLine.repeatsTitle
                            text: stackLine.message.headline
                            textFormat: Text.PlainText
                            role: "caption"
                            font.weight: Font.DemiBold
                            maximumLineCount: 1
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Accessible.ignored: true
                        }
                        PentadText {
                            x: stackTitle.visible ? stackTitle.width + Metrics.space2 : 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, stackLine.width - stackTime.width - Metrics.space2 - x)
                            visible: stackLine.message.detail !== "" && width > 0
                            text: stackLine.message.detail
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            maximumLineCount: 1
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Accessible.ignored: true
                        }
                        PentadText {
                            id: stackTime
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: Policy.formatNotificationTime(stackLine.modelData.receivedAt, root.now, root.timeLabels)
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                    }
                }
                // The link's label, not its hover capsule, starts on the text column.
                PentadButton {
                    objectName: "notification-show-all"
                    x: -Metrics.space2
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    text: root.services.text("Show all {count}", { count: root.groupCount })
                    onClicked: root.groupExpandRequested()
                }
            }

            // Actions start on the text column; a text cut short gets a quiet chevron at the row's far end.
            // On a folded stack the chevron unfolds the stack instead.
            Item {
                id: actionRow
                readonly property bool unfolds: root.groupCount > 1 && !root.stackList
                readonly property bool canExpand: !root.summary && !root.compact
                    && (unfolds || root.expanded || headlineLabel.truncated || detailLabel.truncated)
                x: root.indent - (root.bold ? 10 : 0)
                width: content.width - x
                height: Math.max(actions.height, canExpand ? expandButton.height : 0)
                visible: !root.compact && (root.hasActions || root.markOpen || (canExpand && !root.inlineUnfold))
                HeaderButton {
                    id: expandButton
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlSmall
                    controlHeight: Metrics.controlSmall
                    visible: actionRow.canExpand
                    chevron: root.expanded && !actionRow.unfolds ? "up" : "down"
                    accessibleName: actionRow.unfolds ? root.services.text("Show all {count}", { count: root.groupCount })
                        : root.expanded ? root.services.text("Collapse") : root.services.text("Expand")
                    onClicked: actionRow.unfolds ? root.groupExpandRequested() : root.toggleExpanded()
                }
                Flow {
                    id: actions
                    objectName: "notification-actions-flow"
                    width: parent.width - (actionRow.canExpand ? expandButton.width + Metrics.space2 : 0)
                    spacing: root.bold ? 4 : 8
                    visible: (root.hasActions || root.canReadFull) && !root.markOpen
                    ActionPill {
                        objectName: "notification-summary-inbox"
                        visible: root.summaryRoute
                        width: Math.min(implicitWidth, actions.width)
                        primary: true
                        text: root.record.summaryCount > 0
                            ? root.services.text("View notifications · {count}", { count: root.record.summaryCount })
                            : root.services.text("View notifications")
                        onClicked: root.activate()
                    }
                    Repeater {
                        model: root.buttons
                        delegate: ActionPill {
                            required property var modelData
                            required property int index
                            width: Math.min(implicitWidth, actions.width)
                            text: modelData.label
                            primary: index === 0
                            quiet: root.bold
                            accessibleName: modelData.label
                            onClicked: root.services.notifications.invoke(root.record.key, modelData.key)
                        }
                    }
                    ActionPill {
                        width: Math.min(implicitWidth, actions.width)
                        visible: root.canReply && !root.replyOpen
                        primary: root.buttons.length === 0
                        quiet: root.bold
                        glyph: Qt.resolvedUrl("../../assets/icons/material/notifications/reply-symbolic.svg")
                        text: root.services.text("Reply")
                        onClicked: root.openReply()
                    }
                    ActionPill {
                        id: readFull
                        objectName: "notification-read-full"
                        width: Math.min(implicitWidth, actions.width)
                        visible: root.canReadFull
                        quiet: true
                        text: root.services.text("Read full text")
                        onClicked: root.fullTextRequested(readFull)
                    }
                    ActionPill {
                        objectName: "notification-open-action"
                        width: Math.min(implicitWidth, actions.width)
                        visible: root.offersOpen
                        // Reply leads when the app takes an answer in place.
                        primary: !root.canReply
                        quiet: root.bold
                        text: root.services.text("Open")
                        accessibleName: root.services.text("Open {name}", { name: root.appName })
                        onClicked: root.activate()
                    }
                }
                // Mark as important: the sender, or everything from the app.
                Flow {
                    id: markRow
                    objectName: "notification-mark-choices"
                    width: actions.width
                    spacing: root.bold ? 4 : 8
                    visible: root.markOpen
                    Repeater {
                        model: root.markOptions
                        delegate: ActionPill {
                            required property var modelData
                            required property int index
                            width: Math.min(implicitWidth, markRow.width)
                            primary: index === 0
                            quiet: root.bold
                            glyph: Qt.resolvedUrl("../../assets/icons/material/notifications/star-symbolic.svg")
                            text: modelData.kind === "person" ? modelData.name : root.services.text("All from {app}", { app: modelData.name })
                            accessibleName: modelData.kind === "person" ? root.services.text("Mark {name} as important", { name: modelData.name })
                                : root.services.text("Mark everything from {app} as important", { app: modelData.name })
                            onClicked: {
                                root.services.notifications.setImportant(root.record, true, modelData.kind);
                                root.markOpen = false;
                            }
                        }
                    }
                }
            }

            Item {
                x: root.indent
                width: content.width - root.indent
                height: Metrics.controlMedium
                visible: root.replyOpen && root.canReply
                PentadTextField {
                    id: replyField
                    anchors.left: parent.left
                    anchors.right: sendButton.left
                    anchors.rightMargin: Metrics.space2
                    height: parent.height
                    placeholderText: root.record.reply && root.record.reply.placeholder
                        ? root.record.reply.placeholder : root.services.text("Reply…")
                    accessibleName: root.services.text("Reply", { context: "reply field" })
                    maximumLength: 4096
                    onAccepted: root.sendReply()
                    Keys.onEscapePressed: { root.replyOpen = false; root.forceActiveFocus(); }
                }
                PentadButton {
                    id: sendButton
                    anchors.right: parent.right
                    width: Metrics.controlMedium
                    controlHeight: Metrics.controlMedium
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/notifications/send-symbolic.svg")
                    iconSize: Metrics.panelIcon
                    ink: Theme.tokens.accent
                    requestedEnabled: replyField.text.trim() !== ""
                    accessibleName: root.services.text("Send")
                    background: Rectangle {
                        radius: Math.min(width, height) / 2
                            color: Qt.alpha(Theme.tokens.text, sendButton.enabled ? Metrics.stateSelected + (sendButton.hovered ? Metrics.stateHover : 0) : Metrics.stateHover)
                        border.width: sendButton.visualFocus ? Metrics.focusRing : 0
                        border.color: Theme.tokens.accent
                    }
                    onClicked: root.sendReply()
                }
            }
        }
    }
}
