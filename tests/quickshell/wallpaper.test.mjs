import assert from "node:assert/strict";
import test from "node:test";
import {
  animatedTransitions, availableImages, builtinDefault, collapseHome, displayName, expandHome, fileUrlToPath, galleryTargets, isImagePath, parseWallpaper, pickRandom,
  pickTransition, rotateIntervals, rotateSeconds, shaderTransitions, stepWallpaper, transitionOrigin, transitions,
  tintMakesCopy, tints, wallpaperDefaults, wallpaperFor, withWallpaper,
} from "../../quickshell/logic/wallpaper.mjs";
import { accentCandidates, contrastRatio, dotBackground, recolorStops, screenStops, stopsArgument } from "../../quickshell/logic/wallpaper-palette.mjs";
import { parseDocument } from "../../quickshell/logic/config.mjs";

test("an empty wallpaper document resolves to defaults", () => {
  const value = parseWallpaper({});
  assert.deepEqual(value, { ...wallpaperDefaults, outputs: {} });
  assert.equal(parseDocument("wallpaper", "{}").ok, true);
});

test("gallery keeps output identities when two models match or an output disappears", () => {
  const displays = [
    { value: "DP-1", label: "Studio" }, { value: "HDMI-A-1", label: "Studio" }, { value: "DP-2", label: "Projector" },
  ];
  assert.deepEqual(galleryTargets(displays, "DP-1", "All", "Unavailable"), {
    available: true, options: [
      { value: "", label: "All" }, { value: "DP-1", label: "Studio · DP-1" },
      { value: "HDMI-A-1", label: "Studio · HDMI-A-1" }, { value: "DP-2", label: "Projector" },
    ],
  });
  const missing = galleryTargets(displays.slice(1), "DP-1", "All", "Unavailable");
  assert.equal(missing.available, false);
  assert.deepEqual(missing.options.at(-1), { value: "DP-1", label: "Unavailable · DP-1" });
  assert.deepEqual(galleryTargets([], "", "All", "Unavailable"), { available: true, options: [{ value: "", label: "All" }] });
});

test("rejects unsafe or malformed wallpaper fields", () => {
  for (const input of [
    { schemaVersion: 2 },
    { path: "relative/image.jpg" },
    { path: "/tmp/a\nb.jpg" },
    { directory: "" },
    { fill: "tile" },
    { transition: "spin" },
    { accentFromWallpaper: "yes" },
    { tint: "sepia" },
    { rotate: "5m" },
    { outputs: [] },
    { outputs: { "DP 1": "/a.jpg" } },
    { outputs: { "DP-1": "" } },
  ]) assert.throws(() => parseWallpaper(input), Error, JSON.stringify(input));
  assert.equal(parseDocument("wallpaper", JSON.stringify({ fill: "tile" })).ok, false);
});

test("per-screen overrides win until the screen takes the shared image", () => {
  const doc = parseWallpaper({ path: "~/a.jpg", outputs: { "DP-1": "/b.jpg" } });
  assert.equal(wallpaperFor(doc, "DP-1"), "/b.jpg");
  assert.equal(wallpaperFor(doc, "HDMI-A-1"), "~/a.jpg");
  assert.deepEqual(withWallpaper(doc, "/c.jpg", "").outputs, { "DP-1": "/b.jpg" });
  assert.equal(withWallpaper(doc, "/c.jpg", "").path, "/c.jpg");
  const single = withWallpaper(doc, "/c.jpg", "HDMI-A-1");
  assert.deepEqual(single.outputs, { "DP-1": "/b.jpg", "HDMI-A-1": "/c.jpg" });
  assert.equal(single.path, "~/a.jpg");
  // Picking the shared image for a screen drops its override instead of duplicating it.
  assert.deepEqual(withWallpaper(doc, "~/a.jpg", "DP-1").outputs, {});
});

test("home paths round-trip and file urls decode", () => {
  assert.equal(expandHome("~/Pictures/x.png", "/home/u/"), "/home/u/Pictures/x.png");
  assert.equal(expandHome("/srv/x.png", "/home/u"), "/srv/x.png");
  assert.equal(collapseHome("/home/u/Pictures/x.png", "/home/u"), "~/Pictures/x.png");
  assert.equal(collapseHome("/home/user2/x.png", "/home/u"), "/home/user2/x.png");
  assert.equal(fileUrlToPath("file:///home/u/My%20Pics/a.jpg"), "/home/u/My Pics/a.jpg");
  assert.equal(displayName("/w/macos-monterey_dark.jpg"), "macos monterey dark");
  assert.equal(isImagePath("/w/a.JPG"), true);
  assert.equal(isImagePath("/w/a.mp4"), false);
});

