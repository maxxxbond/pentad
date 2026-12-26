"""Synthetic kernel-style fdinfo + sysfs tests; no GPU or elevated access."""
import json
import os
import sys
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_resource_gpu as gpu


PCI = '0000:03:00.0'
OTHER = '0000:04:00.0'


def fdinfo(client='11', pci=PCI, ns=100, resident='10 KiB', engine='gfx', capacity=1):
    return (f'drm-driver:\tamdgpu\ndrm-pdev:\t{pci}\ndrm-client-id:\t{client}\n'
            + (f'drm-engine-{engine}:\t{ns} ns\ndrm-engine-capacity-{engine}: {capacity}\n' if ns is not None else '')
            + (f'drm-resident-vram:\t{resident}\n' if resident is not None else ''))


def process(pid, start):
    return f'{pid} (client ) app) S ' + ' '.join(['0'] * 18 + [str(start), '0', '0'])


def client_record(ns, pid=300, start='200', timestamp=1_000_000_000, mem=1024, capacity=1):
    return {'id': 'amdgpu:' + PCI + ':11', 'resident': mem,
            'engines': {'gfx': (ns, capacity)}, 'stamp': timestamp,
            'holders': {(pid, start): 'app'}, 'shared': False}


def one(client):
    return {client['id']: client}


class Parse(unittest.TestCase):
    def test_require_exact_card_and_real_client(self):
        data = gpu.parse_fdinfo(fdinfo(), PCI)
        self.assertEqual(data['id'], 'amdgpu:' + PCI + ':11')
        self.assertEqual(data['engines'], {'gfx': (100, 1)})
        self.assertEqual(data['resident'], 10 * 1024)
        for text in [fdinfo(pci=OTHER), fdinfo(client='-1'),
                     fdinfo().replace('drm-pdev:', 'arbitrary:'), fdinfo().replace('drm-driver:', 'other:'),
                     fdinfo().replace('drm-client-id:', 'other:'), fdinfo() + 'drm-client-id: 12\n']:
            self.assertIsNone(gpu.parse_fdinfo(text, PCI))

    def test_memory_is_resident_not_allocated_and_units_are_exact(self):
        data = gpu.parse_fdinfo(fdinfo(ns=None, resident='2 MiB'), PCI)
        self.assertEqual(data['resident'], 2 * 1048576)
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(ns=None, resident=None) + 'drm-total-vram: 10 MiB\n', PCI))
        data = gpu.parse_fdinfo(fdinfo(ns=None, resident=None) + 'drm-memory-vram: 17 KiB\n', PCI)
        self.assertEqual(data['resident'], 17 * 1024)
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(ns=None, resident=None).replace('amdgpu', 'nouveau')
                                           + 'drm-memory-vram: 17 KiB\n', PCI))
        data = gpu.parse_fdinfo(fdinfo(ns=None) + 'drm-memory-vram: 17 KiB\n', PCI)
        self.assertEqual(data['resident'], 10 * 1024)
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(ns=None, resident='3 MB'), PCI))
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(resident='99999999999999999999 MiB'), PCI))

    def test_counters_and_capacity(self):
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(capacity=0), PCI))
        self.assertIsNone(gpu.parse_fdinfo(fdinfo(ns=-1), PCI))
        self.assertIsNone(gpu.parse_fdinfo(fdinfo().replace('100 ns', '100 cycles'), PCI))
        value = gpu.parse_fdinfo(fdinfo().replace('drm-engine-capacity-gfx: 1\n', ''), PCI)
        self.assertEqual(value['engines']['gfx'], (100, 1))


