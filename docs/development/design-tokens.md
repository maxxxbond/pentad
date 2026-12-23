# Design tokens

Every colour, gap, radius, text size and duration in the shell comes from one of three singletons in `quickshell/theme/`: `Theme.tokens` (colour), `Metrics` (space, shape, type) and `Motion` (time, curves). A view never writes such a value out. `tests/quickshell/ui-contract.test.mjs` counts the literals that remain per file and fails when a file gains one.

## Colour

1. **A palette is twelve base roles.** `surface`, `surfaceRaised`, `surfaceOverlay` (three tonal levels), `text`, `textMuted`, `outline`, `bubble`, `onBubble`, `accent`, `success`, `warning`, `error`. They live in one table per appearance, `palettes` in `logic/theme.mjs`. Nothing else in the shell holds a palette colour.
2. **Every other colour is derived from the base roles** in `derivedRoles()`, so a palette from another source (a wallpaper, a preset) replaces the table and nothing else.
3. **Four inks.** `text` for titles and values; `textStrong` (80 % of `text`) for icons and the labels of things that are pressed; `textMuted` for secondary text; `textFaint` for inactive lines, placeholders and disabled labels. `textFaint` is the weakest strength of `text` that still has Lc 30 on every tonal level, so it is computed per palette (45 % dark, 35 % light: light text on dark needs more).
4. **Seven fill layers.** A fill that is not a tonal level is `text` at one of these strengths, laid over whatever is behind it: `layerWash` 3 %, `layerHover` 6 %, `layerWell` 8 %, `layerSelected` 10 %, `layerPressed` 12 %, `layerTrack` 16 %, `layerHandle` 24 %. `Metrics.stateHover`, `statePressed`, `stateSelected`, `stateWell` and `trackRest` are the same strengths as numbers, for a state layer that is added to a resting fill (`Metrics.stateHover + …`) or tinted onto an opaque one (`Qt.tint(fill, Theme.tokens.layerHover)`).
5. **Hover is one strength.** A control that is transparent at rest shows `layerHover` under the pointer and `layerPressed` when held. A control with a resting fill adds the same two layers to it.
6. **Colours over screen content do not follow the appearance.** `scrim` dims the desktop behind a modal window; `glass`, `onGlass` and `glassEdge` draw the screenshot tools and the magnifier, which sit on arbitrary pixels; `shadow` is the shadow colour.
7. **An ink on a colour that is not a role** (a swatch, a user colour) is `Theme.inkOn(fill)`: of `text` and `surface`, the one with more contrast. `onAccent` is chosen the same way, so a mid-tone accent such as the default sage carries the light ink.
8. **Contrast is measured with APCA** (`lightnessContrast()` in `logic/theme.mjs`, a lightness contrast Lc of about 0 to 106), not with a luminance ratio. A palette has to pass `contrastProblems()` on all three tonal levels:

   | Level | Lc | What must reach it |
   | --- | --- | --- |
   | `body` | 75 | `text`; `onBubble` on `bubble` |
   | `content` | 60 | `textStrong` |
   | `secondary` | 45 | `textMuted`, `success`, `warning`, `error`; `onAccent` on `accent` |
   | `faint` | 30 | `textFaint`, `accent` |

   Both built-in palettes are tested against it. On the light theme an accent is darkened, keeping its hue, until it has Lc 45 on `surfaceOverlay`. On the dark theme an accent too dark to mark a state is raised in lightness (`raisedOn()`) until it has Lc 30 on all three tonal levels, so the focus ring and the selected marks drawn with it stay visible whatever colour is chosen.

9. **A palette can be grown from the wallpaper.** With `palette: "wallpaper"` in the theme document (Settings > Wallpaper & appearance > Interface color), `seededPalette()` grows the base roles from the accent, and the wallpaper service keeps the accent on the image's main colour. With `palette: "own"` it grows them from the user's own colour the same way, unless that is the Pentad sage. Each neutral keeps the OKLab lightness of its built-in counterpart and takes the seed's hue, with a chroma scaled by how colourful the seed is (a grey seed gives grey neutrals, a vivid one at most 2.2 times the built-in tint). Status colours lean at most 8° toward the seed. Because equal OKLab lightness is not equal APCA contrast across hues, `textMuted`, the status colours and (on dark) the accent are then moved away from the surfaces until they reach their level again. `resolveTheme()` applies the grown palette only when it passes `contrastProblems()`, and otherwise falls back to the built-in one; a test sweeps the hue wheel to keep that fallback unused. Login restores the saved accent (including a non-dominant wallpaper swatch); discovering or sampling the shipped wallpaper during startup must not overwrite it. Enabling wallpaper colours or changing the wallpaper afterwards still selects the new image’s main colour. The default is `"own"` with the Pentad sage, the built-in palette; older documents with `"pentad"` read as `"own"`.

