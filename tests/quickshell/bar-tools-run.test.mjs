import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { audioOutputScript, clipUtf8, fileUri, imageCaptureScript, ocrCopyScript, ocrScript, ocrTextBytes, qrScanRecords, qrScanChoice, rulerScript, translateScript } from '../../quickshell/logic/bar-tools.mjs';

// Runs the real scripts in a private directory against the picked image, the way the Desktop service does.
// The clipboard, notifications, browser and curl are stand-ins that record what they receive, so nothing
// touches a display, the clipboard or the session bus.
const have = name => spawnSync('sh', ['-c', `command -v ${name}`]).status === 0;
const ready = ['magick', 'tesseract', 'zbarimg', 'qrencode', 'jq'].every(have);

function sandbox({ image } = {}) {
  const dir = mkdtempSync(path.join(tmpdir(), 'pentad-bar-tools-run-'));
  const bin = path.join(dir, 'bin');
  spawnSync('mkdir', ['-p', bin]);
  const stub = (name, body) => { writeFileSync(path.join(bin, name), `#!/bin/sh\n${body}\n`); chmodSync(path.join(bin, name), 0o755); };
  const picked = path.join(dir, 'picked.png');
  writeFileSync(picked, image);
  stub('wl-copy', `echo "$*" > '${dir}/clipboard.args'; cat > '${dir}/clipboard'`);
  stub('notify-send', `printf '%s\\n' "$*" >> '${dir}/notify'`);
  stub('xdg-open', `echo "$*" >> '${dir}/opened'`);
  stub('curl', `cat > '${dir}/curl.stdin'; echo "$*" > '${dir}/curl.args'; echo '{"translations":[{"text":"Привіт світ"}]}'`);
  const run = (script, args = [picked]) => spawnSync('sh', ['-c', script, 'pentad', ...args],
    { env: { ...process.env, PATH: `${bin}:${process.env.PATH}` }, encoding: 'utf8', timeout: 30000 });
  const read = name => existsSync(path.join(dir, name)) ? readFileSync(path.join(dir, name), 'utf8') : null;
  return { dir, bin, stub, run, read, picked, cleanup: () => rmSync(dir, { recursive: true, force: true }) };
}

const textImage = text => spawnSync('magick', ['-size', '600x120', 'xc:white', '-fill', 'black', '-pointsize', '56',
  '-annotate', '+20+80', text, 'png:-'], { encoding: 'buffer' }).stdout;
const qrImage = text => spawnSync('qrencode', ['-o', '-', '-s', '8', text], { encoding: 'buffer' }).stdout;

test('OCR copies the text of the picked image and tells the user', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('Hello World') });
  try {
    const result = box.run(ocrScript('eng+ukr'));
    assert.equal(result.status, 0, result.stderr);
    assert.match(box.read('clipboard'), /Hello World/);
    assert.match(box.read('notify'), /Text copied/);
  } finally { box.cleanup(); }
});

test('an image without text reports it instead of copying nothing', { skip: !ready }, () => {
  const box = sandbox({ image: spawnSync('magick', ['-size', '200x80', 'xc:white', 'png:-'], { encoding: 'buffer' }).stdout });
  try {
    const result = box.run(ocrScript('eng'));
    assert.equal(result.status, 4);
    assert.equal(box.read('clipboard'), null);
    assert.match(box.read('notify'), /No text found/);
  } finally { box.cleanup(); }
});

test('the image capture puts the picked PNG on the clipboard', { skip: !ready }, () => {
  const image = textImage('Snippet');
  const box = sandbox({ image });
  try {
    const result = box.run(imageCaptureScript);
    assert.equal(result.status, 0, result.stderr);
    assert.match(box.read('clipboard.args'), /--type image\/png/);
    assert.deepEqual(readFileSync(path.join(box.dir, 'clipboard')), image);
  } finally { box.cleanup(); }
});

// The bar's fallback uses the installed Tools owner through the same file helper.
// This real-process test is opt-in by dependency presence; worker and UI routing
// have independent stand-in tests even on systems without the unpublished owner.
const barcodeReady = ready && have('pentad-tools');
const fileHelper = new URL('../../tools/pentad_file_tool.py', import.meta.url);
const clipboardHelper = new URL('../../tools/pentad_spotlight.py', import.meta.url);
const helper = (box, script, payload) => spawnSync('python3',[...(script === clipboardHelper ? [] : ['-I']),script.pathname,...(script === clipboardHelper ? ['--state-root',box.dir,'--emoji-data',box.dir] : [])],{
    env:{...process.env,PATH:`${box.bin}:${process.env.PATH}`,HOME:box.dir,XDG_CACHE_HOME:box.dir},
    input:JSON.stringify(payload),encoding:'utf8',timeout:30000
});
function scan(box) {
    const reply=helper(box,fileHelper,{operation:'image.barcode',inputs:[fileUri(box.picked)],options:{}});
    assert.equal(reply.status,0,reply.stderr);
    return qrScanRecords(JSON.parse(reply.stdout),true);
}
test('real owner QR and stdin clipboard preserve exact scanned text', {skip:!barcodeReady}, () => {
    const code='  - Київ 💙\r\nline\n ';
    const box=sandbox({image:qrImage(code)});
    try {
        const records=scan(box);
        assert.equal(qrScanChoice(records),'copy');
        assert.equal(records[0].text,code);
        const copied=helper(box,clipboardHelper,{operation:'copy-text',text:records[0].text});
        assert.equal(copied.status,0,copied.stderr);
        assert.equal(JSON.parse(copied.stdout).ok,true);
        assert.equal(box.read('clipboard'),code);
        assert.equal(box.read('clipboard.args').trim(),'');
    } finally {box.cleanup();}
});
test('real owner no-code result does not touch clipboard', {skip:!barcodeReady}, () => {
    const box=sandbox({image:textImage('no code here')});
    try {
        assert.equal(qrScanChoice(scan(box)),'empty');
        assert.equal(box.read('clipboard'),null);
    } finally {box.cleanup();}
});

