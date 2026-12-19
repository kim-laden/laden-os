#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs only the extra edition packages not already present on the ISO.
# Never reinstalls or downgrades packages already in the target system.

import libcalamares
from libcalamares.utils import target_env_call, target_env_process_output


def pretty_name():
    return "Installing edition packages"


def _collect_packages(ops):
    seen = set()
    pkgs = []
    for entry in ops or []:
        if not isinstance(entry, dict):
            continue
        for key in ("install", "try_install"):
            items = entry.get(key)
            if not items:
                continue
            for item in items:
                name = item.get("package") if isinstance(item, dict) else item
                if isinstance(name, str) and name and name not in seen:
                    seen.add(name)
                    pkgs.append(name)
    return pkgs


def run():
    ops = libcalamares.globalstorage.value("packageOperations")
    wanted = _collect_packages(ops)
    if not wanted:
        libcalamares.utils.debug("laden-editions: no edition packages requested")
        return None

    missing = []
    for pkg in wanted:
        rc = target_env_call(["pacman", "-Q", pkg])
        if rc == 0:
            libcalamares.utils.debug(f"laden-editions: {pkg} already installed, skipping")
        else:
            missing.append(pkg)

    if not missing:
        libcalamares.utils.debug("laden-editions: all edition packages already installed")
        return None

    if not libcalamares.globalstorage.value("hasInternet"):
        libcalamares.utils.debug(
            f"laden-editions: offline, skipping extra packages: {' '.join(missing)}"
        )
        return None

    libcalamares.job.setprogress(0.2)
    target_env_process_output(["pacman", "-Sy", "--noconfirm"])
    libcalamares.job.setprogress(0.4)
    cmd = [
        "pacman", "-S", "--noconfirm", "--noprogressbar",
        "--needed", "--disable-download-timeout",
    ] + missing
    target_env_process_output(cmd)
    libcalamares.job.setprogress(1.0)
    return None
