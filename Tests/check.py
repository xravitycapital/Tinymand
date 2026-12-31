"""Black-box tests using only copies of the public sample, never the user's folders."""
import csv
import json
import os
import platform
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

BASE = Path(__file__).resolve().parents[1]
WINDOWS = platform.system() == "Windows"
OS = "Windows" if WINDOWS else "Mac"
SCRIPT = "Weekly.ps1" if WINDOWS else "Weekly.sh"
CHECKS = []

def check(ok, name):
    if not ok:
        raise AssertionError(name)
    CHECKS.append(name)
    print(f"PASS {len(CHECKS)} {name}")


def write(path, rows):
    with path.open("w", encoding="utf-8-sig", newline="") as f:
        csv.writer(f).writerows(rows)


def unpack(work):
    archive = BASE / "Downloads" / f"Tinymand-Weekly-CSV-{OS}.zip"
    if archive.is_file():
        with zipfile.ZipFile(archive) as z:
            assert z.testzip() is None
        if WINDOWS:
            # A pwsh-hosted CI may put PowerShell 7 modules ahead of Desktop's built-ins.
            subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
                "$ErrorActionPreference = 'Stop'; "
                "Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Archive/Microsoft.PowerShell.Archive.psd1'); "
                "Expand-Archive -LiteralPath $env:DEMO_ZIP -DestinationPath $env:DEMO_FOLDER"],
                env={**os.environ, "DEMO_ZIP": str(archive), "DEMO_FOLDER": str(work)}, check=True)
        else:
            subprocess.run(["/usr/bin/ditto", "-xk", str(archive), str(work)], check=True)
        home = work / "Weekly CSV"
        check((home/SCRIPT).read_bytes() == (BASE/OS/SCRIPT).read_bytes(), "packaged script matches published source")
        check((home/"Reports").is_dir() and not list((home/"Reports").iterdir()), "empty reports folder after extraction")
    else:
        home = work / "Weekly CSV"
        shutil.copytree(BASE/"Common", home)
        shutil.copy2(BASE/OS/SCRIPT, home)
        (home/"Reports").mkdir(exist_ok=True)
    check(json.loads((home/"Weekly.tinymandkit").read_text(encoding="utf-8"))["scripts"] == {}, "key has no embedded script or trust")
    return home


def verify(work):
    home = unpack(work/"中文 示例")
    script = home / SCRIPT
    inbox = home / "Input"
    folder = home / "Reports"
    out = folder / "weekly.csv"
    receipt = work / "result"
    cmd = (["powershell.exe","-NoProfile","-NonInteractive","-File",str(script)] if WINDOWS else [str(script)])
    inputs = {x.name:x.read_bytes() for x in inbox.iterdir()}

    def run(expected=True, dynamic=True, destination=None):
        receipt.unlink(missing_ok=True)
        env = dict(os.environ)
        for key in ["TINYMAND_RESULT_DIR","TINYMAND_RESULT_FILE"]:
            env.pop(key,None)
        if dynamic:
            env.update(TINYMAND_RESULT_DIR=str(destination or folder), TINYMAND_RESULT_FILE=str(receipt))
        p = subprocess.run(cmd, cwd=work, env=env, capture_output=True, timeout=40)
        if (p.returncode == 0) != expected:
            raise AssertionError(f"exit {p.returncode}: {p.stderr.decode('utf-8',errors='replace')[:500]}")
        if dynamic and expected:
            assert receipt.read_bytes() == b"weekly.csv\n"
        else:
            assert not receipt.exists()

    run()
    sample = (BASE/"Tests"/"expected.csv").read_bytes()
    check(sample == out.read_bytes(), "three tables, five entries, two weeks, Sunday boundary and year change")
    check(inputs == {x.name:x.read_bytes() for x in inbox.iterdir()}, "source files unchanged")
    before = out.stat().st_mtime_ns
    run()
    check(out.stat().st_mtime_ns == before and not (folder/"History").exists(), "rerun leaves original and modification time intact")
    run(False, destination=work)
    check(out.read_bytes() == sample and not (work/"weekly.csv").exists(), "wrong output selection refused")
    (inbox/"subfolder").mkdir()
    (inbox/"subfolder"/"nested.csv").write_text("ignored")
    (inbox/"~$office.csv").write_text("ignored")
    (inbox/".hidden.csv").write_text("ignored")
    run(dynamic=False)
    check(out.read_bytes() == sample, "manual run from an unrelated working directory ignores hidden and nested files")
    add = inbox/"04-补充.csv"
    write(add,[["日期","项目","金额"],["2026-12-29",'书, "Note"','10.00']])
    run()
    current = out.read_bytes()
    check(current == sample.replace(b"2,43.00",b"3,53.00"), "new entry updates only the corresponding week")
    previous=list((folder/"History").glob("weekly-*.csv"))
    check(len(previous)==1 and previous[0].read_bytes()==sample, "previous report was preserved")
    write(add,[["date","item","amount"],["2026-12-29","=not_a_formula","-0.10"],["2026-12-29","中文\n两行","0.20"]])
    run()
    current = out.read_bytes()
    check(current == sample.replace(b"2,43.00",b"4,43.10") and b"formula" not in current, "exact cents, refund, multiline field, free text excluded")
    add.write_text("date,item,amount\n2024-02-29,kit,0.01\n",encoding="utf-8")
    run()
    current = out.read_bytes()
    check(b"2024-02-26,2024-03-03,1,0.01\r\n" in current, "UTF-8 without BOM and leap day")
    for name,bad in [
        ("invalid date","date,item,amount\n2025-02-29,milk,1"),
        ("missing column","date,item,amount\n2026-01-03,5"),
        ("empty amount","date,item,amount\n2026-01-03,lunch,"),
        ("ambiguous comma","date,item,amount\n2026-01-03,cake,\"12,25\""),
        ("fractional cent","date,item,amount\n2026-01-03,x,1.234"),
        ("currency","date,item,amount\n2026-01-03,x,$9.95"),
        ("bad quote",'date,item,amount\n2026-01-03,"open,1'),
        ("blank table","date,item,amount\n"),
        ("column order","date,amount,item\n2026-01-03,2,x"),
        ("formula in amount","date,item,amount\n2026-01-03,x,=1+1")]:
        add.write_bytes(bad.encode("utf-8"))
        run(False)
        check(current == out.read_bytes(), name+" fails without changing previous output")
    add.write_bytes(b"date,item,amount\n2026-01-03,\xff,2\n")
    run(False)
    check(out.read_bytes()==current,"invalid UTF-8 refused")
    add.unlink()
    out.write_bytes(b"handwritten")
    run(False)
    check(out.read_bytes()==b"handwritten","unrelated output is protected")
    out.unlink()
    for x in inbox.glob("*.csv"):
        x.unlink()
    run(False)
    check(not out.exists(),"empty input does not make a zero report")
    for n in range(51):
        (inbox/f"{n}.csv").write_bytes(inputs["01-food.csv"])
    run(False)
    check(not out.exists(),"over 50 files refused")
    if not WINDOWS:
        for x in inbox.glob("*.csv"):
            x.unlink()
        (inbox/"link.csv").symlink_to(BASE/"Common/Input/01-food.csv")
        run(False)
        check(not out.exists(),"input symlink refused")
    print(f"Verified {len(CHECKS)} checks on {OS}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="weekly-test-") as d:
        verify(Path(d).resolve())