test("random and step never stall on the current image", () => {
  const list = ["/a.jpg", "/b.jpg", "/c.jpg", "/notes.txt"];
  assert.equal(pickRandom(list, "/a.jpg", () => 0), "/b.jpg");
  assert.equal(pickRandom(list, "/a.jpg", () => 0.999), "/c.jpg");
  assert.equal(pickRandom(["/a.jpg"], "/a.jpg", () => 0.5), "/a.jpg");
  assert.equal(pickRandom([], "", () => 0.5), "");
  assert.equal(stepWallpaper(list, "/c.jpg", 1), "/a.jpg");
  assert.equal(stepWallpaper(list, "/a.jpg", -1), "/c.jpg");
  assert.equal(stepWallpaper(list, "/missing.jpg", 1), "/a.jpg");
});

test("every transition parses, and older fade or none documents keep working", () => {
  assert.deepEqual([...transitions], ["fade", "wipe", "disc", "pixelate", "iris", "random", "none"]);
  for (const transition of transitions) assert.equal(parseWallpaper({ transition }).transition, transition);
  // Documents written before the shader transitions existed.
  for (const transition of ["fade", "none"]) {
    const text = JSON.stringify({ schemaVersion: 1, path: "~/a.jpg", fill: "crop", transition });
    const parsed = parseDocument("wallpaper", text);
    assert.equal(parsed.ok, true, transition);
    assert.equal(pickTransition(parseWallpaper(JSON.parse(text))), transition);
  }
  assert.equal(parseWallpaper({}).transition, "fade");
  for (const transition of ["Wipe", "iris bloom", "", 3, null]) assert.throws(() => parseWallpaper({ transition }), Error, String(transition));
});

test("a change uses the chosen transition; random picks only animated ones", () => {
  for (const transition of ["fade", "wipe", "disc", "pixelate", "iris", "none"])
    assert.equal(pickTransition({ transition }, () => 0.99), transition);
  assert.deepEqual([...animatedTransitions], ["fade", ...shaderTransitions]);
  const seen = new Set();
  for (let i = 0; i < 100; i++) seen.add(pickTransition({ transition: "random" }, () => i / 100));
  assert.deepEqual([...seen].sort(), [...animatedTransitions].sort());
  for (const value of [0, 0.999999, 1, -0.5, Number.NaN, undefined])
    assert.ok(animatedTransitions.includes(pickTransition({ transition: "random" }, () => value)), String(value));
  // Unknown or missing values take the default instead of failing a wallpaper change.
  assert.equal(pickTransition({ transition: "spin" }), "fade");
  assert.equal(pickTransition(null), "fade");
});

test("a transition starts from a side and a centre inside the screen", () => {
  assert.deepEqual(transitionOrigin(() => 0), { direction: 0, x: 0.2, y: 0.2 });
  const far = transitionOrigin(() => 0.999);
  assert.equal(far.direction, 3);
  assert.ok(far.x < 0.8 && far.x > 0.79 && far.y < 0.8 && far.y > 0.79, JSON.stringify(far));
  // A broken random source still gives a usable origin.
  assert.deepEqual(transitionOrigin(() => Number.NaN), { direction: 2, x: 0.5, y: 0.5 });
  for (let i = 0; i < 20; i++) {
    const origin = transitionOrigin();
    assert.ok([0, 1, 2, 3].includes(origin.direction) && origin.x >= 0.2 && origin.x <= 0.8 && origin.y >= 0.2 && origin.y <= 0.8);
  }
});

test("rotation defaults to off, migrates old documents and maps intervals to seconds", () => {
  assert.deepEqual([...rotateIntervals], ["off", "15m", "30m", "1h", "3h", "1d"]);
  // A v1 document written before rotation existed has no `rotate` and falls back to 'off'.
  const legacy = JSON.stringify({ schemaVersion: 1, path: "~/a.jpg", directory: "~/Pictures", fill: "crop", transition: "fade" });
  const parsed = parseDocument("wallpaper", legacy);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.value.rotate, "off");
  assert.equal(parseWallpaper({}).rotate, "off");
  assert.equal(wallpaperDefaults.rotate, "off");
  // Every known interval round-trips through parsing.
  for (const rotate of rotateIntervals) assert.equal(parseWallpaper({ rotate }).rotate, rotate);
  // Each interval maps to its length in seconds; off and anything unknown mean never.
  assert.deepEqual(rotateIntervals.map(rotateSeconds), [0, 900, 1800, 3600, 10800, 86400]);
  for (const value of ["", "5m", "2h", "weekly", 900, null, undefined]) assert.equal(rotateSeconds(value), 0, String(value));
  // An explicit unknown value is rejected like the other enum fields.
  for (const rotate of ["5m", "2h", "", "Off", "15M", 900, null]) assert.throws(() => parseWallpaper({ rotate }), Error, String(rotate));
});

