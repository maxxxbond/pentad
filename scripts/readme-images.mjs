#!/usr/bin/env node
// Renders the README images from the `showcase` fixture in the isolated headless session and writes
// optimised copies to docs/assets/readme. Needs ImageMagick and ffmpeg (gifsicle, when installed, shrinks the GIFs);
// never touches the running shell.
import { spawnSync } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.join(repo, 'docs/assets/readme');

function run(command, args, env = process.env) {
  const result = spawnSync(command, args, { cwd: repo, stdio: 'inherit', env });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`${command} exited with ${result.status}`);
}
const has = (command) => spawnSync('sh', ['-c', 'command -v "$1"', 'sh', command]).status === 0;

// A looping GIF at 10 frames a second that holds each still for `hold` frames and crossfades into the
// next in `fade` blended frames. ffmpeg's shared palette with error diffusion keeps the wallpaper gradients
// smooth; repeated frames cost almost nothing because only changed rectangles are stored.
async function crossfadeGif(stills, target, { hold, fade }) {
  const sequence = path.join(path.dirname(stills[0]), path.basename(target, '.gif') + '-frames');
  await mkdir(sequence, { recursive: true });
  let frame = 0;
  const next = () => path.join(sequence, String(frame++).padStart(4, '0') + '.png');
  for (const [index, still] of stills.entries()) {
    for (let step = 0; step < hold; step++) await copyFile(still, next());
    const following = stills[(index + 1) % stills.length];
    for (let step = 1; step <= fade; step++) {
      run('magick', [following, still, '-compose', 'blend', '-define', `compose:args=${Math.round(100 * step / (fade + 1))}`,
        '-composite', next()]);
    }
  }
  run('ffmpeg', ['-loglevel', 'error', '-y', '-framerate', '10', '-i', path.join(sequence, '%04d.png'), '-vf',
    'split[a][b];[a]palettegen=max_colors=256:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle',
    '-loop', '0', target]);
  if (has('gifsicle')) run('gifsicle', ['-O3', '--batch', target]);
}

const work = await mkdtemp(path.join(tmpdir(), 'pentad-readme-images-'));
try {
  const report = path.join(work, 'showcase.json');
  // Scale 2 renders 2560x1600; downscaling keeps text crisp at the published size.
  // The palette scenes: the shipped Emerald and Dusk, and Emerald turned to amber, so the three hues are far apart.
  const wallpapers = path.join(repo, 'quickshell/assets/wallpapers');
  const amber = path.join(work, 'amber.jpg');
  run('magick', [path.join(wallpapers, 'emerald.jpg'), '-modulate', '100,130,40', '-quality', '92', amber]);
  run(process.execPath, [path.join(repo, 'scripts/test-quickshell-headless.mjs'), '--scenario', 'showcase',
    '--scale', '2', '--report', report], { ...process.env,
    PENTAD_SHOWCASE_WALLPAPERS: [path.join(wallpapers, 'emerald.jpg'), path.join(wallpapers, 'dusk.jpg'), amber].join(':') });
  await mkdir(output, { recursive: true });
  const strip = ['-strip', '-define', 'png:exclude-chunks=date,time'];
  // One image per scene, all at the published size. The media scene shows the real track with its cover and
  // no lyrics; the karaoke scene stays a fixture check only.
  const scenes = [['.rest.png', 'rest.png'], ['', 'control-center.png'], ['.tools.png', 'tools.png'],
    ['.screen-tools.png', 'screenshot-editor.png'], ['.spotlight.png', 'spotlight.png'], ['.media.png', 'media.png'],
    ['.board.png', 'board.png'], ['.switcher.png', 'switcher.png'], ['.settings.png', 'settings.png'], ['.welcome.png', 'welcome.png'],
    ['.capture.png', 'capture.png']];
  for (const [suffix, name] of scenes) {
    run('magick', [`${report}.png${suffix}`, '-resize', '1600x1000', ...strip, path.join(output, name)]);
  }
  // The live island in four states: the top centre of the bar, cut from the 2x render so it stays sharp.
  const islands = ['music', 'recording', 'job', 'game'].map((state) => {
    const still = path.join(work, `island-${state}.png`);
    run('magick', [`${report}.png.island-${state}.png`, '-gravity', 'north', '-crop', '1680x96+0+0', '+repage', ...strip, still]);
    return still;
  });
  await crossfadeGif(islands, path.join(output, 'island.gif'), { hold: 16, fade: 2 });
  // The control centre over three wallpapers, its colours grown from each one.
  const palettes = [1, 2, 3].map((index) => {
    const still = path.join(work, `palette-${index}.png`);
    run('magick', [`${report}.png.palette-${index}.png`, '-resize', '1280x800', ...strip, still]);
    return still;
  });
  await crossfadeGif(palettes, path.join(output, 'palette.gif'), { hold: 18, fade: 3 });
  console.log(`Wrote ${scenes.map(([, name]) => name).concat(['island.gif', 'palette.gif']).join(', ')} to ${path.relative(repo, output)}`);
} finally {
  await rm(work, { recursive: true, force: true });
}
