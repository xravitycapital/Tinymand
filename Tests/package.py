"""Build the FileSort sample archives from the reviewed, fixed example files."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

base=Path(__file__).resolve().parents[1]
src=base/'FileSort'
folder=base/'Downloads'
folder.mkdir(exist_ok=True)
files=['START.html','GUIDE.txt','rules.txt','FileSort.tinymandkit',
       'Input/01-notes.txt','Input/02-plan.md','Input/03-fares.csv','Input/04-lunch.csv','Input/05-weekly.png',
       'Try/06-extra.txt','Try/rules.txt']
def entries(osname):
    assert osname in ('Mac','Windows')
    script='FileSort.sh' if osname=='Mac' else 'FileSort.ps1'
    return {**{name:src/'Common'/name for name in files}, script:src/osname/script, 'LICENSE.txt':base/'LICENSE'}
def build():
    lines=[]
    for osname in ['Mac','Windows']:
        target=folder/('Tinymand-FileSort-'+osname+'.zip')
        manifest=entries(osname)
        with ZipFile(target,'w') as z:
            for name in ['','Input/','Reports/','Try/']+list(manifest):
                entry=ZipInfo('FileSort/'+name,(2026,12,31,11,0,0))
                entry.create_system=3
                if entry.is_dir():
                    entry.external_attr=(0o40755<<16)|0x10
                    z.writestr(entry,b'')
                else:
                    file=manifest[name]
                    assert file.is_file() and not file.is_symlink()
                    entry.external_attr=(0o100755 if name=='FileSort.sh' else 0o100644)<<16
                    z.writestr(entry,file.read_bytes(),compress_type=ZIP_DEFLATED,compresslevel=9)
        with ZipFile(target) as z:
            assert not z.testzip()
            for item,file in manifest.items():assert z.read('FileSort/'+item)==file.read_bytes()
        lines.append(sha256(target.read_bytes()).hexdigest()+'  '+target.name)
    (folder/'SHA256.txt').write_bytes(('\n'.join(lines)+'\n').encode())
    print('\n'.join(lines))
if __name__=='__main__':build()
