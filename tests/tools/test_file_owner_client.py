"""Portable owner dispatch and actual isolated worker/one-shot integration."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import types
import unittest
from unittest import mock

from tools import pentad_file_tool as file_tool
import pentad_tools_file_client as owner
import test_pentad_worker as worker_suite


class RoutingTests(unittest.TestCase):
    def test_explicit_host_routes_and_portable_receipts(self):
        for op, options in [
            ('media.vertical', {'marks': 'on', 'game': 'fixture'}),
            ('media.vertical', {'audioMix': '[]'}),
            ('media.trim', {'precise': 'yes'}),
            ('media.trim', {'audioMix': '[]', 'audioSourceId': '1:2:3:4'}),
            ('media.fit', {'audioMix': '[]'}),
            ('media.gif', {'start': '1', 'end': '2'}),
            ('media.reel', {'name': 'Highlights_1'}),
            ('text.translate', {'target': 'en'}), ('image.barcode', {}),
        ]:
            with self.subTest(op=op, options=options):
                self.assertEqual(owner.route({'operation': op, 'options': options}), 'host')
        for op in owner.PORTABLE - {'image.barcode'}:
            self.assertEqual(owner.route({'operation': op, 'options': {}}), 'owner')
        self.assertEqual(owner.route({'operation': 'media.vertical', 'options': {'marks': 'off'}}), 'owner')
        self.assertEqual(owner.route({'operation': 'image.barcode', 'options': {'qrOnly': True}}), 'owner')
        for payload in [
            {'operation': 'media.vertical', 'options': {'marks': 'on', 'bogus': 'x'}},
            {'operation': 'media.subtitles', 'text': 'x'},
            {'operation': 'media.silence', 'options': []},
            {'operation': 'pdf.lock', 'unexpected': True},
        ]:
            with self.assertRaises(file_tool.ToolError):
                owner.route(payload)

    def test_missing_old_and_partial_host_owner_never_call_legacy_writer(self):
        class Fake:
            def __init__(self):
                raise AssertionError('must not dispatch')
            def run(self, payload, **kwargs): pass
            def cancel(self): pass
        payload = {'operation': 'archive.create', 'inputs': ['file:///fixture'], 'options': {'format': 'zip'}}
        for protocol, ops in ((2, {'archive.create': True}), (1, {})):
            package = types.ModuleType('pentad_tools'); package.__path__ = []
            api = types.ModuleType('pentad_tools.host'); api.HOST_PROTOCOL = protocol; api.FileSession = Fake
            catalog = types.ModuleType('pentad_tools.catalog'); catalog.TOOLS = ops
            with mock.patch.dict(sys.modules, {'pentad_tools': package, 'pentad_tools.host': api, 'pentad_tools.catalog': catalog}):
                with mock.patch.object(file_tool, 'execute', side_effect=AssertionError('legacy writer ran')):
                    with self.assertRaises(file_tool.ToolError) as error:
                        file_tool.dispatch(payload)
                    self.assertEqual(error.exception.reason, 'unavailable')
        with mock.patch.dict(sys.modules, {'pentad_tools.host': None}):
            with self.assertRaises(file_tool.ToolError) as error:
                file_tool.dispatch(payload)
            self.assertEqual(error.exception.reason, 'unavailable')

    def test_started_owner_failure_is_terminal_and_not_replayed(self):
        fake = mock.Mock()
        fake.run.return_value = {'ok': False, 'errorCode': 'unavailable', 'reason': 'Native backend missing'}
        payload = {'operation': 'pdf.lock', 'inputs': ['file:///fixture'], 'options': {'password': 'synthetic'}}
        with mock.patch.object(owner, 'owner_for', return_value=mock.Mock(return_value=fake)):
            with mock.patch.object(file_tool, 'execute', side_effect=AssertionError('duplicate writer')):
                with self.assertRaises(file_tool.ToolError) as error:
                    file_tool.dispatch(payload)
                self.assertEqual(error.exception.reason, 'unavailable')
                fake.run.assert_called_once_with(payload, progress=None)


@unittest.skipUnless(worker_suite.HAS_FILE_OWNER and shutil.which('node'),
                     "Requires compatible installed Pentad Tools host API and Node")
class CatalogConformance(unittest.TestCase):
    def test_shell_forms_and_quick_presets_match_owner_contract(self):
        from pentad_tools.catalog import TOOLS
        from pentad_tools.runner import validate as validate_owner

        # Read the actual host's declarations, not another list of operation
        # IDs, choices or counts. Dummy paths are never opened by validation.
        script = """
