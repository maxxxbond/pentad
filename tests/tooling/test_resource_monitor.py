"""Synthetic proc snapshots; never need root, real workloads or sleeps."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('pentad_resource_monitor', ROOT / 'tools/pentad_resource_monitor.py')
monitor = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = monitor
SPEC.loader.exec_module(monitor)


class Fixture:
    def __init__(self, path):
        self.root = Path(path)
        (self.root / 'net').mkdir()
        self.now = 10.0
        self.wall = 100.0
        self.indexes = {'eth0': 2, 'lo': 1}
        self.sampler = monitor.Sampler(self.root, page_size=4096,
                                       monotonic=lambda: self.now, wall=lambda: self.wall,
                                       ifindex=lambda name: self.indexes.get(name))
        self.cpu((100, 50, 25, 1000, 100, 10, 5, 0), guest=20)
        self.memory(1000, 400)
        self.net({'eth0': (500, 300), 'lo': (400, 400)})

    def cpu(self, ticks, guest=20):
        (self.root / 'stat').write_text('cpu ' + ' '.join(map(str, (*ticks, guest, 0))) + '\n')

    def memory(self, total, available):
        (self.root / 'meminfo').write_text(f'MemTotal: {total} kB\nMemAvailable: {available} kB\n')

    def net(self, interfaces):
        lines = ['Inter-| Receive | Transmit', ' face |bytes packets etc']
        for name, (rx, tx) in interfaces.items():
            lines.append(f'{name}: ' + ' '.join(map(str, (rx, *([0] * 7), tx, *([0] * 7)))))
        (self.root / 'net/dev').write_text('\n'.join(lines) + '\n')

    def process(self, pid, ticks, start=23, pages=10, name='process', scope=None, exe=None):
        directory = self.root / str(pid)
        directory.mkdir(exist_ok=True)
        fields = ['S'] + ['0'] * 25
        fields[11], fields[12], fields[19], fields[21] = str(ticks), '0', str(start), str(pages)
        (directory / 'stat').write_text(f'{pid} ({name}) ' + ' '.join(fields) + '\n')
        (directory / 'cgroup').write_text('0::/' + (scope or 'user.slice/session.scope') + '\n')
        symlink = directory / 'exe'
        if symlink.is_symlink():
            symlink.unlink()
        if exe is not None:
            symlink.symlink_to(exe)

    def sample(self):
        return self.sampler.sample()

    def advance(self, ticks=(150, 50, 45, 1220, 110, 10, 5, 0)):
        self.now += 2
        self.wall += 2
        self.cpu(ticks, guest=40)


class SamplerTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.f = Fixture(self.directory.name)

    def test_warmup_and_all_cpu_capacity_guest_not_double_counted(self):
        self.f.process(15, 100)
        first = self.f.sample()
        self.assertEqual(first['cpu']['status'], 'warming')
        self.assertIsNone(first['cpu']['used'])
        self.assertEqual(first['cpu']['groups'], [])
        self.f.advance()
        self.f.process(15, 145)
        second = self.f.sample()['cpu']
        # Aggregate ticks 300, 70 busy, 230 idle including iowait. Process 45.
        self.assertAlmostEqual(second['used'], 100 * 70 / 300)
        self.assertAlmostEqual(second['idle'], 100 * 230 / 300)
        self.assertAlmostEqual(second['groups'][0]['cpu'], 15)
        self.assertAlmostEqual(second['unattributed'], 100 * 25 / 300)
        self.assertAlmostEqual(second['idle'] + second['unattributed'] + sum(g['cpu'] for g in second['groups']), 100)

    def test_pid_reuse_never_attributes_previous_lifetime(self):
        self.f.process(15, 100, start=23)
        self.f.sample()
        self.f.advance()
        self.f.process(15, 145, start=24)
        cpu = self.f.sample()['cpu']
        self.assertEqual(cpu['groups'], [])
        self.assertEqual(cpu['used'], cpu['unattributed'])

    def test_nonatomic_accounting_uses_residual_not_rescaling(self):
        self.f.process(15, 10)
        self.f.sample()
        self.f.advance()
        self.f.process(15, 90)  # 80 > 70 observed busy ticks
        cpu = self.f.sample()['cpu']
        self.assertEqual(cpu['status'], 'ready')
        self.assertEqual(cpu['attributionStatus'], 'inconsistent-sample')
        self.assertEqual(cpu['groups'], [])
        self.assertEqual(cpu['used'], cpu['unattributed'])

    def test_counter_reset_rewarms_and_does_not_invent_zero_cpu(self):
        self.f.sample()
        self.f.advance((5, 0, 0, 10, 0, 0, 0, 0))
        sample = self.f.sample()['cpu']
        self.assertEqual(sample['status'], 'warming')
        self.assertIsNone(sample['used'])

    def test_scope_and_same_executable_aggregation_without_fuzzy_comm(self):
        with tempfile.TemporaryDirectory() as binaries:
            a = Path(binaries, 'A'); a.mkdir(); binary_a = a / 'same'; binary_a.touch()
            b = Path(binaries, 'B'); b.mkdir(); binary_b = b / 'same'; binary_b.touch()
            scope = 'user.slice/app.slice/app-gnome-org.foo.Editor-8765.scope'
            for pid, kwargs in [(15, {'scope': scope}), (17, {'scope': scope}),
                                (19, {'exe': binary_a}), (21, {'exe': binary_a}),
                                (23, {'exe': binary_b}), (25, {}), (27, {})]:
                self.f.process(pid, 10, name='same', **kwargs)
            self.f.sample()
            self.f.advance()
            for pid, kwargs in [(15, {'scope': scope}), (17, {'scope': scope}),
                                (19, {'exe': binary_a}), (21, {'exe': binary_a}),
                                (23, {'exe': binary_b}), (25, {}), (27, {})]:
                self.f.process(pid, 20, name='same', **kwargs)
            sample = self.f.sample()
            groups = sample['cpu']['groups']
            self.assertEqual(sorted(g['count'] for g in groups), [1, 1, 1, 2, 2])
            app_group = next(g for g in groups if g['kind'] == 'scope')
            self.assertEqual(app_group['name'], 'org.foo.Editor')
            self.assertEqual({r['pid'] for r in app_group['processes']}, {15, 17})
            self.assertNotIn(binaries, json.dumps(sample))

    def test_scope_parse_once_per_distinct_text_per_scan(self):
        scope = 'app.slice/app-fixture-1234.scope'
        self.f.process(15, 1, scope=scope)
        self.f.process(17, 1, scope=scope)
        with patch.object(monitor, '_scope_from_text', wraps=monitor._scope_from_text) as parse, \
                patch.object(monitor, '_read', wraps=monitor._read) as read:
            first, complete = monitor.read_processes(self.f.root, 4096)
            self.assertTrue(complete)
            self.assertEqual(parse.call_count, 1)
            self.assertEqual(sum(call.args[0].name == 'cgroup' for call in read.call_args_list), 2)
            self.f.process(15, 2, scope='app.slice/app-other-1234.scope')
            second, complete = monitor.read_processes(self.f.root, 4096)
            self.assertTrue(complete)
            self.assertEqual(parse.call_count, 3)
            self.assertNotEqual(first['15:23'].group, second['15:23'].group)
            self.assertEqual(first['17:23'].group, second['17:23'].group)

    def test_scope_cache_bounded_without_suppressing_reads(self):
        cache = {}
        for pid in range(10, 15):
            self.f.process(pid, 1, scope=f'app.slice/app-fixture-{pid}.scope')
        with patch.object(monitor, 'MAX_SCOPE_CACHE_ENTRIES', 2):
            for pid in range(10, 15):
                value = monitor._scope(self.f.root / str(pid), cache)
                self.assertIsNotNone(value)
            self.assertEqual(len(cache), 2)
        with patch.object(monitor, 'MAX_SCOPE_CACHE_CHARS', 1):
            uncached = {}
            value = monitor._scope(self.f.root / '10', uncached)
            self.assertIsNotNone(value)
            self.assertEqual(uncached, {})

    def test_moved_scope_cannot_claim_old_work(self):
        self.f.process(15, 1, scope='app.slice/app-foo-9876.scope')
        self.f.sample()
        self.f.advance()
        self.f.process(15, 21, scope='app.slice/app-bar-9876.scope')
        self.assertEqual(self.f.sample()['cpu']['groups'], [])

    def test_ram_resident_bytes_and_available_memory_are_independent(self):
        self.f.process(15, 0, pages=3)
        self.f.process(17, 0, pages=7)
        ram = self.f.sample()['ram']
        self.assertEqual(ram['totalBytes'], 1000 * 1024)
        self.assertEqual(ram['availableBytes'], 400 * 1024)
        self.assertEqual([r['rssBytes'] for r in ram['processes']], [7 * 4096, 3 * 4096])
        (self.f.root / 'meminfo').write_text('MemTotal: 1000 kB\n')
        unavailable = self.f.sample()['ram']
        self.assertIsNone(unavailable['availableBytes'])
        self.assertEqual(unavailable['status'], 'unavailable')
        self.assertEqual(len(unavailable['processes']), 2)

    def test_network_interfaces_rates_and_reset(self):
        first = self.f.sample()['network']
        self.assertEqual(first['status'], 'warming')
        self.assertTrue(all(r['rxBytesPerSecond'] is None for r in first['interfaces']))
        self.f.advance(); self.f.net({'eth0': (700, 500), 'lo': (1400, 1400)})
        second = self.f.sample()['network']
        self.assertEqual(second['status'], 'ready')
        self.assertEqual([r['rxBytesPerSecond'] for r in second['interfaces']], [100, 500])
        self.assertEqual([r['txBytesPerSecond'] for r in second['interfaces']], [100, 500])
        self.f.advance(); self.f.net({'eth0': (42, 42), 'lo': (2400, 2400)})
        self.assertIsNone(self.f.sample()['network']['interfaces'][0]['rxBytesPerSecond'])

    def test_same_network_name_new_ifindex_does_not_reuse_counter(self):
        first = self.f.sample()['network']['interfaces'][0]
        self.f.advance(); self.f.net({'eth0': (700, 500)})
        self.f.indexes['eth0'] = 7
        current = self.f.sample()['network']['interfaces'][0]
        self.assertNotEqual(first['id'], current['id'])
        self.assertIsNone(current['rxBytesPerSecond'])

    def test_interface_replaced_while_reading_counters_marks_partial(self):
        self.f.sample()
        self.f.advance(); self.f.net({'eth0': (700, 500)})
        identities = iter([2, 7])
        self.f.sampler.ifindex = lambda name: next(identities)
        changed = self.f.sample()['network']
        self.assertTrue(changed['truncated'])
        self.assertIsNone(changed['interfaces'][0]['rxBytesPerSecond'])
        self.f.sampler.ifindex = lambda name: 7
        self.f.advance(); self.f.net({'eth0': (900, 600)})
        self.assertIsNone(self.f.sample()['network']['interfaces'][0]['rxBytesPerSecond'])

    def test_bounds_and_residual_after_group_truncation(self):
        for pid in range(10, 50):
            self.f.process(pid, 0, name='A'*100)
        self.f.sample(); self.f.advance()
        for pid in range(10, 50):
            self.f.process(pid, 1, name='A'*100)
        with patch.object(monitor, 'MAX_GROUPS', 4), patch.object(monitor, 'MAX_RAM_ROWS', 5):
            data = self.f.sample()
            cpu, ram = data['cpu'], data['ram']
            self.assertEqual(len(cpu['groups']), 4)
            self.assertAlmostEqual(cpu['unattributed'], 100 * 66 / 300)
            self.assertTrue(cpu['truncated'])
            self.assertEqual(len(ram['processes']), 5)
            self.assertTrue(ram['truncated'])
            self.assertTrue(all(len(r['name']) <= 64 for r in ram['processes']))

    def test_group_total_includes_members_beyond_drill_row_bound(self):
        scope = 'app.slice/app-org.foo-1234.scope'
        for pid in range(10, 40):
            self.f.process(pid, 0, scope=scope)
        self.f.sample(); self.f.advance()
        for pid in range(10, 40):
            self.f.process(pid, 2, scope=scope)
        cpu = self.f.sample()['cpu']
        group = cpu['groups'][0]
        self.assertEqual(group['count'], 30)
        self.assertAlmostEqual(group['cpu'], 20)
        self.assertEqual(len(group['processes']), monitor.MAX_GROUP_ROWS)
        self.assertAlmostEqual(cpu['unattributed'], 10 / 300 * 100)
        self.assertTrue(cpu['truncated'])

    def test_scan_bounds_and_missing_proc_report_unavailable(self):
        for pid in range(10, 15):
            self.f.process(pid, 1)
        with patch.object(monitor, 'MAX_PIDS', 2):
            processes, complete = monitor.read_processes(self.f.root, 4096)
            self.assertLessEqual(len(processes), 2)
            self.assertFalse(complete)
        times = iter([0.0, monitor.MAX_SCAN_SECONDS + 0.1])
        processes, complete = monitor.read_processes(self.f.root, 4096, clock=lambda: next(times))
        self.assertEqual(processes, {})
        self.assertFalse(complete)
        (self.f.root / 'stat').unlink()
        (self.f.root / 'net/dev').unlink()
        self.assertEqual(self.f.sample()['cpu']['status'], 'unavailable')
        self.assertEqual(self.f.sample()['network']['status'], 'unavailable')

    def test_stat_parsing_parentheses_plain_names_and_protocol(self):
        self.f.process(15, 1, name='a)\n\x1b\u202e(b')
        row = self.f.sample()['ram']['processes'][0]
        self.assertEqual(row['name'], 'a)   (b')
        encoded = monitor.encode(self.f.sample())
        self.assertEqual(encoded.count(b'\n'), 1)
        self.assertEqual(json.loads(encoded)['version'], 1)
        self.assertLess(len(encoded), monitor.MAX_LINE_BYTES)

    def test_encoded_bound_with_worst_case_unicode_names(self):
        data = self.f.sample()
        name = '\U0001f600' * monitor.MAX_NAME
        row = {'id': '12345:12345', 'pid': 12345, 'name': name, 'cpu': 0.1, 'rssBytes': 4096}
        data['cpu'].update(status='ready', used=70, idle=30, unattributed=30,
                           groups=[{'id': f'group:{i}', 'name': name, 'kind': 'scope',
                                    'cpu': 2.5, 'count': monitor.MAX_GROUP_ROWS,
                                    'processes': [row] * monitor.MAX_GROUP_ROWS}
                                   for i in range(monitor.MAX_GROUPS)])
        data['ram']['processes'] = [dict(row, groupId='group:1', groupName=name)] * monitor.MAX_RAM_ROWS
        data['network']['interfaces'] = [{'id': f'if:{i}', 'name': name, 'rxBytesPerSecond': 1,
                                          'txBytesPerSecond': 2} for i in range(monitor.MAX_INTERFACES)]
        self.assertLessEqual(len(monitor.encode(data)), monitor.MAX_LINE_BYTES + 1)
        with patch.object(monitor, 'MAX_LINE_BYTES', 1024):
            encoded = monitor.encode(data)
        self.assertLessEqual(len(encoded), 1025)
        bounded = json.loads(encoded)
        self.assertEqual(bounded['cpu']['groups'], [])
        self.assertEqual(bounded['cpu']['unattributed'], 70)
        self.assertEqual(bounded['cpu']['attributionStatus'], 'oversized-sample')
        self.assertTrue(bounded['ram']['truncated'])
        self.assertTrue(bounded['network']['truncated'])

    def test_pipe_closure_terminates_without_error(self):
        child = subprocess.Popen([sys.executable, '-B', str(ROOT / 'tools/pentad_resource_monitor.py')],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            first = child.stdout.readline()
            self.assertEqual(json.loads(first)['version'], 1)
            child.stdout.close()
            self.assertEqual(child.wait(timeout=4), 0)
            self.assertEqual(child.stderr.read(), b'')
        finally:
            if child.poll() is None:
                child.terminate(); child.wait(timeout=4)
            child.stdout.close(); child.stderr.close()


if __name__ == '__main__':
    unittest.main()
