// Writes contrast rules as "INK FILL LEVEL" lines (hex without '#'), and with --verdicts adds the JS
// verdict ("pass"/"fail") and Lc, so the Rattle gate can be compared against quickshell/logic/theme.mjs.
// Usage: node rules.mjs PENTAD_ROOT [--verdicts] [--random N] [--seed S]
import { pathToFileURL } from "node:url";
import { join } from "node:path";

const [root, ...flags] = process.argv.slice(2);
const theme = await import(pathToFileURL(join(root, "quickshell/logic/theme.mjs")));
const { oklchToHex } = await import(pathToFileURL(join(root, "quickshell/logic/oklab.mjs")));
const verdicts = flags.includes("--verdicts");
const randomCount = Number(flags[flags.indexOf("--random") + 1] ?? 0) || 0;
let seed = Number(flags.includes("--seed") ? flags[flags.indexOf("--seed") + 1] : 1);
const next = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;

const rules = [];
const base = { appearance: "dark", accent: "#869677", fontFamily: "Inter", reducedMotion: false };
for (const appearance of ["dark", "light"])
  for (let degrees = 0; degrees < 360; degrees += 15)
    for (const chroma of [0, 0.04, 0.1, 0.2])
      for (const lightness of [0.4, 0.6, 0.8])
        for (const palette of ["pentad", "wallpaper"]) {
          const accent = oklchToHex(lightness, chroma, degrees * Math.PI / 180);
          rules.push(...theme.contrastRules(theme.resolveTheme({ ...base, appearance, accent, palette })));
        }
const hex = () => "#" + Array.from({ length: 3 }, () => Math.floor(next() * 256).toString(16).padStart(2, "0")).join("").toUpperCase();
const levels = Object.values(theme.contrastLevels);
for (let i = 0; i < randomCount; i++) rules.push({ ink: hex(), fill: hex(), level: levels[Math.floor(next() * levels.length)] });
// Every grey on black and white, where the soft clamp near black and the 0.0005 cut-off act.
for (let v = 0; v < 256; v++) {
  const grey = "#" + v.toString(16).padStart(2, "0").repeat(3).toUpperCase();
  for (const other of ["#000000", "#FFFFFF"]) for (const level of levels) rules.push({ ink: grey, fill: other, level }, { ink: other, fill: grey, level });
}
const lines = rules.map(({ ink, fill, level }) => {
  const line = `${ink.slice(1)} ${fill.slice(1)} ${level}`;
  if (!verdicts) return line;
  const lc = theme.contrastLc(ink, fill);
  return `${line} ${lc >= level ? "pass" : "fail"} ${lc}`;
});
process.stdout.write(lines.join("\n") + "\n");
