#!/usr/bin/env python3
"""Whether this PC meets what Easy Anti-Cheat for Linux (version 2) asks of it, and the next step towards it.

Fortnite and other games protected by Easy Anti-Cheat Linux v2 check how the PC started: UEFI Secure
Boot on, a TPM 2.0 chip, the IOMMU, kernel lockdown, enforced module signatures, kexec switched off,
and a kernel signed with a key Epic trusts. A PC that misses one of these closes the game at start
with little explanation; this helper names what is missing in plain words.

Everything here is read from /sys and /proc as an ordinary user. Whether the kernel's signature is
one Epic trusts cannot be read without root; on Arch-based systems the stock kernel is not signed
at all, so a kernel without "eac" in its release is reported as the likely cause there.

  pentad_anticheat.py            a short report
  pentad_anticheat.py --json     {"ready": bool|null, "checks": [{"id", "state", "label", "detail"}],
                                 "setup": {"stage": str, "needs": [check id]} | null}
  pentad_anticheat.py setup      opens a terminal running CachyOS's `eac-setup` and waits until it closes
  pentad_anticheat.py restart    restarts once into the Easy Anti-Cheat kernel (`eac-setup boot`)
  pentad_anticheat.py firmware   restarts into the firmware settings
                                 (all three print {"ok": bool, "reason"?: "unavailable"|"no-terminal"|"failed"})

The report only reads. CachyOS ships `eac-setup`, which enrols its key, installs its signed kernel and
adds a boot entry for it; `setup` and `restart` hand over to it, and it asks before each change. `stage`
is what the person does next there, null where `eac-setup` is not installed:

  legacy       the PC started without UEFI; nothing can be set up from here
  firmware     the TPM or the IOMMU is off in the firmware settings (`needs` says which)
  setup-mode   the firmware has to be put into Setup Mode before eac-setup can add the key
  setup        run eac-setup
  secure-boot  everything is installed; turn Secure Boot on in the firmware settings
  restart      restart into the Easy Anti-Cheat kernel
  ready        this is that kernel, and nothing is missing
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import ssl
import subprocess
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # appended so the standard library wins
from pentad_i18n import Text  # noqa: E402
from pentad_stores import terminal_command  # noqa: E402

EFI_GLOBAL = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
# Distributions whose own kernel is not signed with a key Easy Anti-Cheat accepts.
ARCH_FAMILY = frozenset({"arch", "endeavouros", "manjaro", "garuda", "artix", "omarchy"})
# Kernels built and signed for Easy Anti-Cheat carry this in their release (CachyOS's linux-cachyos-eac).
EAC_KERNEL_MARK = "eac"
EAC_SETUP = "usr/bin/eac-setup"
EAC_CA = "usr/share/cachyos-eac/cachyos-eac-ca.crt"
# eac-setup writes this menu entry in one of its last steps, so it marks a finished run.
EAC_DONE = "usr/local/share/applications/cachyos-eac-boot.desktop"
SBCTL_KEY = "var/lib/sbctl/keys/db/db.key"
# The firmware's list of allowed keys (db) lives under the image security GUID.
DB_VARIABLE = "sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f"
GUIDE = "https://github.com/maxxxbond/pentad/blob/main/docs/games/fortnite.md"


def read(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return None


def efi_flag(root: Path, name: str) -> int | None:
    """A one-byte UEFI variable (4 bytes of attributes, then the value); None when it cannot be read."""
    try:
        data = (root / "sys/firmware/efi/efivars" / f"{name}-{EFI_GLOBAL}").read_bytes()
    except OSError:
        return None
    return data[4] if len(data) >= 5 else None


def os_ids(root: Path) -> set[str]:
    text = read(root / "etc/os-release") or ""
    fields = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    return set(f"{fields.get('ID', '')} {fields.get('ID_LIKE', '')}".replace('"', "").split())


def kernel_release(root: Path) -> str:
    return read(root / "proc/sys/kernel/osrelease") or ""


def eac_kernel(root: Path) -> bool:
    return EAC_KERNEL_MARK in kernel_release(root).split("-")


def firmware_iommu(root: Path) -> bool:
    """Whether the firmware offers an IOMMU: it has a DMAR (Intel) or IVRS (AMD) table. An ordinary
    kernel leaves Intel's switched off, which says nothing about the firmware settings."""
    try:
        return any(table.name.startswith(("DMAR", "IVRS")) for table in (root / "sys/firmware/acpi/tables").iterdir())
    except OSError:
        return False