import {fileToolIds, actionsFor, defaultOptions, requestFor, quickActions, guessItems}
  from './quickshell/logic/file-tools.mjs';
const requests = [], forms = [], seenPresets = new Set();
function values(action) {
  const o = defaultOptions(action);
  if ((action.options || []).some(f => f.id === 'pages' && f.required)) o.pages = '1-3, 5, 8-';
  if (action.id === 'pdf.lock' || action.id === 'pdf.unlock') o.password = '  fixture  ';
  if (action.id === 'image.crop') Object.assign(o, {
    x:'0', y:'0', cropWidth:'10', cropHeight:'10', sourceStamp:'1:2:3:4:5', outputSize:'120'});
  if (action.id === 'image.ocr') o.language = 'eng+ukr';
  if (action.id === 'media.vertical') o.marks = 'off';
  return o;
}
function add(action, options, count, label) {
  const items = Array.from({length:count}, (_,i) => ({uri:'file:///fixture-'+i+'.fake'}));
  const {timeoutMs,...request} = requestFor(action, items, options);
  requests.push({label,request});
}
for (const tool of fileToolIds) for (const action of actionsFor(tool)) {
  const min = action.min || 1, max = action.max || 100, o = values(action);
  forms.push({id:action.id,min,max});
  add(action,o,min,'minimum');
  if (max !== min) add(action,o,max,'maximum');
  for (const field of action.options || []) for (const choice of field.choices || [])
    add(action,{...o,[field.id]:choice.id},min,field.id+':'+choice.id);
  if (action.id === 'image.resize') for (const mode of ['fit','fill'])
    add(action,{...o,mode,width:'120',height:'80'},min,mode);
}
for (const names of [['doc.pdf'],['one.pdf','two.pdf'],['photo.png'],['movie.mp4'],
                     ['sound.mp3'],['archive.tar.gz'],['text.txt']]) {
  const items = guessItems(names.map(name => ({kind:'file',uri:'file:///'+name})));
  for (const tile of quickActions(items,fileToolIds,100)) {
    if (seenPresets.has(tile.id)) continue;
    seenPresets.add(tile.id);
    const action = actionsFor(tile.toolId).find(a => a.id === tile.actionId);
    add(action,{...values(action),...tile.options},items.length,'preset:'+tile.id);
  }
}
console.log(JSON.stringify({forms,requests,presets:seenPresets.size}));
"""
        root = Path(__file__).resolve().parents[2]
        result = subprocess.run([shutil.which('node'), '--input-type=module', '-e', script],
                                cwd=root, capture_output=True, timeout=15, check=True)
        fixture = json.loads(result.stdout)
        self.assertTrue(owner.PORTABLE.issubset(TOOLS), "The supported owner operations must remain discoverable")
        self.assertGreaterEqual(len(fixture['forms']), 30)
        self.assertGreaterEqual(fixture['presets'], 23)
        for form in fixture['forms']:
            with self.subTest(operation=form['id']):
                spec = TOOLS[form['id']]
                self.assertLessEqual(spec.minimum, form['min'])
                self.assertGreaterEqual(spec.maximum, form['max'])
        for entry in fixture['requests']:
            request = entry['request']
            with self.subTest(operation=request['operation'], variant=entry['label']):
                # Explicit host exceptions (e.g. branded vertical video) have
                # different execution semantics and are covered by RoutingTests.
                if owner.route(request) == 'owner':
                    validated = validate_owner(request)
                    self.assertEqual(validated['operation'], request['operation'])
                    self.assertEqual(validated['inputs'], request['inputs'])


@unittest.skipUnless(worker_suite.HAS_FILE_OWNER, "Requires compatible installed Pentad Tools host API")
class RealOwnerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = dict(os.environ, HOME=str(self.root), TMPDIR=str(self.root), XDG_CACHE_HOME=str(self.root/'cache'),
                        XDG_STATE_HOME=str(self.root/'state'), XDG_CONFIG_HOME=str(self.root/'config'))
        for name in ('DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS', 'HYPRLAND_INSTANCE_SIGNATURE'):
            self.env.pop(name, None)
        self.worker = worker_suite.WorkerProcess(self.env, self.root/'cache')
        self.addCleanup(self.worker.drain)
        self.assertEqual(self.worker.next()['type'], 'hello')

    def file_job(self, ident, operation, paths, **options):
        request = {'operation': operation, 'inputs': [p.as_uri() for p in paths], 'options': options}
        return self.worker.call(ident, 'file.run', request)

    def test_actual_worker_and_oneshot_share_new_archive_owner(self):
        source = self.root / 'Київ ; - source.txt'
        source.write_bytes(b'exact fixture')
        value = self.file_job(1, 'archive.create', [source], format='zip')
        self.assertTrue(value['ok'], value)
        packed = self.root / value['value']['outputs'][0]['name']
        self.assertEqual(packed.stat().st_mode & 0o777, 0o600)
        result = self.file_job(2, 'archive.extract', [packed])
        self.assertTrue(result['ok'], result)
        folder = self.root / result['value']['outputs'][0]['name']
        self.assertEqual((folder/source.name).read_bytes(),source.read_bytes())
        self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
        # One-shot exec uses the exact same typed request and returns canonical
        # output permissions, no duplicate file publication or leftover job.
        req = {'operation': 'checksum', 'inputs': [], 'options': {}, 'text': 'synthetic Київ'}
        result = subprocess.run([sys.executable, '-I', str(Path(file_tool.__file__).resolve())],
                                input=json.dumps(req).encode(), cwd=self.root, env=self.env,
                                capture_output=True, timeout=15, check=True)
        other = self.worker.call(3, 'file.run', req)
        self.assertEqual(json.loads(result.stdout), other['value'])
        self.assertEqual(other['value']['text'],hashlib.sha256(req['text'].encode()).hexdigest())
        self.assertFalse(list(self.root.glob('.pentad-tool-*')))

    @unittest.skipUnless(shutil.which('qpdf') and shutil.which('magick'), "Requires native qpdf and ImageMagick")
    def test_actual_worker_and_oneshot_preserve_private_pdf_password_flow(self):
        source = self.root / 'fixture.pdf'
        subprocess.run(['magick','-size','120x160','xc:gray20',str(source)], check=True)
        before = source.read_bytes()
        password = '  Київ 💙  '
        result = self.file_job(1,'pdf.lock',[source],password=password)
        self.assertTrue(result['ok'],result)
        protected = self.root/result['value']['outputs'][0]['name']
        self.assertEqual(protected.stat().st_mode & 0o777,0o600)
        wrong=self.file_job(2,'pdf.unlock',[protected],password='wrong')
        self.assertFalse(wrong['ok'],wrong)
        req={'operation':'pdf.unlock','inputs':[protected.as_uri()],'options':{'password':password}}
        outcome=subprocess.run([sys.executable,'-I',str(Path(file_tool.__file__).resolve())],input=json.dumps(req).encode(),
                               cwd=self.root,env=self.env,capture_output=True,timeout=15,check=True)
        unlocked=self.root/json.loads(outcome.stdout)['outputs'][0]['name']
        self.assertEqual(unlocked.stat().st_mode & 0o777,0o600)
        self.assertEqual(source.read_bytes(),before)
        self.assertFalse(list(self.root.glob('.pentad-tool-*')))
