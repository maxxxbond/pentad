import base64
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_anticheat as anticheat

GLOBAL = anticheat.EFI_GLOBAL
DER = bytes(range(48)) * 4
PEM = '-----BEGIN CERTIFICATE-----\n' + base64.encodebytes(DER).decode() + '-----END CERTIFICATE-----\n'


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

    def test_intels_iommu_is_judged_by_the_firmware_until_the_eac_kernel_runs(self):
        self.system(kernel='6.18.1-2-cachyos', os_id='cachyos')
        (self.root / 'sys/class/iommu/ivhd0/x').unlink()
        (self.root / 'sys/class/iommu/ivhd0').rmdir()
        self.assertEqual(self.states()['iommu'], 'missing')
        self.write('sys/firmware/acpi/tables/DMAR', '')
        self.assertEqual(self.states()['iommu'], 'ok')
        self.write('proc/sys/kernel/osrelease', '6.18.1-2-cachyos-eac\n')
        self.assertEqual(self.states()['iommu'], 'missing')


class SetupStageTest(AnticheatTest):
    def cachyos(self, enrolled=False, done=False, **values):
        self.system(**dict(dict(os_id='cachyos', kernel='6.18.1-2-cachyos', lockdown='[none] integrity confidentiality'), **values))
        self.write(anticheat.EAC_SETUP, '#!/bin/bash\n')
        self.write(anticheat.EAC_CA, PEM)
        self.write(anticheat.DB_VARIABLE, b'\x27\0\0\0' + b'other' + (DER if enrolled else b''))
        if done:
            self.write(anticheat.EAC_DONE, '[Desktop Entry]\n')

    def stage(self):
        return anticheat.setup_stage(anticheat.checks(self.root), self.root)

    def test_nothing_is_offered_without_eac_setup(self):
        self.system(kernel='6.18.67-1-lts')
        self.assertIsNone(self.stage())
        self.assertEqual(anticheat.act('setup', {'PATH': '/usr/bin'}, self.root), {'ok': False, 'reason': 'unavailable'})

    def test_the_steps_in_order(self):
        self.cachyos(secure=0)
        self.write('sys/class/tpm/tpm0/tpm_version_major', '1\n')
        self.assertEqual(self.stage(), {'stage': 'firmware', 'needs': ['tpm']})
        self.cachyos(secure=0)
        self.assertEqual(self.stage()['stage'], 'setup-mode')
        self.cachyos(secure=0, setup=1)
        self.assertEqual(self.stage()['stage'], 'setup')
        self.cachyos(secure=0, enrolled=True)
        self.assertEqual(self.stage()['stage'], 'setup', 'an interrupted run is continued')
        self.cachyos(secure=0, enrolled=True, done=True)
        self.assertEqual(self.stage()['stage'], 'secure-boot')
        self.cachyos(enrolled=True, done=True)
        self.assertEqual(self.stage()['stage'], 'restart')
        self.cachyos(enrolled=True, done=True, kernel='6.18.1-2-cachyos-eac')
        self.assertEqual(self.stage()['stage'], 'restart', 'started from the wrong menu entry, without lockdown')
        self.cachyos(enrolled=True, done=True, kernel='6.18.1-2-cachyos-eac', lockdown='none [integrity] confidentiality')
        self.assertEqual(self.stage()['stage'], 'ready')

    def test_own_sbctl_keys_need_no_setup_mode_and_reset_keys_start_over(self):
        self.cachyos()
        self.assertEqual(self.stage()['stage'], 'setup-mode')
        self.write(anticheat.SBCTL_KEY, 'key')
        self.assertEqual(self.stage()['stage'], 'setup')
        self.cachyos(done=True)
        self.assertEqual(self.stage()['stage'], 'setup', 'the firmware lost the key after a finished setup')

    def test_legacy_boot_has_no_step(self):
        self.write('etc/os-release', 'ID=cachyos\nID_LIKE=arch\n')
        self.write(anticheat.EAC_SETUP, '')
        self.assertEqual(self.stage()['stage'], 'legacy')

    def test_the_commands_are_fixed_and_a_refused_restart_is_reported(self):
        self.cachyos()
        folder = self.root / 'bin'
        for name in ('kitty', 'pkexec', 'systemctl'):
            self.write(f'bin/{name}', '#!/bin/sh\n')
            os.chmod(folder / name, 0o755)
        env, ran = {'PATH': str(folder)}, []
        self.assertEqual(anticheat.act('setup', env, self.root, lambda argv: ran.append(argv) or 1), {'ok': True})
        self.assertEqual(ran[0][:2], ['kitty', '--'])
        self.assertEqual(ran[0][-2:], ['sudo', '/usr/bin/eac-setup'])
        self.assertEqual(anticheat.act('restart', env, self.root, lambda argv: ran.append(argv) or 126), {'ok': False, 'reason': 'failed'})
        self.assertEqual(ran[1], ['pkexec', '/usr/bin/eac-setup', 'boot'])
        self.assertEqual(anticheat.act('firmware', env, self.root, lambda argv: ran.append(argv) or 0), {'ok': True})
        self.assertEqual(ran[2], ['systemctl', 'reboot', '--firmware-setup'])


if __name__ == '__main__':
    unittest.main()
