"""Bundle the application on the host operating system."""

from base64 import b64encode
from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys

from PyInstaller.__main__ import run


ROOT = Path(__file__).resolve().parents[1]


def write_uninstall_payload():
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET" / "Framework64" / "v4.0.30319" / "csc.exe"
    library = ROOT / "build" / "DnevnikDataRemoval.dll"
    subprocess.run([
        str(compiler), "/nologo", "/target:library", f"/out:{library}",
        str(ROOT / "packaging" / "DnevnikDataRemoval.cs"),
    ], check=True)
    assembly = b64encode(library.read_bytes()).decode("ascii")
    script = (ROOT / "packaging" / "purge_windows_data.ps1").read_text(encoding="utf-8-sig")
    script = script.replace("# DNEVNIK_REMOVAL_ASSEMBLY",
                            f"[void][Reflection.Assembly]::Load([Convert]::FromBase64String('{assembly}'))")
    payload = script.encode("utf-16-le")
    encoded = b64encode(payload).decode("ascii")
    chunks = [f"'{encoded[index:index + 80]}'" for index in range(0, len(encoded), 80)]
    code = (
        "function UninstallDataPayload: String;\nbegin\n  Result := "
        + " +\n    ".join(chunks)
        + ";\nend;\n\n"
        + f"function UninstallDataDigest: String;\nbegin\n  Result := '{sha256(payload).hexdigest()}';\nend;\n"
    )
    (ROOT / "build" / "uninstall-data.iss").write_text(code, encoding="ascii")


if __name__ == "__main__":
    os.environ.setdefault("PYINSTALLER_CONFIG_DIR", str(ROOT / "build" / "cache"))
    run([
        "--noconfirm", "--workpath", str(ROOT / "build"), "--distpath", str(ROOT / "dist"),
        str(ROOT / "packaging" / "Dnevnik.spec"),
    ])
    if sys.platform == "win32":
        write_uninstall_payload()
        run([
            "--noconfirm", "--onefile", "--name", "DnevnikUpdateBackup",
            "--specpath", str(ROOT / "build"), "--paths", str(ROOT),
            "--workpath", str(ROOT / "build" / "update-backup"), "--distpath", str(ROOT / "dist"),
            str(ROOT / "packaging" / "backup_before_update.py"),
        ])