function image(colors) {
  // colors: [[rgb, pixelCount], ...] -> RGBA bytes
  const bytes = [];
  for (const [[r, g, b], count] of colors)
    for (let i = 0; i < count; i++) bytes.push(r, g, b, 255);
  return Uint8ClampedArray.from(bytes);
}

test("neutral wallpapers yield no accent candidates", () => {
  assert.deepEqual(accentCandidates(image([[[20, 20, 20], 500], [[200, 200, 200], 500], [[120, 118, 121], 400]])), []);
  assert.deepEqual(accentCandidates([]), []);
});

test("candidates follow the dominant hues and stay readable on the surface", () => {
  const pixels = image([[[30, 30, 30], 600], [[40, 120, 200], 300], [[220, 120, 40], 120], [[45, 125, 205], 50]]);
  for (const appearance of ["dark", "light"]) {
    const candidates = accentCandidates(pixels, { appearance });
    assert.ok(candidates.length >= 2, appearance);
    const surface = appearance === "dark" ? "#0D0F0D" : "#FAFAFA";
    for (const { hex } of candidates) assert.ok(contrastRatio(hex, surface) >= 3, `${appearance} ${hex}`);
    const [first, second] = candidates.map(({ hex }) => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)));
    assert.ok(first[2] > first[0], `blue leads: ${candidates[0].hex}`);
    assert.ok(second[0] > second[2], `orange second: ${candidates[1].hex}`);
    assert.ok(candidates[0].share > candidates[1].share);
  }
});

test("close hues merge into one candidate", () => {
  const pixels = image([[[200, 40, 40], 300], [[205, 60, 40], 300], [[20, 20, 20], 100]]);
  assert.equal(accentCandidates(pixels).length, 1);
});

