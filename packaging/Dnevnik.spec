# -*- mode: python ; coding: utf-8 -*-

from pathlib import Path
import platform
import runpy
import sys

root = Path(SPECPATH).parent
name = "Dnevnik"
version = runpy.run_path(root / "cash_ledger" / "__init__.py")["__version__"]
resources = [(str(path), "cash_ledger") for path in sorted((root / "cash_ledger").glob("*.qml"))]
resources.extend((str(root / "cash_ledger" / filename), "cash_ledger")
                 for filename in ("en.json", "dnevnik.png"))

analysis = Analysis(
    [str(root / "packaging" / "entry.py")],
    pathex=[str(root)],
    datas=resources,
    hiddenimports=["PySide6.QtQuick"],
)
archive = PYZ(analysis.pure)
executable = EXE(
    archive, analysis.scripts, [], exclude_binaries=True,
    name=name, console=False, upx=False,
    icon=str(root / "packaging" / "dnevnik.ico") if sys.platform == "win32" else None,
    target_arch=platform.machine() if sys.platform == "darwin" else None,
)
bundle = COLLECT(executable, analysis.binaries, analysis.datas, name=name, upx=False)

if sys.platform == "darwin":
    app = BUNDLE(
        bundle,
        name=name + ".app",
        icon=str(root / "packaging" / "dnevnik.icns"),
        bundle_identifier="app.dnevnik.desktop",
        version=version,
        info_plist={"CFBundleName": "Дневник", "CFBundleDisplayName": "Дневник", "CFBundleVersion": version},
    )
