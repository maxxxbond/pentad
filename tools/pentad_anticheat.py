#!/usr/bin/env python3
"""Whether this PC meets what Easy Anti-Cheat for Linux (version 2) asks of it, without changing anything.

Fortnite and other games protected by Easy Anti-Cheat Linux v2 check how the PC started: UEFI Secure
Boot on, a TPM 2.0 chip, the IOMMU, kernel lockdown, enforced module signatures, kexec switched off,
and a kernel signed with a key Epic trusts. A PC that misses one of these closes the game at start
with little explanation; this helper names what is missing in plain words.

Everything here is read from /sys and /proc as an ordinary user. Whether the kernel's signature is
one Epic trusts cannot be read without root; on Arch-based systems the stock kernel is not signed
at all, so a kernel without "eac" in its release is reported as the likely cause there.

  pentad_anticheat.py            a short report
  pentad_anticheat.py --json     {"ready": bool|null, "checks": [{"id", "state", "label", "detail"}]}
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # appended so the standard library wins
from pentad_i18n import Text  # noqa: E402

EFI_GLOBAL = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
# Distributions whose own kernel is not signed with a key Easy Anti-Cheat accepts.
ARCH_FAMILY = frozenset({"arch", "endeavouros", "manjaro", "garuda", "artix", "omarchy"})
# Kernels built and signed for Easy Anti-Cheat carry this in their release (CachyOS's linux-cachyos-eac).
EAC_KERNEL_MARK = "eac"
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
        add("iommu", any(iommu.iterdir()))
    except OSError:
        add("iommu", False)
    lockdown = read(root / "sys/kernel/security/lockdown")
    add("lockdown", None if lockdown is None else ("[integrity]" in lockdown or "[confidentiality]" in lockdown))
    enforce = read(root / "sys/module/module/parameters/sig_enforce")
    add("module-signatures", None if enforce is None else enforce.upper() in ("Y", "1"))
    kexec = read(root / "proc/sys/kernel/kexec_load_disabled")
    add("kexec", None if kexec is None else kexec == "1")
    release = kernel_release(root)
    if os_ids(root) & ARCH_FAMILY:
        add("kernel", EAC_KERNEL_MARK in release.split("-") if release else None)
    return found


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


def main(argv=None, env=None, root: Path = Path("/")) -> int:
    parser = argparse.ArgumentParser(description="Check what Easy Anti-Cheat for Linux needs, without changing anything.")
    parser.add_argument("--json", action="store_true", help="print the checks as JSON, for the shell")
    args = parser.parse_args(argv)
    text = Text.from_env(os.environ if env is None else env)
    found = describe(checks(root), text, root)
    if args.json:
        json.dump({"ready": ready(found), "guide": GUIDE, "checks": found}, sys.stdout, ensure_ascii=False)
        sys.stdout.write("\n")
    else:
        sys.stdout.write(report(found, text))
    return 0


if __name__ == "__main__":
    sys.exit(main())