Accent, status and artwork colours may still be weakened in place (`Qt.alpha(Theme.tokens.error, 0.7)`); the foreground may not, because the inks and layers cover it. Two components keep a palette of their own, sculpted from the base roles: `PentadKeycap` and the cheatsheet keyboard. Annotation inks in the screenshot editor are the user's content, not interface colours.

## Space, shape and type

- **Spacing** is `Metrics.space1`–`space6`: 4, 8, 12, 16, 24, 32.
- **Radii**: `radiusTag` 4, `radiusSmall` 6, `radiusMedium` 8, `radiusCard` 14, `radiusLarge` 16, `radiusPill` for capsules, plus the named surfaces (`radiusPopover`, `radiusRow`, `radiusBlock`, `attachedRadius`). Nested and neighbouring corners are concentric; see [Concentric corners](#concentric-corners).
- **Text** is `textCaption` 12, `textBody` 14, `textSection` 16, `textTitle` 20. An icon's `pixelSize` is an icon size (`panelIcon`, `statusIcon`, …), not a text role.
- **A value between two steps goes to the larger one** (2 and 3 → 4, 6 → 8, 10 → 12, 14 → 16, 20 → 24), so a snap never takes air away. Secondary text (a monitor name, a page range, a hover time) is `textCaption`; a heading is `textTitle`. A circle or capsule takes `height / 2`, not a number.
- **Unavailable is one strength.** A control that cannot be used fades to `Metrics.stateDisabled`, which is the strength of `textFaint` (45 % dark, 35 % light), and a label that is drawn apart from its fill takes `textFaint`. A control that is only busy keeps its strength.
- **The keyboard focus ring** drawn as a border is `Metrics.focusRing` (2 px) wide on every control. A `ContinuousSurface` (fields, cards, rows) draws a 1 px edge by default; where that edge is the focus mark it passes `edgeWidth: Metrics.focusRing`, so the ring is the same width there.
- **What keeps its own numbers:** drawings inside a small element (equaliser bars, signal bars, grip dots, calendar dots), 1–2 px insets that keep a fill inside its stroke, icon sizes, display text (the lock clock, the timer, emoji), and the bar's compact island, whose two lines are fitted to the bar's height.


### Concentric corners

A corner is drawn around what it bends around: its centre is the centre of the corner (or circle) it wraps, so two corners next to each other share **one centre** and the band between them keeps one width all the way round. Check the centres, not the numbers.

1. **Nested: outer = inner + inset.** A shape in the corner of a container shares the centre of the container's corner. Work from the inside out: the inner shape's radius is fixed by what it is (a circle or capsule is `height / 2`, a field its own token), and the container's radius is that plus the inset. Example: a 32 px icon disc 12 px from a tile's edges gives the tile a radius of 16 + 12 = 28.
2. **When the container's radius is a fixed token,** the inner radius is outer − inset. If that comes out at 0 or less, the inset is larger than the corner: the inner shape keeps its own token, and nothing claims to be concentric there.
3. **Equal insets at a corner.** A shared centre needs the same inset on both sides of the corner. If the top and side insets differ, the corner cannot be concentric; make them equal before choosing radii.
4. **Concave joins: radius = neighbour's radius + gap.** Where a surface flows out of one element into another (a tile opening into a panel below it, a tab into its sheet), the concave arc beside a neighbouring element shares the centre of that neighbour's convex corner. With 28 px tiles 12 px apart, the join is 28 + 12 = 40, so the 12 px gap does not widen at the corner.
5. **Verify with the geometry overlay** (see [controls](controls.md)): `radius-mismatch` and `unequal-insets` are exactly these rules.

## Motion

- A duration is a `Motion` token; it is 0 under reduced motion, so a view does not test `reducedMotion` to pick one.
- A curve is `Motion.easeStandard`, `easeEnter` or `easeExit`, or one of the expressive curves through `PentadSpatialAnimation` and `PentadEffectsAnimation` ([widgets](widgets.md)).

## Adding a token

Add a role only when a new kind of thing appears, not for a new value. A base role goes into both palettes and into `contrastProblems()`; a derived role goes into `derivedRoles()` with a test in `tests/quickshell/theme.test.mjs`. `Theme.tokens` is visible to external widgets through `qs.theme`, so a role is not renamed or removed without a compatibility note.