def checks(root: Path = Path("/")) -> list[dict]:
    """Each requirement as {"id", "state": "ok"|"missing"|"unknown"}; labels are added by `describe`."""
    found = []

    def add(key: str, state: bool | None) -> None:
        found.append({"id": key, "state": "ok" if state else "unknown" if state is None else "missing"})

    uefi = (root / "sys/firmware/efi").is_dir()
    add("uefi", uefi)
    secure, setup = (efi_flag(root, "SecureBoot"), efi_flag(root, "SetupMode")) if uefi else (None, None)
    if not uefi:
        add("secure-boot", False)
    elif secure is None:
        add("secure-boot", None)
    else:
        add("secure-boot", secure == 1 and setup != 1)
    version = read(root / "sys/class/tpm/tpm0/tpm_version_major")
    add("tpm", version == "2" if version is not None else (False if not (root / "sys/class/tpm").is_dir() else None))
    iommu = root / "sys/class/iommu"
    try:
        active = any(iommu.iterdir())
    except OSError:
        active = False
    arch = bool(os_ids(root) & ARCH_FAMILY)
    # On Arch the Easy Anti-Cheat kernel is still to be started, and it switches the IOMMU on itself.
    add("iommu", active or (arch and not eac_kernel(root) and firmware_iommu(root)))
    lockdown = read(root / "sys/kernel/security/lockdown")
    add("lockdown", None if lockdown is None else ("[integrity]" in lockdown or "[confidentiality]" in lockdown))
    enforce = read(root / "sys/module/module/parameters/sig_enforce")
    add("module-signatures", None if enforce is None else enforce.upper() in ("Y", "1"))
    kexec = read(root / "proc/sys/kernel/kexec_load_disabled")
    add("kexec", None if kexec is None else kexec == "1")
    release = kernel_release(root)
    if arch:
        add("kernel", eac_kernel(root) if release else None)
    return found


def ca_enrolled(root: Path) -> bool | None:
    """Whether the firmware's db holds CachyOS's certificate; None when either cannot be read."""
    try:
        certificate = ssl.PEM_cert_to_DER_cert((root / EAC_CA).read_text(encoding="ascii").strip())
    except (OSError, ValueError):
        return None
    try:
        return certificate in (root / DB_VARIABLE).read_bytes()
    except FileNotFoundError:
        return False  # no db at all: Setup Mode
    except OSError:
        return None


def has_sbctl_keys(root: Path) -> bool:
    """Whether sbctl made keys here. Its folder may be closed to ordinary users; then assume it did,
    since eac-setup looks for itself and stops with the reason when it did not."""
    try:
        os.stat(root / SBCTL_KEY)
    except PermissionError:
        return True
    except OSError:
        return False
    return True


def setup_stage(found: list[dict], root: Path = Path("/")) -> dict | None:
    """The next step with CachyOS's eac-setup, or None where it is not installed."""
    if not (root / EAC_SETUP).is_file():
        return None
    missing = {check["id"] for check in found if check["state"] == "missing"}
    needs = [key for key in ("tpm", "iommu") if key in missing]

    def stage(name: str) -> dict:
        return {"stage": name, "needs": needs if name == "firmware" else []}

    if "uefi" in missing:
        return stage("legacy")
    if needs:
        return stage("firmware")
    if not missing and eac_kernel(root):
        return stage("ready")
    setup_mode = efi_flag(root, "SetupMode") == 1
    enrolled = ca_enrolled(root)
    if setup_mode or enrolled is False or not (root / EAC_DONE).is_file():
        # eac-setup needs Setup Mode, or keys made with sbctl to sign the change with.
        return stage("setup" if setup_mode or enrolled or has_sbctl_keys(root) else "setup-mode")
    if "secure-boot" in missing:
        return stage("secure-boot")
    return stage("restart")