test("recolor stops reproduce Moldavite for the default theme", () => {
  const stops = recolorStops({ appearance: "dark", accent: "#869677" });
  assert.deepEqual(stops.map(([position]) => position), [0, 0.2, 0.5, 0.75, 1]);
  assert.deepEqual([stops[0][1], stops[1][1], stops[3][1]], ["#0D0F0D", "#191D18", "#869677"]);
  // The computed midtone and highlight stay within a few steps of the hand-picked map.
  const near = (hex, target) => [1, 3, 5].every(i => Math.abs(parseInt(hex.slice(i, i + 2), 16) - parseInt(target.slice(i, i + 2), 16)) <= 12);
  assert.ok(near(stops[2][1], "#3E4B36"), stops[2][1]);
  assert.ok(near(stops[4][1], "#EBF0E6"), stops[4][1]);
  const light = recolorStops({ appearance: "light", accent: "#3E4A37" });
  assert.equal(light[4][1], "#F9FAF7");
  assert.match(stopsArgument(stops), /^0:#0D0F0D,0\.2:#191D18,0\.5:#[0-9A-F]{6},0\.75:#869677,1:#[0-9A-F]{6}$/);
});

test("a clean install draws a shipped wallpaper that suits the theme", () => {
  const shipped = ["/usr/share/pentad/quickshell/assets/wallpapers/dusk.jpg",
    "/usr/share/pentad/quickshell/assets/wallpapers/emerald.jpg",
    "/usr/share/pentad/quickshell/assets/wallpapers/mist.jpg"];
  assert.equal(builtinDefault(shipped, "dark"), shipped[1]);
  assert.equal(builtinDefault(shipped, "light"), shipped[2]);
  assert.equal(builtinDefault(shipped, undefined), shipped[1]);
  assert.equal(builtinDefault([shipped[0]], "light"), shipped[0]);
  assert.equal(builtinDefault([], "dark"), "");
  assert.equal(builtinDefault(null, "dark"), "");
});

test("the picker shows the user's folder, or the shipped wallpapers while it is empty", () => {
  const shipped = ["/usr/share/pentad/quickshell/assets/wallpapers/emerald.jpg"];
  assert.deepEqual(availableImages([], shipped), shipped);
  assert.deepEqual(availableImages(undefined, shipped), shipped);
  assert.deepEqual(availableImages(["/home/u/Pictures/Wallpapers/a.png", "/home/u/notes.txt"], shipped),
    ["/home/u/Pictures/Wallpapers/a.png"]);
  assert.deepEqual(availableImages([], undefined), []);
});

test("videos and GIFs are live wallpapers; videos join the folder, the rotation and the picker", async () => {
  const rules = await import("../../quickshell/logic/wallpaper.mjs");
  assert.equal(rules.isVideoPath("/w/clip.MP4"), true);
  assert.equal(rules.isVideoPath("/w/a.gif"), false);
  assert.equal(rules.isLivePath("/w/a.gif"), true);
  assert.equal(rules.isLivePath("/w/clip.webm"), true);
  assert.equal(rules.isLivePath("/w/a.png"), false);
  assert.equal(rules.isWallpaperPath("/w/clip.mkv"), true);
  assert.equal(rules.isWallpaperPath("/w/notes.txt"), false);
  assert.deepEqual(rules.availableImages(["/w/a.png", "/w/clip.mp4", "/w/notes.txt"], ["/s/b.jpg"]), ["/w/a.png", "/w/clip.mp4"]);
  assert.equal(rules.pickRandom(["/w/a.png", "/w/clip.mp4"], "/w/a.png", () => 0), "/w/clip.mp4");
  assert.equal(rules.stepWallpaper(["/w/a.png", "/w/clip.mp4"], "/w/a.png", 1), "/w/clip.mp4");
  assert.equal(rules.builtinDefault(["/s/emerald.mp4", "/s/emerald.jpg"], "dark"), "/s/emerald.jpg", "shipped defaults stay pictures");
});

test("video stills are wanted once per video, from screens and requested previews", async () => {
  const rules = await import("../../quickshell/logic/wallpaper.mjs");
  assert.deepEqual(rules.videosNeedingStills(["/w/a.mp4", "/w/b.png", "/w/a.mp4"], ["/w/c.webm", "/w/a.mp4", "/w/d.gif"]),
    ["/w/a.mp4", "/w/c.webm"]);
  assert.deepEqual(rules.videosNeedingStills(undefined, null), []);
  assert.deepEqual(rules.videosNeedingStills(["/w/active.mp4"], []), ["/w/active.mp4"], "folded gallery still renders the active video");
  assert.deepEqual(rules.videosNeedingStills([], ["/w/visible.webm"]), ["/w/visible.webm"], "only the currently requested preview is queued");
  assert.equal(rules.stillTarget("/c/stills/", "0123456789abcdef0123"), "/c/stills/0123456789abcdef.jpg");
});

test("a live wallpaper plays, pauses under a covering window or a game, and stays still with reduced motion", async () => {
  const { livePlayback } = await import("../../quickshell/logic/wallpaper.mjs");
  assert.equal(livePlayback({ live: "" }), "still");
  assert.equal(livePlayback({ live: "/w/a.mp4" }), "playing");
  assert.equal(livePlayback({ live: "/w/a.mp4", covered: true }), "paused");
  assert.equal(livePlayback({ live: "/w/a.mp4", held: true }), "paused");
  assert.equal(livePlayback({ live: "/w/a.mp4", reducedMotion: true, covered: true }), "still");
});


test("dot matrix preserves existing tint modes and uses the resolved theme surface", () => {
  assert.deepEqual(tints, ["none", "theme", "dots"]);
  assert.equal(parseWallpaper({tint: "dots"}).tint, "dots");
  assert.equal(parseDocument("wallpaper", JSON.stringify({tint: "dots"})).ok, true);
  assert.equal(tintMakesCopy("none"), false);
  assert.equal(tintMakesCopy("theme"), true);
  assert.equal(tintMakesCopy("dots"), true);
  for (const appearance of ["dark", "light"]) {
    const theme = {appearance, accent: "#869677"};
    assert.equal(dotBackground(theme), screenStops(theme)[appearance === "dark" ? 0 : 4][1]);
  }
});

test("dot posters are separately cached, guarded against stale completion, and never shader-tinted again", async () => {
  const { readFileSync } = await import('node:fs');
  const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
  const service = read('quickshell/services/Wallpaper.qml');
  assert.match(service, /Rules.tintMakesCopy\(document.tint\) && !accentFromWallpaper/);
  assert.match(service, /rasterTintNeeded \|\| dotting/);
  assert.match(service, /dotting \? cacheRoot \+ '\/dots-v1' : cacheRoot/);
  assert.match(service, /tintedMode === document.tint/);
  assert.match(service, /'\|dots-v1:' \+ dotBackground/);
  assert.match(service, /dots: dotBackground, cache: tintCacheRoot/);
  assert.match(service, /root.tintTarget\(job.original\) === job.target/);
  assert.match(service, /job.cache, job.original, job.target, job.stops, job.dots/);
  assert.match(service, /'find', job.cache/);
  assert.match(read('quickshell/components/WallpaperSurface.qml'), /wallpaper.tinting === true && !wallpaper.dotting/);
  assert.match(read('quickshell/shell/WallpaperWindow.qml'), /wallpaper.tinting && \(tintSurface.raster \|\| wallpaper.dotting\) \? "still"/);
});
