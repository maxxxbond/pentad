import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.services
import qs.shell

ShellRoot {
    id: root
    property Services services: Services { preview: true; safeMode: true }
    property int reservedTopHeight: 40
    property var checks: []
    property var closingInputRows: []
    property var preparedRightContent: null
    property var preparedActivityContent: null
    property Item testedFloatingSurface: null
    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = findNamed(child, name);
            if (found) return found;
        }
        return null;
    }
    property TestEvent pointer: TestEvent {}
    property PopupManager managerProbe: PopupManager {}
    property QtObject childProbe: QtObject {
        property int closedCount: 0
        function close() { closedCount++; root.managerProbe.unregisterChild(this); }
    }
    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || '' });
    }
    function captureDrawer(side, afterCapture) {
        const path = Quickshell.env('PENTAD_ARTIFACT_PATH');
        if (!path) { if (afterCapture) afterCapture(); return; }
        bar.popup.focusItem.grabToImage(function(result) {
            root.check(side + '-drawer-capture', result.saveToFile(path + '.' + side + '.png'));
            if (afterCapture) afterCapture();
        });
    }
    PanelWindow {
        screen: Quickshell.screens[0]
        anchors { top: true; left: true; right: true }
        implicitHeight: root.reservedTopHeight
        exclusiveZone: root.reservedTopHeight
        color: 'transparent'
        WlrLayershell.namespace: 'pentad-test-reserved-topbar'
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    }
    BarWindow {
        id: bar
        services: root.services
        screen: Quickshell.screens[0]
        Component.onCompleted: {
            exclusionMode = ExclusionMode.Normal;
            exclusiveZone = services.config.documents.layout.barHeight;
        }
    }
    Timer {
        interval: 360; running: true; repeat: true
        property int step: -1
        property int activityStep: 0
        property int originalActivityHeight: 0
        // A step that checks a surface at rest waits for its spring to settle first (about 350 ms on
        // a steady frame clock, longer on a loaded one), polling instead of trusting a fixed delay.
        property var settle: null
        property int settlePolls: 0
        property bool closingStarted: false
        property int stepInterval: 360
        function settleBeforeNextStep(condition) {
            settle = condition;
            settlePolls = 0;
            stepInterval = interval;
        }
        onTriggered: {
            if (settle) {
                if (!settle() && ++settlePolls < 50) { interval = 40; return; }
                settle = null;
                interval = stepInterval;
            }
            step++;
            if (step === 0) {
                root.check('right-bar-hover-dispatched', root.pointer.mouseMove(bar.barFace,
                    bar.barFace.width - 2, bar.barFace.height / 2, 0, Qt.NoButton, Qt.NoModifier));
            } else if (step === 1) {
                root.check('startup-builds-only-the-hovered-menu', bar.leftPopup.leftContentStatus === Loader.Null
                    && bar.activityPopup.activityContentStatus === Loader.Null && !bar.leftPopup.leftPrepared
                    && !bar.activityPopup.activityPrepared && !bar.popup.open);
                root.check('hover-prepares-right-menu-without-opening', bar.rightPopup.rightPrepared
                    && !!bar.rightPopup.rightContent && bar.rightPopup.rightContentStatus === Loader.Ready
                    && !bar.popup.open && root.services.popups.surface === '');
                root.preparedRightContent = bar.rightPopup.rightContent;
                root.check('center-bar-hover-dispatched', root.pointer.mouseMove(bar.barFace,
                    bar.barFace.width / 2, bar.barFace.height / 2, 0, Qt.NoButton, Qt.NoModifier));
                root.check('center-hover-starts-preparing-activity-menu', bar.activityPopup.activityPrepared
                    && !bar.leftPopup.leftPrepared && !bar.activityPopup.open);
                root.managerProbe.open("right", "fixture");
                root.managerProbe.registerChild(root.childProbe);
                root.managerProbe.dismissTop();
                root.check("escape-closes-child-before-parent", root.childProbe.closedCount === 1
                    && root.managerProbe.childSurface === null && root.managerProbe.surface === "right");
                root.managerProbe.dismissTop();
                root.check("second-escape-closes-parent", root.managerProbe.surface === "");
                root.managerProbe.open("right", "fixture");
                root.managerProbe.registerChild(root.childProbe);
                root.managerProbe.open("left", "fixture");
                root.check("opening-another-menu-keeps-child-and-parent", root.childProbe.closedCount === 1
                    && root.managerProbe.childSurface === root.childProbe
                    && root.managerProbe.isOpen("right", "fixture")
                    && root.managerProbe.isOpen("left", "fixture"));
                root.managerProbe.close();
                root.checks.push({ name: 'activity-facade-forwards-artwork-service', passed:
                    !!bar.activityController && bar.activityController.serviceFacade.artwork === root.services.artwork });
                const activityController = bar.activityController;
                const missingIslandServices = ['gameHub', 'gamepad', 'calendars', 'instantReplay', 'notifications', 'wallpaper']
                    .filter(name => !activityController || !root.services[name]
                        || activityController.services[name] !== root.services[name]
                        || bar.activityServices[name] !== root.services[name]);
                root.check('activity-facade-forwards-live-island-services',
                    missingIslandServices.length === 0, missingIslandServices.join(', '));
                root.check('right-bar-press-dispatched', root.pointer.mousePress(bar.barFace,
                    bar.barFace.width - 2, bar.barFace.height / 2, Qt.LeftButton, Qt.NoModifier, 0));
                root.check('right-menu-owner-opens-on-press', root.services.popups.surface === 'right');
                settleBeforeNextStep(() => !bar.popup.surfaceMoving);
            }
            else if (step === 2) {
                root.check('center-hover-prepares-activity-menu-without-opening', !!bar.activityPopup.activityContent
                    && bar.activityPopup.activityContentStatus === Loader.Ready && !bar.activityPopup.open
                    && !bar.activityPopup.activityContent.visible);
                root.preparedActivityContent = bar.activityPopup.activityContent;
                root.checks.push({ name: 'right-popup-visible', passed: bar.popup.open && bar.popup.surface === 'right' });
                root.check('press-reuses-prepared-right-menu-before-release', bar.rightPopup.rightContent === root.preparedRightContent
                    && bar.rightPopup.rightContent.visible);
                root.check('right-menu-has-controls-after-startup', !!bar.rightPopup.rightContent
                    && !!bar.rightPopup.rightContent.sessionHeader
                    && !!bar.rightPopup.rightContent.quickSettingsGrid
                    && !!bar.rightPopup.rightContent.audioControls
                    && bar.rightPopup.rightContent.sessionHeader.height > 0
                    && bar.rightPopup.rightContent.quickSettingsGrid.height > 0);
                root.check('right-bar-release-dispatched', root.pointer.mouseRelease(bar.barFace,
                    bar.barFace.width - 2, bar.barFace.height / 2, Qt.LeftButton, Qt.NoModifier, 0));
                root.check('right-bar-release-keeps-menu-open', root.services.popups.surface === 'right');
                const reservedTop = root.reservedTopHeight + bar.services.config.documents.layout.barHeight;
                root.check('drawer-follows-compositor-reserved-bars', bar.popup.exclusionMode === ExclusionMode.Normal
                    && bar.popup.anchors.top && bar.popup.anchors.bottom && bar.popup.margins.top === 0
                    && Math.abs(bar.popup.height + reservedTop - bar.screen.height) <= 1,
                    JSON.stringify({ topReserved: root.reservedTopHeight, pentadBar: bar.services.config.documents.layout.barHeight,
                        drawerHeight: bar.popup.height, expectedTop: reservedTop, screenHeight: bar.screen.height }));
                const drawerX = bar.popup.inputRegion.originX;
                const drawerY = bar.popup.inputRegion.originY;
                root.checks.push({ name: 'popup-input-region-follows-contour', passed: bar.popup.inputRegion.rows.length > 0 && bar.popup.inputRegion.containsPoint(drawerX + 100, drawerY + 70) && !bar.popup.inputRegion.containsPoint(drawerX, drawerY + bar.popup.height - 1) });
                root.checks.push({ name: 'side-drawer-slides-in', passed: bar.popup.slideProgress > 0 });
                root.captureDrawer('right', function() {
                    root.services.popups.open('activity', bar.outputId);
                    interval = 80;
                });
            } else if (step === 3) {
                const menu = bar.popup.activitySurface;
                if (activityStep === 0) {
                    root.check('activity-opens-alongside-right-menu', bar.activityPopup.open
                        && bar.rightPopup.open && bar.activityPopup !== bar.rightPopup
                        && root.services.popups.isOpen('right', bar.outputId));
                    root.check('activity-slides-down-inside-clipped-window', bar.popup.slideProgress > 0
                        && bar.popup.slideProgress < 1 && menu.shown < menu.height && menu.parent.clip);
                    root.check('activity-input-mask-follows-slide', Math.abs(bar.popup.inputRegion.originY
                        - menu.mapToItem(null, 0, 0).y) < 1);
                    interval = 360;
                } else if (activityStep === 1) {
                    root.check('unprepared-left-menu-is-still-unbuilt', bar.leftPopup.leftContentStatus === Loader.Null);
                    root.services.popups.open('left', bar.outputId);
                    root.check('unprepared-left-menu-builds-on-open', bar.leftPopup.leftContentStatus === Loader.Ready
                        && !!bar.leftPopup.leftContent && bar.leftPopup.leftContent.visible);
                    root.check('all-three-menus-open-together',
                        bar.leftPopup.open && bar.rightPopup.open && bar.activityPopup.open);
                    const focusWindows = root.services.popups.focusWindows;
                    root.check('shared-focus-group-includes-all-menus-and-bar',
                        [bar, bar.leftPopup, bar.rightPopup].every(
                            function(window) { return focusWindows.includes(window); }));
                    root.services.popups.toggle('left', bar.outputId);
                    root.check('toggling-left-retains-right-and-activity',
                        !root.services.popups.isOpen('left', bar.outputId)
                        && root.services.popups.isOpen('right', bar.outputId)
                        && root.services.popups.isOpen('activity', bar.outputId));
                    // The notch is not a window of its own: the bar's window draws it and grows down for it.
                    root.check('activity-lives-in-the-bar-window', bar.popup.hostWindow === bar
                        && bar.height >= bar.barFace.height + bar.popup.height);
                    root.check('activity-does-not-reserve-desktop-space', bar.exclusiveZone === bar.services.config.documents.layout.barHeight);
                    originalActivityHeight = bar.popup.height;
                    root.services.popups.closeSurface('right', bar.outputId);
                    root.check('activity-open-reuses-prepared-content', bar.popup.activityContent === root.preparedActivityContent);
                    // The surface is as wide as the panel's cells plus its shoulders and padding.
                    root.check('activity-width-follows-the-panel', bar.popup.width === bar.popup.activityContent.implicitWidth
                        + 2 * (Metrics.attachedShoulder + Metrics.activityPadding) + 2 * bar.popup.shadowRoom);
                    bar.popup.activityContent.message = 'Fixture message';
                } else if (activityStep === 2) {
                    root.check('activity-content-resizes-without-reserving-desktop-space', bar.popup.height !== originalActivityHeight
                        && bar.exclusiveZone === bar.services.config.documents.layout.barHeight);
                    root.services.popups.close();
                    interval = 80;
                } else if (activityStep === 3) {
                    root.check('activity-keeps-content-without-reserving-space-during-exit', bar.popup.open
                        && !!bar.popup.activityContent && menu.y < 0 && bar.popup.slideProgress > 0
                        && bar.popup.slideProgress < 1 && bar.exclusiveZone === bar.services.config.documents.layout.barHeight);
                    root.services.popups.open('activity', bar.outputId);
                    interval = 360;
                    settleBeforeNextStep(() => !bar.popup.surfaceMoving);
                } else if (activityStep === 4) {
                    root.check('activity-reopen-cancels-exit', bar.popup.open && menu.y === 0 && bar.popup.slideProgress === 1);
                    root.services.popups.close();
                } else if (activityStep === 5) {
                    root.check('activity-exit-hides-without-changing-desktop-space', !bar.popup.open
                        && bar.exclusiveZone === bar.services.config.documents.layout.barHeight);
                    root.check('closed-activity-retains-hidden-prepared-content', bar.popup.activityContent === root.preparedActivityContent
                        && !bar.popup.activityContent.visible);
                    root.services.popups.open('activity', bar.outputId);
                } else {
                    root.check('activity-reopen-reuses-the-panel', bar.popup.activityContent === root.preparedActivityContent
                        && bar.popup.activityContent.visible);
                    bar.popup.open = false;
                }
                if (activityStep++ < 6) step--;
            } else if (step === 4) {
                root.checks.push({ name: 'native-dismissal-clears-owner', passed: root.services.popups.surface === '' });
                root.services.popups.open('left', bar.outputId);
            } else if (step === 5) {
                root.checks.push({ name: 'reopen-after-dismissal', passed: bar.popup.open && bar.popup.surface === 'left' });
                root.check('side-drawer-has-visible-focus-owner', bar.popup.focusItem.visible && bar.popup.focusItem.activeFocus);
                root.captureDrawer('left', function() {
                    root.check('escape-event-dispatched', root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0));
                });
                interval = 80;
            } else if (step === 6) {
                root.check('escape-closes-drawer-owner', root.services.popups.surface === '');
                root.check('closing-keeps-content-until-animation-finishes', bar.popup.open && !!bar.popup.shownComponent && bar.popup.slideProgress > 0 && bar.popup.slideProgress < 1);
                root.services.popups.open('left', bar.outputId);
                interval = 360;
                settleBeforeNextStep(() => !bar.popup.surfaceMoving);
            } else if (step === 7) {
                if (!closingStarted) {
                    root.check('rapid-reopen-cancels-pending-close', bar.popup.open && bar.popup.shownSurface === 'left' && bar.popup.slideProgress === 1);
                    root.services.popups.close();
                    // The settled outline is traced; once the close sets the surface moving its mask
                    // turns into the box, and from then on the same rows only move with it.
                    closingStarted = true;
                    interval = 20;
                    step--;
                } else {
                    root.closingInputRows = bar.popup.inputRegion.rows.slice();
                    interval = 60;
                }
            } else if (step === 8) {
                root.check('left-popup-anchor-stays-onscreen-during-slide', bar.popup.anchors.left && !bar.popup.anchors.right && bar.popup.attachedSurface.x < 0);
                const localX = bar.popup.attachedSurface.mapToItem(null, 0, 0).x;
                root.check('input-mask-tracks-moving-content', Math.abs(bar.popup.inputRegion.originX - localX) < 1);
                root.check('moving-input-mask-reuses-regions-during-animation', bar.popup.slideProgress > 0 && bar.popup.slideProgress < 1 && root.closingInputRows.length > 0 && bar.popup.inputRegion.rows.length === root.closingInputRows.length && bar.popup.inputRegion.rows.every(function(row, index) { return row === root.closingInputRows[index]; }));
                interval = 360;
            } else if (step === 9) {
                root.check('animated-close-hides-surface', !bar.popup.open && !bar.popup.shownComponent);
                root.check('closed-menu-retains-prepared-content', bar.rightPopup.rightContent === root.preparedRightContent
                    && !bar.rightPopup.rightContent.visible);
                root.services.popups.open('right', bar.outputId);
                interval = 80;
            } else if (step === 10) {
                root.check('right-menu-reopen-reuses-content', bar.rightPopup.rightContent === root.preparedRightContent);
                root.check('right-popup-anchor-stays-onscreen-during-slide', bar.popup.anchors.right && !bar.popup.anchors.left && bar.popup.attachedSurface.x > 0);
                root.services.popups.disposeOutput(bar.outputId);
                interval = 360;
            } else if (step === 11) {
                root.checks.push({ name: 'output-disposal-closes-popup', passed: !bar.popup.open && !root.services.popups.surface });
                root.checks.push({ name: 'no-preview-media-consumers', passed: root.services.media.positionConsumers.length === 0 && root.services.lyrics.consumers.length === 0 && root.services.visualizer.consumers.length === 0 });
                Theme.resolve(Object.assign({}, Theme.config, { reducedMotion: true }));
                root.services.popups.open('left', bar.outputId);
            } else if (step === 12) {
                root.check('reduced-motion-opens-without-travel', bar.popup.open && bar.popup.slideProgress === 1 && bar.popup.attachedSurface.x === 0, JSON.stringify({ visible: bar.popup.open, progress: bar.popup.slideProgress, x: bar.popup.attachedSurface.x, reduced: Theme.tokens.reducedMotion }));
                root.services.popups.close();
            } else if (step === 13) {
                root.check('reduced-motion-closes-without-travel', !bar.popup.open);
                root.services.popups.open('activity', bar.outputId);
            } else if (step === 14) {
                root.check('reduced-motion-activity-opens-without-travel', bar.popup.open
                    && bar.popup.slideProgress === 1 && bar.popup.activitySurface.y === 0);
                root.services.popups.close();
            } else if (step === 15) {
                root.check('reduced-motion-activity-closes-without-reserving-space', !bar.popup.open
                    && bar.exclusiveZone === bar.services.config.documents.layout.barHeight);
                Theme.resolve(Object.assign({}, Theme.config, { reducedMotion: false }));
                const trigger = root.findNamed(bar.barFace, 'island-menu-trigger');
                root.check('island-trigger-opens-from-the-bar', !!trigger && root.pointer.mouseClick(trigger,
                    trigger.width / 2, trigger.height / 2, Qt.RightButton, Qt.NoModifier, 0));
                settleBeforeNextStep(() => !bar.activityPopup.surfaceMoving);
            } else if (step === 16) {
                const stats = root.findNamed(bar.barFace, 'telemetry-widget');
                const capsule = stats?.capsuleItem;
                root.check('bar-telemetry-replaces-the-open-island-on-click', bar.activityPopup.open && !!capsule
                    && root.pointer.mouseClick(capsule, capsule.width / 2, capsule.height / 2, Qt.LeftButton, Qt.NoModifier, 0)
                    && stats.detailsOpen && !bar.activityPopup.open && !root.services.popups.isOpen('activity', bar.outputId));
                root.check('replaced-island-releases-the-input-mask', !bar.outsideExempt.length
                    && !bar.mask.regions.includes(bar.activityPopup.inputRegion));
            } else if (step === 17) {
                const trigger = root.findNamed(bar.barFace, 'island-menu-trigger');
                const stats = root.findNamed(bar.barFace, 'telemetry-widget');
                root.check('bar-island-replaces-telemetry-on-click', !!trigger && !!stats && stats.detailsOpen
                    && root.pointer.mouseClick(trigger, trigger.width / 2, trigger.height / 2, Qt.RightButton, Qt.NoModifier, 0)
                    && !stats.detailsOpen && bar.activityPopup.open);
                settleBeforeNextStep(() => !bar.activityPopup.surfaceMoving);
            } else if (step === 18) {
                root.check('replacement-island-owns-keyboard-focus', bar.activityPopup.focusItem.activeFocus);
                // Only change this fixture's in-memory document; never touch a real user's layout.
                const cfg = root.services.config;
                cfg.documents = Object.assign({}, cfg.documents, {
                    layout: Object.assign({}, cfg.documents.layout, {barTransparent: true})
                });
            } else if (step === 19) {
                const chrome = bar.activityPopup.activityContent.floatingSurface;
                root.testedFloatingSurface = chrome;
                const plate = bar.barFace.islandPlate;
                root.check('transparent-island-takes-input-on-its-painted-contour', !!chrome
                    && bar.activityPopup.inputRegion.surface === chrome && bar.outsideExempt[0] === chrome);
                root.check('island-chrome-starts-at-the-actual-plate', !!chrome && chrome.frame.outer !== ''
                    && Math.abs(chrome.mapToItem(null, 0, 0).y - plate.mapToItem(null, 0, 0).y) < 0.1);
                bar.keyboardActive = true;
            } else if (step === 20) {
                root.check('temporary-keyboard-strip-uses-the-attached-outline', !bar.activityPopup.activityContent.floatingSurface
                    && bar.activityPopup.activitySurface !== root.testedFloatingSurface && !bar.barFace.capsuleMode);
                bar.keyboardActive = false;
                bar.activityServices.activity.karaoke = true;
            } else if (step === 21) {
                root.check('karaoke-strip-also-uses-the-attached-outline', !bar.activityPopup.activityContent.floatingSurface
                    && bar.activityPopup.activitySurface !== root.testedFloatingSurface && !bar.barFace.capsuleMode);
                bar.activityServices.activity.karaoke = false;
            } else if (step === 22) {
                root.check('removing-the-strip-restores-the-same-contour-owner', bar.barFace.capsuleMode
                    && bar.activityPopup.activitySurface === root.testedFloatingSurface);
                root.services.popups.close();
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(function(check) { return check.passed }) ? 'pass' : 'fail', checks: root.checks }));
                stop();
                Qt.quit();
            }
        }
    }
}