LABELS = {
    "uefi": ("Started with UEFI",
             "This PC started in the old BIOS (legacy) mode. Secure Boot needs UEFI mode, which is set in the firmware settings."),
    "secure-boot": ("Secure Boot",
                    "Secure Boot is off. Turn it on in the firmware settings (often under Boot or Security), with the keys of your system enrolled first."),
    "tpm": ("TPM 2.0 chip",
            "No TPM 2.0 found. Turn on the TPM in the firmware settings (often called fTPM, PTT or Security Device)."),
    "iommu": ("IOMMU",
              "The IOMMU is off. Turn on IOMMU, VT-d or AMD-Vi in the firmware settings."),
    "lockdown": ("Kernel lockdown",
                 "The kernel runs without lockdown. A kernel made for Easy Anti-Cheat switches it on."),
    "module-signatures": ("Signed kernel modules only",
                          "The kernel loads unsigned modules. A kernel made for Easy Anti-Cheat refuses them."),
    "kexec": ("kexec switched off",
              "kexec is allowed. A kernel made for Easy Anti-Cheat switches it off."),
    "kernel": ("Kernel signed for Easy Anti-Cheat",
               "This kernel ({release}) is not signed with a key Epic trusts. On Arch, games with Easy Anti-Cheat need CachyOS's EAC kernel, started straight from the firmware."),
}


def describe(found: list[dict], text: Text, root: Path = Path("/")) -> list[dict]:
    release = kernel_release(root) or "?"
    described = []
    for check in found:
        label, detail = LABELS[check["id"]]
        described.append(dict(check, label=text(label),
                              detail=text(detail, release=release) if check["state"] == "missing" else ""))
    return described


def ready(found: list[dict]) -> bool | None:
    """False when something is surely missing, None when something could not be read, else True."""
    states = [check["state"] for check in found]
    return False if "missing" in states else None if "unknown" in states else True


def report(found: list[dict], text: Text) -> str:
    words = {"ok": text("ok"), "missing": text("missing"), "unknown": text("unknown")}
    lines = [text("Easy Anti-Cheat for Linux (Fortnite)")]
    for check in found:
        lines.append(f"  {words[check['state']]:<9}{check['label']}")
        if check["detail"]:
            lines.append(f"           {check['detail']}")
    state = ready(found)
    lines.append("")
    lines.append(text("Ready: games with Easy Anti-Cheat can start.") if state
                 else text("Not ready. Step by step: {guide}", guide=GUIDE) if state is False
                 else text("Some parts could not be read. Step by step: {guide}", guide=GUIDE))
    return "\n".join(lines) + "\n"


CLOSE = '"$@"; status=$?; echo; read -r -p "Press Enter to close" _; exit $status'


def act(action: str, env, root: Path = Path("/"), runner=None) -> dict:
    """Runs one step. Every command is fixed; the password is asked by sudo in the terminal or by polkit."""
    run = runner or (lambda argv: subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                                 stderr=subprocess.DEVNULL, check=False).returncode)
    path = env.get("PATH", os.defpath)
    if action == "firmware":
        command = ["systemctl", "reboot", "--firmware-setup"]
    elif not (root / EAC_SETUP).is_file():
        return {"ok": False, "reason": "unavailable"}
    elif action == "restart":
        command = ["pkexec", "/" + EAC_SETUP, "boot"]
    else:
        command = terminal_command(env, ["bash", "-c", CLOSE, "pentad-eac", "sudo", "/" + EAC_SETUP])
        if not command:
            return {"ok": False, "reason": "no-terminal"}
    if not shutil.which(command[0], path=path):
        return {"ok": False, "reason": "unavailable"}
    try:
        code = run(command)
    except OSError:
        return {"ok": False, "reason": "failed"}
    # A terminal's exit code says nothing about eac-setup; the checks are read again afterwards.
    return {"ok": True} if code == 0 or action == "setup" else {"ok": False, "reason": "failed"}


def main(argv=None, env=None, root: Path = Path("/")) -> int:
    parser = argparse.ArgumentParser(description="Check what Easy Anti-Cheat for Linux needs, and take the next step.")
    parser.add_argument("action", nargs="?", choices=("setup", "restart", "firmware"),
                        help="take one step of the setup; without it, only check")
    parser.add_argument("--json", action="store_true", help="print the checks as JSON, for the shell")
    args = parser.parse_args(argv)
    env = os.environ if env is None else env
    if args.action:
        sys.stdout.write(json.dumps(act(args.action, env, root)) + "\n")
        return 0
    text = Text.from_env(env)
    found = describe(checks(root), text, root)
    if args.json:
        json.dump({"ready": ready(found), "guide": GUIDE, "checks": found, "setup": setup_stage(found, root)}, sys.stdout, ensure_ascii=False)
        sys.stdout.write("\n")
    else:
        sys.stdout.write(report(found, text))
    return 0


if __name__ == "__main__":
    sys.exit(main())
