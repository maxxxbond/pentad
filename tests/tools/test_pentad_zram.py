import importlib.util
import io
import json
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[2] / 'tools/pentad_zram.py'
SPEC = importlib.util.spec_from_file_location('pentad_zram', MODULE)
zram = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(zram)

GIB = 1024 ** 3
SWAPS_BOTH = ('Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n'
              '/swapfile                               file\t\t8388604\t\t0\t\t-2\n'
              '/dev/zram0                              partition\t16384000\t\t1024\t\t100\n')
SWAPS_DISK = SWAPS_BOTH.splitlines(keepends=True)[0] + SWAPS_BOTH.splitlines(keepends=True)[1]


def done(stdout='', code=0, stderr=''):
    return subprocess.CompletedProcess([], code, stdout, stderr)


class FakeSystem:
    """Files under /proc, /sys and /etc, the generator binary and the programs zram changes run."""

    def __init__(self, swaps=SWAPS_BOTH, dropin='', generator=True, unit_active=True, pkexec_code=0, programs=('pkexec', 'pacman')):
        self.files = {
            '/proc/meminfo': 'MemTotal:       32768000 kB\nMemFree:  1000 kB\n',
            '/proc/swaps': swaps,
            '/sys/block/zram0/disksize': str(16 * GIB) + '\n',
            '/sys/block/zram0/mm_stat': f'{2 * GIB} {GIB // 2} {GIB // 2 + 4096} 0 {GIB} 0 0 0 0\n',
            '/sys/block/zram0/comp_algorithm': 'lzo-rle lzo lz4 [zstd]\n',
        }
        if dropin:
            self.files[zram.ZRAM_DROPIN] = dropin
        self.generator = generator
        self.unit_active = unit_active
        self.pkexec_code = pkexec_code
        self.programs = programs
        self.calls = []

    def read(self, path):
        return self.files.get(path, '')

    def exists(self, path):
        return self.generator and path in zram.GENERATORS

    def which(self, name):
        return f'/usr/bin/{name}' if name in self.programs else None

    def run(self, argv, timeout=zram.TIMEOUT):
        self.calls.append(list(argv))
        if argv[0] == 'systemctl':
            return done('active\n') if self.unit_active else done('inactive\n', 3)
        if argv[0] == 'pkexec':
            return done('', self.pkexec_code, 'error: failed to commit transaction' if self.pkexec_code else '')
        raise AssertionError(argv)

    def handle(self, request):
        with patch.object(zram, 'read', self.read), patch.object(zram, 'run', self.run), \
                patch.object(zram.os.path, 'exists', self.exists), patch.object(zram.shutil, 'which', self.which):
            return zram.handle(request)


