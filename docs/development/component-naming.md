# Component naming and compatibility

This inventory starts from the 89 shared QML types present at v0.6.0, with additive names classified as they are introduced. It is not a new layout, a restriction on existing QML imports or a claim that all types have the same appearance. The machine-readable [component inventory](component-inventory.json) is checked against the actual directory. New types must be classified deliberately.

## Three layers

- **Internal primitives** implement paint, focus, layout, animation and geometry. Examples: `ContinuousSurface`, `PentadButtonFace`, `PentadFieldSurface`, `PentadSpring`, `PentadSegment`. Anatomy suffixes (`Face`, `Surface`, `Indicator`, `FocusRing`) and motion terms belong here. Existing names remain importable; the label is not an enforcement mechanism.
- **Semantic controls** express what a person can do or read: `PentadButton`, `PentadSwitch`, `PentadSelectionChip`, `PentadTextField`, `PentadListRow`, `PentadSlider`. Use PascalCase and the `Pentad` prefix for newly shared controls. A visual material, color, shape or motion is not a new control type. Explicit properties express variants, density, size, selected, pending, disabled and other states. Keep the existing `PentadButton` `primary`, `secondary` (default), `quiet`, `danger` variants; no rename or different button semantics.
- **Compositions** combine controls for a particular feature or host function; e.g. `PentadControl`, `PentadWidgetFace`, `QuickLookPopup`, `StudioCard`. Feature-local wrappers such as `WifiNetworkRow`, `ScreenshotToolbar`, `GameHubActionButton` (example name, not a present type) own domain behavior and compose shared primitives; do not make a new global control merely because another feature has the same apparent geometry.

## First additive migration

| Canonical new name | Existing implementation / compatibility name | Scope |
|---|---|---|
| `PentadSwitch` | `PentadToggle` | Actual Qt Quick Controls Switch, confirmed checked state, pending/error/disabled, existing cursor and animation. |
| `PentadSelectionChip` | `PentadChip` | Host-owned checked/removable state, optional count, `toggled()` signal. Not a generic button and not a status badge. |

Both aliases inherit the implementation without overrides. Existing implementations remain authoritative. Two low-risk internal Settings caller sites migrate (boolean chips and multi-select choices). Calendar All day retains the compatible legacy switch because the shared Calendar view is pinned to its upstream owner; migrate it there in a coordinated owner update. Other call sites and external widget examples remain compatible. QML names remain source-compatible, not a binary ABI promise. Do not copy component bodies, change type identity comparisons, or remove old types.

`PentadSmoothTabs` and `PentadSegmented` share geometry but differ in selection, keyboard policy and animation; do not alias one to another. Navigation consolidation is separate. `PentadFilterChip` is the separately reviewed fill-only content/category control; it is not an alias of the legacy selection/removal chip. `PentadIconButton` and `PentadStatusBadge` would require reviewed role-specific contracts, not blind aliases. `PentadHint` and `PentadToolTip` differ in hosting/lifecycle. `PentadSpringDropdown` and `PentadComboBox` differ in interaction/motion; do not conflate. `PentadControl` is a heterogeneous capability-driven composition, not the universal base class of every button.

The later icon-action SDK adds one semantic icon-only action (not separate visual types), a passive count badge, and an action-group composition. Choose quiet, circle, or grouped as a presentation property, not a renaming of a command. See the [control contract](controls.md#icon-only-actions).

## Compatibility and migration policy

1. Keep all existing v1 types, members, defaults, signals, import names, manifest/service contracts and extension examples. Naming changes are additive. No Widget API version bump is required solely for these aliases.
2. New names are available only in the first shell release containing them. Widget API v1 alone cannot guarantee that an older host resolves a new QML type. Until the host version is guaranteed, external widgets should continue to use existing names. Do not add a dependency on new names to catalog widgets indiscriminately. `requires` describes programs; it is not a shell-version gate.
3. Prefer new names in new **internal** code after native verification. Keep legacy definitions and support them; do not emit runtime deprecation spam. A future documented deprecation/removal must include a migration guide, a published API/version compatibility window and actual old-widget tests. No removal in this phase or solely on the basis of a usage count.
4. A semantic change is a different project from a name change. Compare operations, properties/signals, focus, keyboard, accessibility, layout/motion, reduced motion, RTL and lifecycle before consolidating implementations. The owner chooses visual variants. Do not merge parallel control proposals automatically.
5. The static inventory/alias test is a review ratchet. Native validation: `node scripts/test-quickshell.mjs --scenario component-naming --report /tmp/pentad-component-naming.json` in an authorized test session (or the existing isolated headless runner), then `settings-primitives`, `settings-field`, `organizer` and `design-system`. Confirm the actual alias loads and old/new state, pointer and signal behavior match. The source checks do not replace this runtime gate.
