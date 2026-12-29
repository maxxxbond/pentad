# Temporary: lets the Settings pages load on the offscreen platform, which has no layer-shell backend.
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
drop = re.compile(r'^\s*(anchors\s*\{\s*(top|left|right|bottom)[^}]*\}|anchors\.(top|bottom|left|right):\s*(true|false)\s*$|exclusionMode:.*|exclusiveZone:.*|margins\.(top|bottom|left|right):.*|WlrLayershell\.\w+:.*|aboveWindows:.*|focusable:.*)\s*$')
for name in ['components/MenuPointerIntentOverlay.qml', 'components/OutsideGrab.qml', 'components/AttachedPopover.qml',
             'features/system/LevelOverlay.qml', 'features/system/ScanOverlay.qml', 'features/system/RecordOverlay.qml']:
    p = root / name
    lines = p.read_text().split('\n')
    out = [l.replace('PanelWindow {', 'FloatingWindow {') for l in lines if not drop.match(l)]
    p.write_text('\n'.join(out))
    print(name, len(lines) - len(out), 'lines dropped')
