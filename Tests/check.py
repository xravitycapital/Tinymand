"""Check only disposable copies of the examples, never a real user folder."""
import os
import json
import platform
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

ROOT=Path(__file__).resolve().parents[1]
WIN=platform.system()=='Windows'
OSNAME='Windows' if WIN else 'Mac'
EXT='ps1' if WIN else 'sh'
CASES=[('FileSort','index.txt','06-extra.txt')]
checks=[]

def check(value,tag):
    if not value: raise AssertionError(tag)
    checks.append(tag)
    print('OK',len(checks),tag,flush=True)

def report(title,text):
    return ('小令 Tinymand · '+title+'\n'+text.strip()+'\n').replace('\n','\r\n').encode('utf-8-sig')

def read(path):return path.read_text(encoding='utf-8-sig')
def expected(name,second):
    if name=='FileSort':
        count='6' if second else '5'
        more='Sorted/Documents/06-extra.txt\n' if second else ''
        return report('文件分类整理 / Sort copies','文件数 / Files  '+count+'\n\nSorted/Documents/01-notes.txt\nSorted/Documents/02-plan.md\n'+more+'Sorted/Pictures/05-weekly.png\nSorted/Tables/03-fares.csv\nSorted/Tables/04-lunch.csv')

def demo(temp,name,output,extra):
    work=temp/('中文 test '+name)
    files=ROOT/name
    archive=ROOT/'Downloads'/('Tinymand-'+name+'-'+OSNAME+'.zip')
    folder=work/name
    script=folder/(name+'.'+EXT)
    if archive.exists():
        with zipfile.ZipFile(archive) as z:assert not z.testzip()
        if WIN:
            subprocess.run(['powershell.exe','-NoProfile','-NonInteractive','-Command',
             "$ErrorActionPreference='Stop'; Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Archive/Microsoft.PowerShell.Archive.psd1'); Expand-Archive -LiteralPath $env:CASE_ZIP -DestinationPath $env:CASE_DIR"],
             env={**os.environ,'CASE_ZIP':str(archive),'CASE_DIR':str(work)},check=True)
        else:
            work.mkdir()
            subprocess.run(['/usr/bin/ditto','-xk',str(archive),str(work)],check=True)
        check((folder/'Reports').is_dir() and not list((folder/'Reports').iterdir()),name+' extracted cleanly')
        check(script.read_bytes()==(files/OSNAME/script.name).read_bytes() and (folder/'START.html').is_file(),name+' packaged script and guide')
    else:
        shutil.copytree(files/'Common',folder)
        shutil.copy2(files/OSNAME/script.name,script)
        (folder/'Reports').mkdir(exist_ok=True)
    kit=json.loads((folder/(name+'.tinymandkit')).read_bytes())
    check(not kit['scripts'] and len(kit['layout']['keys'])==1 and kit['layout']['keys'][0]['mode']=='managed',name+' key only')
    inp=folder/'Input';dest=folder/'Reports';out=dest/output;receipt=temp/'receipt'
    cmd=['powershell.exe','-NoProfile','-NonInteractive','-File',str(script)] if WIN else [str(script)]
    def run(good=True,reporting=True,wrong=False):
        receipt.unlink(missing_ok=True)
        env=dict(os.environ)
        for key in ['TINYMAND_RESULT_FILE','TINYMAND_RESULT_DIR']:env.pop(key,None)
        if reporting:env.update(TINYMAND_RESULT_DIR=str(work if wrong else dest),TINYMAND_RESULT_FILE=str(receipt))
        x=subprocess.run(cmd,env=env,cwd=temp,capture_output=True,timeout=35)
        if (x.returncode==0)!=good:
            raise AssertionError((name,x.returncode,x.stderr[:530]))
        if good and reporting:assert receipt.read_bytes()==(output+'\n').encode()
        else:assert not receipt.exists()
    def snapshot():return {x.name:x.read_bytes() for x in inp.iterdir() if x.is_file()}
    original=snapshot()
    run(False,wrong=True)
    check(not out.exists(),name+' refuses unrelated output directory')
    run()
    body=out.read_bytes()
    check(body==expected(name,False),name+' exact first report')
    check(snapshot()==original,name+' input bytes intact')
    stamp=out.stat().st_mtime_ns
    run()
    check(body==out.read_bytes() and stamp==out.stat().st_mtime_ns and not (dest/'History').exists(),name+' unchanged receipt and no extra versions')
    shutil.copyfile(folder/'Try'/extra,inp/extra)
    run()
    check(out.read_bytes()==expected(name,True),name+' updated report')
    old=list((dest/'History').glob('*.txt'))
    check(len(old)==1 and old[0].read_bytes()==body,name+' backed up prior result')
    run(reporting=False)
    check(len(list((dest/'History').glob('*.txt')))==1,name+' outside Tinymand')
    if name=='FileSort':
        rules=folder/'rules.txt'
        shutil.copyfile(folder/'Try'/'rules.txt',rules)
        run()
        check('Sorted/报表/04-lunch.csv' in read(out) and (dest/'Sorted'/'报表'/'04-lunch.csv').is_file(),'custom rule applied to real files')
        check((dest/'Sorted'/'Tables'/'04-lunch.csv').exists(),'changing rules leaves past copies intact')
        good=out.read_bytes()
        for spec in ['csv=../outside','cmd=Scripts','csv=CON','csv=before\\nCSV=after','not a rule','csv=<b>','csv=one/two']:
            rules.write_text(spec,encoding='utf-8')
            run(False)
            check(out.read_bytes()==good and not (folder/'outside').exists(),'invalid rule rejected '+spec.split('=')[0])
        rules.write_text('# defaults',encoding='utf-8')
        run()
        check(out.read_bytes()==expected(name,True),'defaults restore without rewriting sources')
        f=inp/extra
        orig=f.read_bytes()
        def copies():return [x for x in (dest/'Sorted').rglob('*') if x.is_file() and x.parent.name!='报表']
        check(len(copies())==6 and all((inp/x.name).read_bytes()==x.read_bytes() for x in copies()),'all copies intact')
        (inp/'ignore.exe').write_bytes(b'sample')
        (inp/'.hidden.txt').write_text('ignore')
        (inp/'folder').mkdir();(inp/'folder'/'x.txt').write_text('skip')
        run()
        check(len(copies())==6,'no executables, hidden or nested files')
        f.write_bytes(b'changed')
        run()
        check((dest/'Sorted'/'Documents'/extra).read_bytes()==orig and (dest/'Sorted'/'Documents'/'06-extra (2).txt').read_bytes()==b'changed','conflict gets new name')
        run()
        check(len(copies())==7,'repeat after conflict reuses identical copy')
        if not WIN:
            link=inp/'alias.txt';link.symlink_to(f)
            run(False);link.unlink()
            check(len(copies())==7,'links refused')
        for x in range(101):(inp/f'empty-{x}.txt').write_text('x')
        run(False);check(len(copies())==7,'limit reached before copy')
    out.write_bytes(b'Not my report')
    run(False)
    check(out.read_bytes()==b'Not my report',name+' unrelated preexisting file preserved')

if __name__=='__main__':
    with tempfile.TemporaryDirectory(prefix="tinymand-cases-") as root:
        for case in CASES:demo(Path(root).resolve(),*case)
    print('VERIFIED',len(checks),'checks on',OSNAME)