class History(unittest.TestCase):
    def test_warm_then_busy_engine_rate_not_device_percent(self):
        old = client_record(1000, mem=None, capacity=2)
        result, retained = gpu.report('card2', one(old), {}, False, 1)
        self.assertEqual(result['status'], 'warming')
        self.assertEqual(result['rows'][0]['busy'], [])
        new = client_record(1_500_001_000, mem=None, capacity=2, timestamp=2_000_000_000)
        result, _ = gpu.report('card2', one(new), retained, False, 2)
        self.assertEqual(result['status'], 'ready')
        self.assertEqual(result['rows'][0]['busy'], [{'engine': 'gfx', 'msPerSecond': 1500.0}])
        self.assertEqual(result['deviceId'], 'card2')

    def test_pid_reuse_or_different_holder_never_gets_old_delta(self):
        old = client_record(1000)
        new = client_record(50_001_000, start='201', timestamp=2_000_000_000)
        result, _ = gpu.report('card2', one(new), one(old), False, 1)
        self.assertEqual(result['rows'][0]['busy'], [])
        self.assertTrue(result['partial'])

    def test_regression_high_water_and_bad_interval_not_falsely_clamped(self):
        old = client_record(400_000_000)
        new = client_record(100_000_000, timestamp=2_000_000_000)
        result, retained = gpu.report('card2', one(new), one(old), False, 1)
        self.assertEqual(result['rows'][0]['busy'][0]['msPerSecond'], 0)
        self.assertEqual(retained[new['id']]['engines']['gfx'][0], 400_000_000)
        newest = client_record(500_000_000, timestamp=3_000_000_000)
        result, _ = gpu.report('card2', one(newest), retained, False, 2)
        self.assertEqual(result['rows'][0]['busy'][0]['msPerSecond'], 100)
        bad = client_record(5_000_000_000, timestamp=3_000_000_000)
        result, _ = gpu.report('card2', one(bad), retained, False, 2)
        self.assertTrue(result['partial'])
        self.assertEqual(result['rows'][0]['busy'], [])

    def test_bound_and_order(self):
        many = {}
        for i in range(gpu.MAX_ROWS + 4):
            row = client_record(100, mem=i)
            row['id'] = str(i)
            many[row['id']] = row
        result, _ = gpu.report('card2', many, {}, False, 2)
        self.assertTrue(result['partial'])
        self.assertEqual(len(result['rows']), gpu.MAX_ROWS)
        self.assertEqual(result['rows'][0]['residentBytes'], gpu.MAX_ROWS + 3)
        json.dumps(result, allow_nan=False)

    def test_encoded_bound_with_worst_case_unicode_and_engines(self):
        rows = []
        for i in range(gpu.MAX_ROWS):
            rows.append({'id': str(i), 'name': '🎮' * 80, 'shared': True,
                         'holders': [{'pid': p, 'start': '1' * 20, 'name': '🚀' * 80} for p in range(gpu.MAX_HOLDERS)],
                         'busy': [{'engine': chr(97 + j) * 48, 'msPerSecond': 1000000.0} for j in range(gpu.MAX_ENGINES)],
                         'residentBytes': gpu.MAX_EXACT})
        sample = dict(gpu.empty_report('card2', '', False, 2), status='ready', rows=rows)
        self.assertLessEqual(len(gpu.encode(sample)), gpu.MAX_LINE_BYTES + 1)
        self.assertEqual(len(json.loads(gpu.encode(sample))['rows']), gpu.MAX_ROWS)
        with patch.object(gpu, 'MAX_LINE_BYTES', 300):
            smaller = json.loads(gpu.encode(sample))
            self.assertTrue(smaller['partial'])
            self.assertEqual(smaller['status'], 'unavailable')
            self.assertEqual(smaller['rows'], [])

    def test_persistent_helper_terminates_cleanly_when_reader_closes(self):
        code = (
            'import sys; sys.path.insert(0, sys.argv[1]); import pentad_resource_gpu as gpu; '
            'from unittest.mock import patch; '
            '\nclass Fake:\n def __init__(self, card): self.invalid = False; self.card = card\n'
            ' def sample(self): return gpu.empty_report(self.card, "fixture")\n'
            'with patch.object(gpu, "Sampler", Fake): sys.exit(gpu.main(["fixture", "card2"]))\n'
        )
        child = subprocess.Popen([sys.executable, '-B', '-u', '-c', code,
                                  str(Path(__file__).resolve().parents[2] / 'tools')],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            self.assertEqual(json.loads(child.stdout.readline())['deviceId'], 'card2')
            child.stdout.close()
            self.assertEqual(child.wait(timeout=4), 0)
            self.assertEqual(child.stderr.read(), b'')
        finally:
            if child.poll() is None:
                child.terminate(); child.wait(timeout=4)
            child.stdout.close(); child.stderr.close()


class FakeLinux(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.sysfs = self.root / 'sys' / 'class' / 'drm'
        self.sysfs.mkdir(parents=True)
        self.pci_bus = self.root / 'bus' / 'pci'
        self.pci_bus.mkdir(parents=True)
        self.proc = self.root / 'proc'
        self.proc.mkdir()
        self.card2 = self.make_card('card2', PCI, '/dev/null', 'renderD129', '/dev/zero')
        self.make_card('card3', OTHER, '/dev/full', 'renderD130', '/dev/random')

    def make_card(self, card, pci, node, render, render_node):
        path = self.root / 'devices' / pci
        drm = path / 'drm'
        drm.mkdir(parents=True)
        (path / 'subsystem').symlink_to(self.pci_bus)
        for name, dev in [(card, node), (render, render_node)]:
            folder = drm / name
            folder.mkdir()
            (folder / 'device').symlink_to(path)
            rdev = os.stat(dev).st_rdev
            (folder / 'dev').write_text(f'{os.major(rdev)}:{os.minor(rdev)}\n')
            (self.sysfs / name).symlink_to(folder)
        return path

    def pid(self, pid, start=501):
        folder = self.proc / str(pid)
        folder.mkdir()
        (folder / 'fd').mkdir()
        (folder / 'fdinfo').mkdir()
        (folder / 'stat').write_text(process(pid, start))
        return folder

    def add_fd(self, folder, fd, path, text):
        (folder / 'fd' / str(fd)).symlink_to(path)
        (folder / 'fdinfo' / str(fd)).write_text(text)

    def test_exact_card_render_and_shared_client_not_double_counted(self):
        p1, p2 = self.pid(30), self.pid(31)
        self.add_fd(p1, 3, '/dev/null', fdinfo())
        self.add_fd(p1, 4, '/dev/zero', fdinfo())
        self.add_fd(p2, 5, '/dev/zero', fdinfo())
        self.add_fd(p2, 6, '/dev/full', fdinfo(client='12', pci=OTHER))
        self.add_fd(p2, 7, '/dev/random', fdinfo(client='13', pci=PCI))
        self.add_fd(p2, 8, '/dev/zero', fdinfo(client='14', pci=OTHER))
        sampler = gpu.Sampler('card2', self.sysfs, self.proc)
        result = sampler.sample()
        self.assertEqual(result['status'], 'ready')
        self.assertTrue(result['partial'])  # selected devno but mismatched PCI
        self.assertEqual(len(result['rows']), 1)
        row = result['rows'][0]
        self.assertTrue(row['shared'])
        self.assertEqual(row['name'], 'Shared DRM client')
        self.assertEqual([holder['pid'] for holder in row['holders']], [30, 31])
        self.assertEqual(row['residentBytes'], 10 * 1024)
        self.assertEqual(row['holders'][0]['start'], '501')
        self.assertEqual(row['holders'][0]['name'], 'client ) app')

    def test_hotplug_and_missing_pci_never_retargets(self):
        sampler = gpu.Sampler('card2', self.sysfs, self.proc)
        self.assertIsNotNone(sampler.identity)
        node = self.sysfs / 'card2'
        node.unlink()
        node.symlink_to(self.card2.parent / OTHER / 'drm' / 'card3')
        self.assertEqual(sampler.sample()['reason'], 'device-changed')
        node.unlink()
        node.symlink_to(self.card2 / 'drm' / 'card2')
        self.assertEqual(sampler.sample()['status'], 'unavailable')
        (self.card2 / 'subsystem').unlink()
        self.assertIsNone(gpu.card_identity('card2', self.sysfs))

    def test_inaccessible_race_or_budget_flagged_partial(self):
        p1, p2 = self.pid(30), self.pid(31)
        self.add_fd(p1, 3, '/dev/null', fdinfo())
        self.add_fd(p2, 3, '/dev/null', fdinfo(client='12'))
        identity = gpu.card_identity('card2', self.sysfs)
        original = gpu.proc_identity
        def race(pid, path):
            result = original(pid, path)
            if pid == 31:
                (p2 / 'stat').write_text(process(31, int(result[0][1]) + 1))
            return result
        with patch.object(gpu, 'proc_identity', race):
            clients, partial = gpu.discover(identity, self.proc)
        self.assertTrue(partial)
        self.assertEqual(set(clients), {'amdgpu:' + PCI + ':11'})
        with patch.object(gpu, 'MAX_PIDS', 1):
            _, partial = gpu.discover(identity, self.proc)
        self.assertTrue(partial)
        (p2 / 'fdinfo' / '3').unlink()
        _, partial = gpu.discover(identity, self.proc)
        self.assertTrue(partial)

    def test_no_fake_data_when_none_observed(self):
        self.assertEqual(gpu.Sampler('card9', self.sysfs, self.proc).sample()['status'], 'unavailable')
        result = gpu.Sampler('card2', self.sysfs, self.proc).sample()
        self.assertEqual(result['status'], 'unavailable')
        self.assertEqual(result['rows'], [])


if __name__ == '__main__':
    unittest.main()
