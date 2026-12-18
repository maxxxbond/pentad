import QtQml
import "../logic/steady-size.mjs" as SteadyLogic

// One side of a window that changes size while it is shown: `value` follows `wanted` up and never
// comes back down while `hold` is true (logic/steady-size.mjs says why). Bind the window's
// implicitWidth or implicitHeight to `value`, keep the content against the edge the window is
// anchored by, and leave the spare room out of the input region.
QtObject {
    property real wanted: 0
    // False while nothing of the window is seen: it then takes `wanted` and forgets the room kept.
    property bool hold: true
    property real kept: 0
    readonly property real value: SteadyLogic.keptSize(kept, wanted, hold)
    onWantedChanged: kept = SteadyLogic.keptSize(kept, wanted, hold)
    onHoldChanged: kept = SteadyLogic.keptSize(kept, wanted, hold)
}