test('translation sends the recognized text to DeepL with the key on stdin only', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('Hello World') });
  try {
    const keyFile = path.join(box.dir, 'deepl.key');
    writeFileSync(keyFile, 'secret-key-123:fx\n');
    const result = box.run(translateScript({ target: 'UK', languages: 'eng', provider: 'deepl' }), [box.picked, keyFile]);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(box.read('clipboard'), 'Привіт світ');
    assert.match(box.read('curl.stdin'), /DeepL-Auth-Key secret-key-123:fx/);
    const args = box.read('curl.args');
    assert.ok(!args.includes('secret-key-123'));
    assert.match(args, /api-free\.deepl\.com/);
    assert.match(args, /text=Hello World/);
    assert.match(args, /target_lang=UK/);
  } finally { box.cleanup(); }
});

test('translation without a key file asks for one', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('Hello') });
  try {
    const result = box.run(translateScript({ target: 'UK', languages: 'eng', provider: 'deepl' }), [box.picked, '']);
    assert.equal(result.status, 3);
    assert.match(box.read('notify'), /API key/);
    assert.equal(box.read('curl.args'), null);
  } finally { box.cleanup(); }
});

test('the ruler copies the size it is given', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('x') });
  try {
    const result = box.run(rulerScript, ['320x200']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(box.read('clipboard'), '320x200');
    assert.match(box.read('notify'), /Size copied 320x200 px/);
  } finally { box.cleanup(); }
});

test('the next audio output script switches the default sink and moves streams', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('x') });
  try {
    box.stub('pactl', `case "$1 $2" in
  "get-default-sink ") echo sink-a;;
  "list short") if [ "$3" = sinks ]; then printf '1\\tsink-a\\tx\\n2\\tsink-b\\tx\\n'; else printf '7\\tx\\n8\\ty\\n'; fi;;
  "list sinks") printf 'Sink #1\\n\\tName: sink-a\\n\\tDescription: Speakers\\nSink #2\\n\\tName: sink-b\\n\\tDescription: Headphones\\n';;
  *) echo "$*" >> '${box.dir}/pactl.log';;
esac`);
    const result = box.run(audioOutputScript, []);
    assert.equal(result.status, 0, result.stderr);
    const log = box.read('pactl.log');
    assert.match(log, /set-default-sink sink-b/);
    assert.match(log, /move-sink-input 7 sink-b/);
    assert.match(log, /move-sink-input 8 sink-b/);
    assert.match(box.read('notify'), /Headphones/);
  } finally { box.cleanup(); }
});

test('a missing program is named in a notification instead of failing silently', { skip: !ready }, () => {
  const box = sandbox({ image: textImage('Hello') });
  try {
    // Only the stand-ins are on PATH, so tesseract is "not installed".
    const result = spawnSync('/bin/sh', ['-c', ocrScript('eng'), 'pentad', box.picked], { env: { PATH: box.bin }, encoding: 'utf8', timeout: 30000 });
    assert.equal(result.status, 7, result.stderr);
    assert.match(box.read('notify'), /Missing tool tesseract/);
    assert.equal(box.read('clipboard'), null);
  } finally { box.cleanup(); }
});

test('worker OCR copies the recognised text it gets as an argument, never as shell code', () => {
  const box = sandbox({ image: Buffer.from('') });
  try {
    const text = "Привіт $(touch pwned) `id` 'quote' \"double\"\nline two";
    const result = box.run(ocrCopyScript, [text]);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(box.read('clipboard'), text);
    assert.match(box.read('notify'), /Text copied/);
    assert.equal(existsSync(path.join(box.dir, 'pwned')), false);
    assert.equal(existsSync('pwned'), false);
  } finally { box.cleanup(); }
});

test('recognised text is clipped to whole UTF-8 characters within one argv entry', () => {
  assert.ok(ocrTextBytes < 131072);
  assert.equal(clipUtf8('abc', 3), 'abc');
  assert.equal(clipUtf8('abcd', 3), 'abc');
  assert.equal(clipUtf8('їжак', 5), 'їж');
  assert.equal(clipUtf8('a😀b', 4), 'a');
  assert.equal(clipUtf8('a😀b', 5), 'a😀');
  const long = 'ї'.repeat(80000);
  assert.equal(Buffer.byteLength(clipUtf8(long, ocrTextBytes)), ocrTextBytes);
  assert.equal(fileUri('/tmp/pentad pick/a#b.png'), 'file:///tmp/pentad%20pick/a%23b.png');
});

test('no script selects an area or captures the screen itself any more', () => {
  for (const script of [ocrScript('eng'), ocrCopyScript, imageCaptureScript, rulerScript, translateScript({ target: 'UK', languages: 'eng', provider: 'deepl' })]) {
    assert.doesNotMatch(script, /slurp|grim/);
  }
});
