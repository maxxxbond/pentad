pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/network.mjs" as NetworkLogic
import "../../logic/network-settings.mjs" as Net
import "../../logic/network-instrument.mjs" as Instrument

Item {
    id: root
    objectName: "network-controls-selector"
    required property var services
    property bool selectorMode: false
    // The control center also has separate Ethernet status, VPN and diagnostics.
    property bool instrument: false
    property bool autoScanOnOpen: true
    signal pageRequested(string page)
    signal revealRequested(Item item, Item anchorRow)
    signal focusHeaderRequested()
    readonly property var networkService: services.network
    readonly property var settings: services.networkSettings || null
    readonly property var status: settings ? settings.status : null
    readonly property var adapterState: networkService.state
    readonly property var value: adapterState.kind === "ready" ? adapterState.value : null
    readonly property bool wifiPresent: !!value && (value.devices || []).some(function(d) { return d.type === "wifi"; })
    readonly property bool radioReady: !!value && wifiPresent && value.wifiHardwareEnabled && value.wifiEnabled === true
    readonly property bool writable: networkService.active && !networkService.safeMode
    readonly property bool busy: pendingRequestId !== "" || forgetRequestId !== "" || queuedConnect || !!networkService.operation
    readonly property bool scanAvailable: visible && writable && radioReady && !scanning
    readonly property bool scanning: !!networkService.rescanning
    readonly property var ethernet: {
        if (!instrument) return [];
        const links = Net.devicesOfKind(status, "ethernet");
        // Preserve the native link if the enrichment helper is missing or still loading.
        // Never invent an IP, physical carrier or default route from native 'connected'.
        for (const device of value ? value.devices || [] : []) {
            if (device.type === "wired" && !links.some(function(link) { return link.id === device.name; }))
                links.push({ id: device.name, nativeOnly: true, connected: device.connected, carrier: device.carrier });
        }
        return links;
    }
    property string scanRequestId: ""
    property string scanError: ""
    property string pendingRequestId: ""
    property string pendingWifiToggleId: ""
    property string pendingKind: ""
    property string pendingKey: ""
    property string error: ""
    property string passwordError: ""
    property bool recoveryOpen: false
    property string detailsKey: ""
    readonly property var detailsPoint: detailsKey ? shownByKey[detailsKey] || null : null
    property bool credentialPromptOpen: false
    readonly property bool passwordPage: instrument && credentialPromptOpen
    property bool passwordRevealed: false
    readonly property bool canLeaveForm: !pendingRequestId && !forgetRequestId
    property var joinPoint: null
    property bool submittedSecret: false
    property bool queuedConnect: false
    property var forgetPoint: null
    property string forgetUuid: ""
    property string forgetRequestId: ""
    property string returnKey: ""
    property int returnIndex: 0
    property bool returnWasConnected: false
    readonly property string formKey: forgetPoint ? keyOf(forgetPoint)
        : credentialPromptOpen || recoveryOpen ? keyOf(joinPoint) : detailsKey
    readonly property string joinDisambiguation: joinPoint && shownAccessPoints.some(p =>
        p.name === joinPoint.name && keyOf(p) !== formKey) ? [joinPoint.device, joinPoint.security].filter(Boolean).join(" · ") : ""
    property var shownAccessPoints: []
    property var shownByKey: ({})
    property var heldServices: null
    property var heldScanner: null
    property bool complete: false
    width: parent ? parent.width : 320
    implicitHeight: card.implicitHeight

    ListModel { id: connectedKeys }
    ListModel { id: nearbyKeys }

    function keyOf(point) { return point ? NetworkLogic.accessPointKey(point) : ""; }
    function indexOfKey(model, key) {
        for (let i = 0; i < model.count; ++i) if (model.get(i).apKey === key) return i;
        return -1;
    }
    function choiceRow(key) {
        const index = indexOfKey(connectedKeys, key);
        return index >= 0 ? connectedList.itemAt(index) : nearbyList.itemAt(indexOfKey(nearbyKeys, key));
    }
    function syncKeys(model, points) {
        const keys = new Set(points.map(keyOf));
        // Retain order and delegate identity under the pointer even if two signals cross.
        for (let i = model.count - 1; i >= 0; --i) {
            const key = model.get(i).apKey;
            if (keys.has(key)) keys.delete(key);
            else model.remove(i);
        }
        for (const key of keys) model.append({ apKey: key });
    }
    function refreshShown() {
        const next = radioReady
            ? NetworkLogic.mergeAccessPoints(shownAccessPoints, value.accessPoints || [], !!value.wifiScanEnabled) : [];
        const byKey = {};
        for (const point of next) byKey[keyOf(point)] = point;
        shownAccessPoints = next;
        shownByKey = byKey;
        syncKeys(connectedKeys, next.filter(function(p) { return p.connected; }));
        syncKeys(nearbyKeys, next.filter(function(p) { return !p.connected; }));
    }
    function syncOwnership() {
        if (!complete) return;
        const wantScan = visible && autoScanOnOpen && writable && radioReady ? networkService : null;
        if (heldScanner !== wantScan) {
            const oldScan = heldScanner;
            heldScanner = wantScan;
            if (oldScan) oldScan.setScanOwner(root, false);
            if (wantScan) {
                if (!shownAccessPoints.length) firstScan.restart();
                wantScan.setScanOwner(root, true);
            } else firstScan.stop();
        }
        const next = visible && instrument ? services : null;
        if (next === heldServices) return;
        const previous = heldServices;
        heldServices = next;
        if (previous) {
            if (previous.networkSettings) previous.networkSettings.release();
            if (previous.privateNetworks) previous.privateNetworks.release(root);
        }
        if (next) {
            if (next.networkSettings) next.networkSettings.acquire();
            if (next.privateNetworks) next.privateNetworks.acquire(root);
        }
    }
    function toggleScan() {
        if (!scanAvailable) return;
        scanError = "";
        scanRequestId = networkService.rescan(root) || "";
    }
    function run(id, kind, key) {
        if (!id) return false;
        pendingKind = kind || "";
        pendingKey = key || "";
        pendingRequestId = id;
        pendingWifiToggleId = kind === "wifi-toggle" ? id : "";
        error = "";
        return true;
    }
    function resetJoin() {
        queuedConnect = false;
        queueTimeout.stop();
        passwordRevealed = false;
        passwordField.clear();
        submittedSecret = false;
        passwordError = "";
        recoveryOpen = false;
        credentialPromptOpen = false;
        joinPoint = null;
    }
    function resetForget() { forgetPoint = null; forgetUuid = ""; }
    function rememberChoice(point, key) {
        returnKey = key;
        returnWasConnected = !!point.connected;
        returnIndex = Math.max(0, indexOfKey(returnWasConnected ? connectedKeys : nearbyKeys, key));
    }
    function focusChoice(key) {
        Qt.callLater(function() {
            if (!root.visible) return;
            let row = root.choiceRow(key);
            if (!row) {
                const preferred = root.returnWasConnected ? connectedList : nearbyList;
                const other = root.returnWasConnected ? nearbyList : connectedList;
                const list = preferred.count ? preferred : other;
                if (list.count) row = list.itemAt(Math.min(root.returnIndex, list.count - 1));
            }
            if (row) row.focusChoice();
            else if (scanButton.visible && scanButton.enabled) scanButton.forceActiveFocus(Qt.TabFocusReason);
            else root.focusHeaderRequested();
        });
    }
    function revealChoice(row) {
        if (complete && visible && row && row.choiceFocused) revealRequested(row, null);
    }
    function revealForm() {
        if (!complete || !form.visible || !form.activeFocus) return;
        content.forceLayout();
        revealRequested(form, passwordPage ? null : choiceRow(formKey));
    }
    function cancelForm() {
        if (!canLeaveForm) return;
        resetJoin(); resetForget(); error = ""; detailsKey = "";
        focusChoice(returnKey);
    }
    function openPassword() {
        recoveryOpen = false;
        credentialPromptOpen = true;
        Qt.callLater(function() {
            if (!root.visible || !root.credentialPromptOpen) return;
            passwordField.forceActiveFocus(Qt.OtherFocusReason);
            if (root.submittedSecret) passwordField.selectAll();
            root.revealForm();
        });
    }
    function openRecovery(message) {
        credentialPromptOpen = false;
        passwordRevealed = false;
        passwordError = "";
        recoveryOpen = true;
        error = services.text(message);
        Qt.callLater(function() {
            if (!root.visible || !root.recoveryOpen || root.busy) return;
            retryButton.forceActiveFocus(Qt.OtherFocusReason);
            root.revealForm();
        });
    }
    function choose(point) {
        if (busy || !point) return;
        if (point.connected) {
            if (instrument) pageRequested("network-details");
            else {
                const key = keyOf(point);
                const open = detailsKey !== key;
                resetJoin(); resetForget(); error = ""; scanError = "";
                rememberChoice(point, key);
                detailsKey = open ? key : "";
            }
            return;
        }
        if (!writable) return;
        const key = keyOf(point);
        if (credentialPromptOpen && key === formKey) { openPassword(); return; }
        if (recoveryOpen && key === formKey) { startJoin(); return; }
        resetJoin(); resetForget(); error = ""; scanError = ""; detailsKey = "";
        rememberChoice(point, key);
        // Keep only the identity and authentication capability, never a native handle.
        joinPoint = { name: point.name, device: point.device, security: point.security, canUsePsk: point.canUsePsk,
            profileToken: NetworkLogic.wifiProfileToken(point.profiles) };
        if (!point.known && point.canUsePsk) openPassword();
        else startJoin();
    }
    function startJoin() {
        if (!joinPoint || !radioReady || !writable || pendingRequestId || forgetRequestId) return;
        const p = joinPoint;
        if (!networkService.findNetwork(p.name, p.device, p.security)) {
            if (!queuedConnect) { queuedConnect = true; queueTimeout.restart(); if (scanAvailable) toggleScan(); }
            return;
        }
        queuedConnect = false; queueTimeout.stop();
        const withSecret = submittedSecret && passwordField.text !== "";
        const id = networkService.connectNetwork(p.name, p.device, withSecret ? passwordField.text : undefined, p.security, p.profileToken);
        if (!run(id, "connect", keyOf(p))) error = services.text("Another network action is in progress.");
    }
    function submitPassword() {
        if (busy || !credentialPromptOpen || !joinPoint || !joinPoint.canUsePsk || !passwordField.text) return;
        if (!NetworkLogic.validWifiPassword(joinPoint.security, passwordField.text)) {
            passwordError = services.text("Use 8–63 ASCII characters or exactly 64 hexadecimal digits.");
            error = "";
            passwordField.forceActiveFocus(Qt.OtherFocusReason);
            return;
        }
        passwordError = "";
        passwordRevealed = false;
        submittedSecret = true;
        startJoin();
    }
    function disconnectPoint(p) {
        if (!p || busy || !radioReady || !writable) return;
        const live = shownByKey[keyOf(p)];
        if (!live || !live.connected) return;
        resetJoin(); resetForget(); detailsKey = "";
        run(networkService.disconnectNetwork(live.name, live.device, live.security), "disconnect", keyOf(live));
    }
    function profileUuid(p) { return p ? NetworkLogic.wifiProfileUuid(p, status) : ""; }
    function askForget(p) {
        const uuid = profileUuid(p);
        if (!writable || busy || !uuid || !settings || settings.safeMode || settings.preview) return;
        resetJoin(); error = ""; scanError = ""; detailsKey = "";
        rememberChoice(p, keyOf(p));
        forgetPoint = { name: p.name, device: p.device, security: p.security };
        forgetUuid = uuid;
        Qt.callLater(function() { if (root.forgetPoint) { cancelButton.forceActiveFocus(); root.revealForm(); } });
    }
    function confirmForget() {
        if (!forgetPoint || !writable || !settings || settings.safeMode || settings.preview || busy) return;
        if (profileUuid(shownByKey[keyOf(forgetPoint)]) !== forgetUuid || !forgetUuid) {
            resetForget(); error = services.text("The saved connection changed. Select it again."); return;
        }
        forgetRequestId = settings.forget(forgetUuid) || "";
        if (!forgetRequestId) error = services.text("Could not finish the network action");
    }
    function finish(id, result) {
        if (!id) return;
        if (id === scanRequestId) {
            scanRequestId = "";
            scanError = result.ok ? "" : services.text("Could not refresh Wi-Fi networks.");
            return;
        }
        if (id !== pendingRequestId) return;
        const kind = pendingKind;
        const key = pendingKey;
        const recovery = NetworkLogic.wifiJoinRecovery(result.reason);
        pendingRequestId = ""; pendingWifiToggleId = ""; pendingKind = ""; pendingKey = "";
        if (!visible || !writable || (kind !== "wifi-toggle" && !radioReady)) { resetJoin(); return; }
        if (result.ok) {
            error = "";
            if (kind === "connect") { resetJoin(); focusChoice(key); }
        } else if (kind === "connect" && joinPoint && keyOf(joinPoint) === key
            && (recovery.kind === "retry" || recovery.kind === "password" && joinPoint.canUsePsk)) {
            if (recovery.kind === "password") {
                error = submittedSecret ? services.text("That password did not work. Try again.") : "";
                openPassword();
            } else openRecovery(recovery.message);
        } else {
            const wasPasswordPage = passwordPage;
            resetJoin();
            if (wasPasswordPage) focusChoice(key);
            error = ["ambiguous-profile", "profile-security-mismatch"].includes(result.reason)
                ? services.text("Choose the saved profile in Network settings.")
                : result.reason === "profile-changed" ? services.text("The saved connection changed. Select it again.")
                : result.reason === "secrets-required" || result.reason === "credentials-unsupported"
                ? services.text("This network needs credentials that Pentad cannot ask for.")
                : services.text("Could not finish the network action") + " (" + (result.reason || "failed") + ")";
        }
    }
    // Notify signals can reach us before bindings derived from the new snapshot (value, radioReady).
    // Coalesce into the next Qt turn so an arriving scan never reads the previous access-point list.
    function syncView() {
        if (!complete) return;
        refreshShown();
        if (detailsKey && !detailsPoint?.connected) detailsKey = "";
        syncOwnership();
        if (shownAccessPoints.length) firstScan.stop();
        if (queuedConnect && !pendingRequestId) startJoin();
        if (!radioReady) { resetJoin(); resetForget(); detailsKey = ""; }
    }
    onAdapterStateChanged: if (complete) Qt.callLater(syncView)
    onRadioReadyChanged: if (complete) Qt.callLater(syncView)
    onInstrumentChanged: syncOwnership()
    onAutoScanOnOpenChanged: syncOwnership()
    onWritableChanged: { syncOwnership(); if (complete && !writable) { resetJoin(); resetForget(); } }
    onServicesChanged: syncOwnership()
    onVisibleChanged: {
        syncOwnership();
        if (complete && !visible) { resetJoin(); resetForget(); error = ""; scanError = ""; detailsKey = ""; }
    }
    Component.onCompleted: { complete = true; syncView(); Qt.callLater(syncView); }
    Component.onDestruction: {
        complete = false;
        if (heldScanner) heldScanner.setScanOwner(root, false);
        if (heldServices && heldServices.networkSettings) heldServices.networkSettings.release();
        if (heldServices && heldServices.privateNetworks) heldServices.privateNetworks.release(root);
    }
    Timer { id: firstScan; interval: 8000 }
    Timer {
        id: queueTimeout
        interval: 12000
        onTriggered: {
            root.queuedConnect = false;
            if (root.joinPoint) root.openRecovery(NetworkLogic.wifiJoinRecovery("network-lost").message);
        }
    }
    Connections {
        target: root.networkService
        function onCommandFinished(id, result) { root.finish(id, result); }
    }
    Connections {
        target: root.settings
        function onCommandFinished(id, result) {
            if (!id || id !== root.forgetRequestId) return;
            root.forgetRequestId = "";
            if (result.ok) { root.resetForget(); root.focusChoice(root.returnKey); }
            else root.error = root.services.text("Could not finish the network action") + " (" + (result.reason || "failed") + ")";
        }
    }

    component NetworkRow: WifiNetworkRow {
        id: networkRow
        required property string apKey
        Layout.fillWidth: true
        visible: !root.passwordPage
        point: root.shownByKey[apKey] || null
        services: root.services
        actionOpen: apKey === root.formKey
        writable: root.writable && root.radioReady && !root.busy
        readDetails: root.radioReady && !root.busy
        distinguish: !!point && root.shownAccessPoints.some(function(p) {
            return p.name === point.name && root.keyOf(p) !== apKey;
        })
        showForget: root.instrument && !!root.settings
        allowForget: !!root.profileUuid(point) && !!root.settings && !root.settings.preview && !root.settings.safeMode
        joining: (root.pendingKind === "connect" && root.pendingKey === apKey)
            || (root.queuedConnect && root.keyOf(root.joinPoint) === apKey)
        disconnecting: root.pendingKind === "disconnect" && root.pendingKey === apKey
        onChoiceFocusedChanged: if (choiceFocused) Qt.callLater(root.revealChoice, networkRow)
        onYChanged: if (choiceFocused) Qt.callLater(root.revealChoice, networkRow)
        onChoose: root.choose(point)
        onDisconnectRequested: root.disconnectPoint(point)
        onForgetRequested: root.askForget(point)
    }

    // Inline dialog actions keep their normal desktop hit targets, with flat
    // corners and tonal keyboard focus rather than adding a panel-wide outline.
    component InlineAction: PentadButton {
        id: button
        controlHeight: root.passwordPage ? Metrics.controlMedium : Metrics.controlSmall + 2
        restFill: Theme.tokens.surfaceOverlay
        background: Rectangle {
            readonly property real stateAmount: button.down ? Metrics.statePressed
                : button.hovered || button.visualFocus ? Metrics.stateHover : 0
            radius: root.passwordPage ? height / 2 : Metrics.radiusSmall
            border.width: 0
            color: stateAmount <= 0 ? button.variantFill : button.quiet
                ? Qt.alpha(Theme.tokens.text, stateAmount) : Qt.tint(button.variantFill, Qt.alpha(button.ink, stateAmount))
            opacity: button.enabled || button.pending ? 1 : Metrics.stateDisabled
        }
    }

    PentadCard {
        id: card
        objectName: "network-selector-card"
        width: root.width
        fill: root.selectorMode ? "transparent" : Theme.tokens.surfaceRaised
        extent: root.selectorMode ? 0 : Metrics.radiusLarge
        clipContent: !root.selectorMode
        implicitHeight: content.implicitHeight + (root.selectorMode ? 0 : 24)
        Column {
            id: content
            objectName: "network-selector-content"
            anchors.fill: parent
            anchors.margins: root.selectorMode ? 0 : 12
            spacing: Metrics.space1

            Row {
                visible: !root.selectorMode
                width: content.width
                spacing: Metrics.space2
                PentadText {
                    text: root.services.text("Wi-Fi"); role: "section"
                    width: Math.max(0, parent.width - wifiToggle.width - scanButton.width - 16)
                }
                PentadToggle {
                    id: wifiToggle
                    objectName: "networkWifiToggle"
                    accessibleName: root.services.text("Wi-Fi")
                    checkable: false
                    pending: !!root.pendingWifiToggleId
                    pendingDescription: root.services.text("In progress")
                    Binding on checked {
                        value: !!root.value && root.value.wifiEnabled === true
                        when: !wifiToggle.down && !root.pendingWifiToggleId
                        restoreMode: Binding.RestoreNone
                    }
                    requestedEnabled: root.writable && root.wifiPresent && root.value.wifiHardwareEnabled
                        && typeof root.value.wifiEnabled === "boolean" && !root.busy
                    onClicked: root.run(root.networkService.setWifiEnabled(!checked), "wifi-toggle")
                }
                PentadButton {
                    id: scanButton
                    iconSource: Qt.resolvedUrl("../../assets/icons/fluent/fluent-arrow-clockwise-symbolic.svg")
                    accessibleName: root.services.text("Scan networks")
                    requestedEnabled: root.scanAvailable
                    pending: root.scanning
                    onClicked: root.toggleScan()
                }
            }

            PentadText {
                visible: !root.value || root.networkService.safeMode
                text: !root.value ? (root.networkService.preview ? root.services.text("Preview · read only")
                    : root.services.text("Network service unavailable")) : root.services.text("Read only in safe mode")
                width: parent.width; role: "caption"; color: Theme.tokens.textMuted
            }

            GridLayout {
                id: rows
                width: content.width
                columns: 1
                rowSpacing: Metrics.space1
                readonly property int firstNearbyRow: connectedKeys.count
                readonly property int choiceCount: firstNearbyRow + nearbyKeys.count
                readonly property int targetRow: {
                    if (!root.formKey) return -1;
                    const connected = root.indexOfKey(connectedKeys, root.formKey);
                    if (connected >= 0) return connected;
                    const nearby = root.indexOfKey(nearbyKeys, root.formKey);
                    return nearby >= 0 ? firstNearbyRow + nearby : -1;
                }
                readonly property int formRow: targetRow < 0 ? choiceCount : targetRow + 1
                function rowWithForm(row) { return form.visible && row >= formRow ? row + 1 : row; }

                Repeater {
                    id: connectedList
                    model: connectedKeys
                    delegate: NetworkRow {
                        required property int index
                        Layout.row: rows.rowWithForm(index)
                        Layout.column: 0
                    }
                }
                Repeater {
                    id: nearbyList
                    model: nearbyKeys
                    delegate: NetworkRow {
                        required property int index
                        Layout.row: rows.rowWithForm(rows.firstNearbyRow + index)
                        Layout.column: 0
                    }
                }

                // Keep one credential editor alive across scans. The drawer gives it its own
                // page; the Settings selector and Forget confirmation keep their inline layout.
                FocusScope {
                    id: form
                    objectName: "wifi-action-form"
                    visible: root.formKey !== ""
                    Layout.row: root.passwordPage ? 0 : rows.formRow
                    Layout.column: 0
                    Layout.fillWidth: true
                    implicitHeight: editor.implicitHeight
                    // Layout polish can place us a frame after the prompt takes focus.
                    onYChanged: if (activeFocus) Qt.callLater(root.revealForm)
                    onHeightChanged: if (activeFocus) Qt.callLater(root.revealForm)
                    Keys.onEscapePressed: event => { root.cancelForm(); event.accepted = true; }

                    Column {
                        id: editor
                        x: root.passwordPage ? Metrics.networkListInset : Metrics.networkListLabelX
                        width: Math.max(0, form.width - x - Metrics.networkListInset)
                        topPadding: root.passwordPage ? Metrics.space2 : 0
                        spacing: root.passwordPage ? Metrics.space3 : Metrics.space1

                        Item {
                            visible: root.detailsKey === "" && (root.passwordPage || !!root.forgetPoint || rows.targetRow < 0)
                            width: editor.width
                            height: Math.max(targetCopy.implicitHeight, wifiBadge.visible ? wifiBadge.height : 0)
                            Rectangle {
                                id: wifiBadge
                                visible: root.passwordPage
                                width: Metrics.controlLarge
                                height: width
                                radius: width / 2
                                color: Theme.tokens.surfaceOverlay
                                anchors.verticalCenter: parent.verticalCenter
                                PentadIcon {
                                    anchors.centerIn: parent
                                    pixelSize: Metrics.exposedIcon
                                    source: Qt.resolvedUrl("../../assets/icons/material/network/wifi-lock-symbolic.svg")
                                    color: Theme.tokens.accent
                                }
                            }
                            Column {
                                id: targetCopy
                                x: wifiBadge.visible ? wifiBadge.width + Metrics.space3 : 0
                                width: Math.max(0, parent.width - x)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Metrics.space1
                                PentadText {
                                    objectName: "wifi-action-target"
                                    width: targetCopy.width
                                    text: root.forgetPoint ? root.services.text("Forget {name}?", { name: root.forgetPoint.name })
                                        : root.joinPoint ? root.joinPoint.name : ""
                                    role: root.passwordPage ? "title" : "body"
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                PentadText {
                                    objectName: "wifi-action-target-radio"
                                    visible: root.credentialPromptOpen && (root.passwordPage || root.joinDisambiguation !== "")
                                    width: targetCopy.width
                                    text: root.joinDisambiguation || root.services.text("Secured network")
                                    role: "caption"; color: Theme.tokens.textMuted
                                    elide: Text.ElideRight; maximumLineCount: 1
                                }
                            }
                        }
                        PentadText {
                            objectName: "wifi-connected-details"
                            visible: !!root.detailsPoint
                            width: editor.width
                            text: root.detailsPoint ? [
                                typeof root.detailsPoint.signal === "number" ? root.services.text("Signal {percent}%", { percent: root.detailsPoint.signal }) : "",
                                root.detailsPoint.security !== "Unknown" ? root.detailsPoint.security : ""
                            ].filter(Boolean).join(" · ") : ""
                            role: "caption"; color: Theme.tokens.textMuted
                        }
                        PentadTextField {
                            id: passwordField
                            objectName: "wifi-password"
                            visible: root.credentialPromptOpen
                            width: editor.width
                            height: root.passwordPage ? Metrics.controlLarge + Metrics.space1 : Metrics.controlMedium + Metrics.space1
                            rightPadding: root.passwordPage ? revealButton.width + Metrics.space2 : Metrics.space3
                            echoMode: root.passwordRevealed ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "•"
                            passwordMaskDelay: 0
                            error: root.passwordError !== ""
                            Accessible.description: root.passwordError
                            onTextEdited: root.passwordError = ""
                            readOnly: !!root.pendingRequestId || root.queuedConnect
                            inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                            placeholderText: root.services.text("Password")
                            accessibleName: root.services.text("Wi-Fi password") + (root.joinPoint ? ": " + root.joinPoint.name
                                + (root.joinDisambiguation ? " · " + root.joinDisambiguation : "") : "")
                            background: ContinuousSurface {
                                extent: Metrics.radiusSmall
                                fill: passwordField.activeFocus
                                    ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.10))
                                    : passwordField.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover)
                                    : Theme.tokens.surfaceOverlay
                            }
                            onAccepted: root.submitPassword()
                            KeyNavigation.tab: revealButton.visible && revealButton.enabled ? revealButton : cancelButton
                            PentadButton {
                                id: revealButton
                                objectName: "wifi-reveal-password"
                                visible: root.passwordPage
                                width: Metrics.controlMedium
                                controlHeight: Metrics.controlMedium
                                anchors.right: parent.right
                                anchors.rightMargin: Metrics.space1
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "quiet"
                                iconSource: root.passwordRevealed
                                    ? Qt.resolvedUrl("../../assets/icons/material/network/visibility-off-symbolic.svg")
                                    : Qt.resolvedUrl("../../assets/icons/material/network/visibility-symbolic.svg")
                                accessibleName: root.passwordRevealed ? root.services.text("Hide password") : root.services.text("Show password")
                                requestedEnabled: !passwordField.readOnly
                                onClicked: root.passwordRevealed = !root.passwordRevealed
                                KeyNavigation.backtab: passwordField
                                KeyNavigation.tab: cancelButton
                                PentadHint { text: revealButton.accessibleName; shown: revealButton.hovered }
                            }
                        }
                        PentadText {
                            objectName: "wifi-action-error"
                            visible: root.passwordError !== "" || root.error !== ""
                            width: editor.width; text: root.passwordError || root.error; role: "caption"; color: Theme.tokens.error
                        }
                        Flow {
                            visible: root.recoveryOpen
                            width: editor.width
                            spacing: Metrics.space1
                            InlineAction {
                                id: retryButton
                                objectName: "wifi-retry"
                                text: root.services.text("Retry")
                                variant: "primary"
                                pending: root.pendingKind === "connect" || root.queuedConnect
                                requestedEnabled: root.writable && !root.busy
                                onClicked: root.startJoin()
                            }
                            InlineAction {
                                objectName: "wifi-recovery-scan"
                                text: root.services.text("Rescan")
                                requestedEnabled: root.scanAvailable && !root.busy
                                onClicked: root.toggleScan()
                            }
                            InlineAction {
                                objectName: "wifi-retry-password"
                                visible: !!root.joinPoint?.canUsePsk
                                variant: "quiet"
                                text: root.services.text("Enter password")
                                requestedEnabled: root.writable && !root.busy
                                onClicked: { root.error = ""; root.openPassword(); }
                            }
                            InlineAction {
                                id: recoveryCancel
                                objectName: "wifi-recovery-cancel"
                                variant: "quiet"
                                width: controlHeight
                                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/close-symbolic.svg")
                                accessibleName: root.services.text("Cancel")
                                requestedEnabled: root.canLeaveForm
                                onClicked: root.cancelForm()
                                PentadHint { text: recoveryCancel.accessibleName; shown: recoveryCancel.hovered || recoveryCancel.visualFocus }
                            }
                        }
                        Row {
                            id: actions
                            objectName: "wifi-action-buttons"
                            visible: !root.recoveryOpen && root.detailsKey === ""
                            x: editor.width - width
                            spacing: Metrics.space2
                            InlineAction {
                                id: cancelButton
                                objectName: "wifi-cancel"
                                width: Math.min(implicitWidth, Math.max(0, (editor.width - actions.spacing) / 2))
                                variant: "quiet"
                                ink: Theme.tokens.textMuted
                                text: root.services.text("Cancel")
                                requestedEnabled: root.canLeaveForm
                                onClicked: root.cancelForm()
                                KeyNavigation.backtab: revealButton.visible && revealButton.enabled ? revealButton
                                    : passwordField.visible ? passwordField : null
                                KeyNavigation.tab: confirmButton
                            }
                            InlineAction {
                                id: confirmButton
                                objectName: "wifi-submit"
                                // Keep the label's width when the pending ring replaces the text.
                                width: Math.min(actionLabel.advanceWidth + 24, Math.max(0, (editor.width - actions.spacing) / 2))
                                text: root.forgetPoint ? root.services.text("Forget") : root.services.text("Connect")
                                variant: root.forgetPoint ? "danger" : "primary"
                                pending: root.pendingKind === "connect" || root.queuedConnect || !!root.forgetRequestId
                                pendingInk: primary ? Theme.tokens.onAccent : Theme.tokens.error
                                requestedEnabled: root.writable && !root.busy && (!!root.forgetPoint || passwordField.text !== "")
                                onClicked: { if (root.forgetPoint) root.confirmForget(); else root.submitPassword(); }
                                KeyNavigation.backtab: cancelButton
                                TextMetrics {
                                    id: actionLabel
                                    text: confirmButton.text
                                    font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textBody
                                    font.weight: confirmButton.primary ? Font.Medium : Font.Normal
                                }
                            }
                        }
                    }
                }
            }

            PentadText {
                id: emptyAccessPoints
                objectName: "networkEmptyAccessPoints"
                visible: !root.passwordPage && !!root.value && root.shownAccessPoints.length === 0
                width: parent.width
                text: !root.wifiPresent ? root.services.text("No Wi-Fi adapter")
                    : root.value && !root.value.wifiHardwareEnabled ? root.services.text("Wi-Fi is turned off by a hardware switch")
                    : root.value && root.value.wifiEnabled === null ? root.services.text("Wi-Fi state unavailable")
                    : root.value && root.value.wifiEnabled === false ? root.services.text("Wi-Fi is off")
                    : root.scanning || firstScan.running ? root.services.text("Scanning for networks…") : root.services.text("No networks found")
                color: Theme.tokens.textMuted; role: "caption"
            }
            PentadText {
                visible: !root.passwordPage && ((root.error !== "" && !form.visible) || root.scanError !== "")
                width: parent.width
                text: root.error && !form.visible ? root.error : root.scanError
                color: Theme.tokens.error; role: "caption"
            }

            Column {
                visible: root.instrument && !root.passwordPage
                width: content.width
                spacing: Metrics.space1
                topPadding: Metrics.space2
                Repeater {
                    model: root.ethernet
                    delegate: Item {
                        id: wiredLine
                        required property var modelData
                        readonly property string name: root.services.text("Ethernet")
                            + (root.ethernet.length > 1 ? " · " + modelData.id : "")
                        readonly property string fact: modelData.nativeOnly
                            ? (modelData.carrier === false ? root.services.text("Cable unplugged")
                                : modelData.connected ? root.services.text("Connected · IP status unknown")
                                : modelData.carrier === true ? root.services.text("Cable connected") : root.services.text("Not connected"))
                            : Net.ethernetLinkLabel(modelData, root.services.text)
                        objectName: "wifi-page-ethernet"
                        width: content.width; height: Math.max(40, wiredInfo.implicitHeight + Metrics.space1)
                        Accessible.role: Accessible.StaticText
                        Accessible.name: name + ": " + fact
                        PentadIcon {
                            objectName: "network-wired-glyph"
                            x: Metrics.networkListGlyphX - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            source: Qt.resolvedUrl("../../assets/icons/material/network/lan-symbolic.svg")
                            pixelSize: Metrics.exposedIcon; color: Theme.tokens.textMuted
                        }
                        Column {
                            id: wiredInfo
                            x: Metrics.networkListLabelX
                            width: Math.max(0, parent.width - x - Metrics.networkListInset)
                            anchors.verticalCenter: parent.verticalCenter
                            PentadText {
                                objectName: "network-wired-label"
                                width: parent.width; text: wiredLine.name; solid: true; elide: Text.ElideRight
                            }
                            PentadText { width: parent.width; text: wiredLine.fact; role: "caption"; color: Theme.tokens.textMuted }
                        }
                    }
                }

                NetworkMoreRow {
                    objectName: "network-open-vpn"
                    width: content.width; implicitHeight: 40
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/network/vpn-lock-symbolic.svg")
                    text: "VPN"
                    fact: Instrument.vpnSummary(root.services.privateNetworks ? root.services.privateNetworks.status : null,
                        root.services.quickSettings && root.services.quickSettings.state.kind === "ready"
                            ? root.services.quickSettings.state.value.vpns : [], root.services.text)
                    onClicked: root.pageRequested("vpn")
                }
                NetworkMoreRow {
                    objectName: "network-open-details"
                    width: content.width; implicitHeight: 40
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/network/lan-symbolic.svg")
                    text: root.services.text("Network details")
                    onClicked: root.pageRequested("network-details")
                }
            }
            PentadText {
                visible: !root.instrument && !!root.value
                    && (root.value.connectivity === "portal" || root.value.connectivity === "limited")
                text: root.value && root.value.connectivity === "portal"
                    ? root.services.text("Sign in to the network") : root.services.text("Connected · limited internet")
                color: Theme.tokens.textMuted; role: "caption"
            }
        }
    }
}
