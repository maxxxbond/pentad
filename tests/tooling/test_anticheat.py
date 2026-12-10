import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_anticheat as anticheat

GLOBAL = anticheat.EFI_GLOBAL


class AnticheatTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def write(self, path, content):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, bytes):
            target.write_bytes(content)
        else:
            target.write_text(content)

    def system(self, secure=1, setup=0, os_id='endeavouros', like='arch', kernel='6.18.1-1-cachyos-eac', lockdown='none [integrity] confidentiality'):
        self.write(f'sys/firmware/efi/efivars/SecureBoot-{GLOBAL}', bytes([6, 0, 0, 0, secure]))
        self.write(f'sys/firmware/efi/efivars/SetupMode-{GLOBAL}', bytes([6, 0, 0, 0, setup]))
        self.write('sys/class/tpm/tpm0/tpm_version_major', '2\n')
        self.write('sys/class/iommu/ivhd0/x', '')
        self.write('sys/kernel/security/lockdown', lockdown + '\n')
        self.write('sys/module/module/parameters/sig_enforce', 'Y\n')
        self.write('proc/sys/kernel/kexec_load_disabled', '1\n')
        self.write('proc/sys/kernel/osrelease', kernel + '\n')
        self.write('etc/os-release', f'ID={os_id}\nID_LIKE={like}\n')

    def states(self):
        return {check['id']: check['state'] for check in anticheat.checks(self.root)}

    def test_a_ready_pc_passes_every_check(self):
        self.system()
        self.assertTrue(all(state == 'ok' for state in self.states().values()))
        self.assertIs(anticheat.ready(anticheat.checks(self.root)), True)

    def test_secure_boot_off_or_in_setup_mode_is_missing(self):
        self.system(secure=0)
        self.assertEqual(self.states()['secure-boot'], 'missing')
        self.system(secure=1, setup=1)
        self.assertEqual(self.states()['secure-boot'], 'missing')

    def test_the_stock_arch_kernel_is_named_as_the_cause(self):
        self.system(kernel='6.18.67-1-lts', lockdown='[none] integrity confidentiality')
        states = self.states()
        self.assertEqual(states['kernel'], 'missing')
        self.assertEqual(states['lockdown'], 'missing')
        found = anticheat.describe(anticheat.checks(self.root), anticheat.Text.from_env({}), self.root)
        detail = next(check['detail'] for check in found if check['id'] == 'kernel')
        self.assertIn('6.18.67-1-lts', detail)

    def test_other_distributions_are_not_judged_by_kernel_name(self):
        self.system(os_id='fedora', like='', kernel='6.18.1-200.fc43.x86_64')
        self.assertNotIn('kernel', self.states())

    def test_legacy_bios_and_unreadable_parts(self):
        self.write('etc/os-release', 'ID=ubuntu\n')
        states = self.states()
        self.assertEqual(states['uefi'], 'missing')
        self.assertEqual(states['secure-boot'], 'missing')
        self.assertEqual(states['lockdown'], 'unknown')
        self.assertIs(anticheat.ready(anticheat.checks(self.root)), False)

    def test_json_names_only_what_is_missing(self):
        self.system(secure=0)
        out = io.StringIO()
        sys_stdout, sys.stdout = sys.stdout, out
        try:
            anticheat.main(['--json'], env={}, root=self.root)
        finally:
            sys.stdout = sys_stdout
        data = json.loads(out.getvalue())
        self.assertIs(data['ready'], False)
        details = {check['id']: check['detail'] for check in data['checks']}
        self.assertIn('Secure Boot is off', details['secure-boot'])
        self.assertEqual(details['tpm'], '')


if __name__ == '__main__':
    unittest.main()