class StatusTest(unittest.TestCase):
    def test_reads_a_running_device_that_pentad_set_up(self):
        system = FakeSystem(dropin='[zram0]\nzram-size = ram / 2\n')
        reply = system.handle({'operation': 'status'})
        self.assertEqual(reply['source'], 'pentad')
        self.assertEqual(reply['size'], 'half')
        self.assertTrue(reply['active'] and reply['diskSwap'] and reply['generator'])
        self.assertEqual(reply['ram'], 32768000 * 1024)
        self.assertEqual(reply['disksize'], 16 * GIB)
        self.assertEqual(reply['stored'], 2 * GIB)
        self.assertEqual(reply['used'], GIB // 2 + 4096)
        self.assertEqual(reply['algorithm'], 'zstd')
        self.assertFalse(any(call[0] == 'pkexec' for call in system.calls), 'a read never asks for a password')

    def test_a_distribution_default_is_the_system_and_its_size_is_matched(self):
        reply = FakeSystem().handle({'operation': 'status'})
        self.assertEqual(reply['source'], 'system')
        self.assertEqual(reply['size'], 'half')

    def test_zram_without_the_generator_unit_belongs_to_another_tool(self):
        self.assertEqual(FakeSystem(unit_active=False).handle({'operation': 'status'})['source'], 'other')
        self.assertEqual(FakeSystem(generator=False).handle({'operation': 'status'})['source'], 'other')

    def test_off_reads_as_inactive_with_no_counts(self):
        reply = FakeSystem(swaps=SWAPS_DISK, dropin='[zram0]\nzram-size = 0\n').handle({'operation': 'status'})
        self.assertFalse(reply['active'])
        self.assertEqual(reply['source'], 'pentad')
        self.assertEqual(reply['size'], '')
        self.assertEqual((reply['disksize'], reply['stored'], reply['used']), (0, 0, 0))


class ChangeTest(unittest.TestCase):
    def pkexec(self, system):
        return [call for call in system.calls if call[0] == 'pkexec']

    def test_set_runs_the_root_script_once_with_a_fixed_expression(self):
        system = FakeSystem(swaps=SWAPS_DISK)
        self.assertEqual(system.handle({'operation': 'set', 'size': 'full'}), {'ok': True})
        (call,) = self.pkexec(system)
        self.assertEqual(call[:3], ['pkexec', 'sh', '-c'])
        self.assertEqual(call[4:], ['pentad-zram', 'ram', '0'])

    def test_a_missing_generator_is_installed_in_the_same_run(self):
        system = FakeSystem(swaps=SWAPS_DISK, generator=False)
        system.handle({'operation': 'set', 'size': 'half'})
        self.assertEqual(self.pkexec(system)[0][4:], ['pentad-zram', 'ram / 2', '1'])

    def test_without_pacman_a_missing_generator_is_reported(self):
        system = FakeSystem(swaps=SWAPS_DISK, generator=False, programs=('pkexec',))
        self.assertEqual(system.handle({'operation': 'set', 'size': 'half'}), {'ok': False, 'reason': 'no-generator'})
        self.assertEqual(self.pkexec(system), [])

    def test_off_writes_size_zero(self):
        system = FakeSystem(dropin='[zram0]\nzram-size = ram / 2\n')
        self.assertEqual(system.handle({'operation': 'off'}), {'ok': True})
        self.assertEqual(self.pkexec(system)[0][4:], ['pentad-zram', '0', '0'])

    def test_zram_of_another_tool_is_left_alone(self):
        system = FakeSystem(unit_active=False)
        self.assertEqual(system.handle({'operation': 'off'})['reason'], 'not-ours')
        self.assertEqual(system.handle({'operation': 'set', 'size': 'half'})['reason'], 'not-ours')
        self.assertEqual(self.pkexec(system), [])

    def test_bad_sizes_never_reach_the_script(self):
        system = FakeSystem()
        for size in ('ram * 4', '0', None, 'HALF'):
            self.assertEqual(system.handle({'operation': 'set', 'size': size})['reason'], 'invalid-size')
        self.assertEqual(self.pkexec(system), [])

    def test_script_exit_codes_become_reasons(self):
        for code, reason in ((126, 'denied'), (127, 'denied'), (zram.EXIT_BUSY, 'busy'),
                             (zram.EXIT_INSTALL, 'install-failed'), (zram.EXIT_START, 'failed')):
            reply = FakeSystem(swaps=SWAPS_DISK, pkexec_code=code).handle({'operation': 'set', 'size': 'half'})
            self.assertEqual(reply['reason'], reason, code)

    def test_without_pkexec_nothing_can_change(self):
        system = FakeSystem(swaps=SWAPS_DISK, programs=('pacman',))
        self.assertEqual(system.handle({'operation': 'set', 'size': 'half'})['reason'], 'unavailable')


class ScriptTest(unittest.TestCase):
    def run_script(self, *args):
        return subprocess.run(['sh', '-c', zram.SCRIPT, 'pentad-zram', *args], capture_output=True, text=True, timeout=10)

    def test_the_script_refuses_any_other_size(self):
        for size in ('ram * 2', '; reboot', '$(id)', ''):
            self.assertEqual(self.run_script(size, '0').returncode, 64, size)

    def test_the_script_parses(self):
        self.assertEqual(subprocess.run(['sh', '-n', '-c', zram.SCRIPT], capture_output=True, timeout=10).returncode, 0)


class MainTest(unittest.TestCase):
    def test_bad_json_gets_a_reply(self):
        with patch('sys.stdout', new=io.StringIO()) as out, patch('sys.stdin', new=io.StringIO('nope\n')):
            zram.main(['pentad_zram.py'])
        self.assertEqual(json.loads(out.getvalue()), {'ok': False, 'reason': 'invalid-request'})

    def test_unknown_operation(self):
        self.assertEqual(zram.handle({'operation': 'format'}), {'ok': False, 'reason': 'unknown-operation'})


if __name__ == '__main__':
    unittest.main()
