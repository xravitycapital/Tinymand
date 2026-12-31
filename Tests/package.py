"""Build both small, reproducible downloads from a closed list of synthetic files."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
downloads = root / "Downloads"
downloads.mkdir(exist_ok=True)
common = ["START.html","GUIDE.txt","Weekly.tinymandkit","Input/01-food.csv","Input/02-travel.csv","Input/03-other.csv","Try/04-more.csv"]
manifest = []
for osname,script in [("Mac","Weekly.sh"),("Windows","Weekly.ps1")]:
    package = downloads / f"Tinymand-Weekly-CSV-{osname}.zip"
    files = {name:root/"Common"/name for name in common}
    files.update({script:root/osname/script,"LICENSE.txt":root/"LICENSE"})
    with ZipFile(package, "w", compression=ZIP_DEFLATED, compresslevel=9) as archive:
        for name in ["","Input/","Reports/","Try/"] + list(files):
            z=ZipInfo("Weekly CSV/"+name, (2026,12,31,10,0,0))
            z.create_system=3
            if z.is_dir():
                z.external_attr=(0o40755 << 16) | 0x10
                archive.writestr(z,b"")
                continue
            assert files[name].is_file() and not files[name].is_symlink()
            data=files[name].read_bytes()
            assert not any(x in data for x in [b'/Users/', b'/Volumes/', b'PRIVATE KEY', b'github_pat_', b'ghp_', b'AppData',b'\\Users\\'])
            z.external_attr=(0o100755 if name=="Weekly.sh" else 0o100644) << 16
            archive.writestr(z,data,compress_type=ZIP_DEFLATED,compresslevel=9)
    with ZipFile(package) as check:
        assert not check.testzip()
        for name,src in files.items():
            assert check.read("Weekly CSV/"+name)==src.read_bytes()
    manifest.append(sha256(package.read_bytes()).hexdigest()+"  "+package.name)
(downloads/"SHA256.txt").write_bytes(("\n".join(manifest)+"\n").encode())
print("\n".join(manifest))
