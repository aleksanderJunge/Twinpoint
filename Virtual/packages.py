"""Resolve Alpine package files for aarch64 from the two signed APK v2 indexes.
Only the explicit refresh step uses the index. The image build uses a SHA256 lock.
"""
from pathlib import Path
import sys,hashlib,zlib,tarfile,io,base64,subprocess,re,tempfile,json,concurrent.futures
branch='v3.23'
url='https://dl-cdn.alpinelinux.org/alpine/'+branch+'/'
root=Path(__file__).resolve().parent
cache=Path(sys.argv[2] if len(sys.argv)>2 else 'downloads')
cache.mkdir(exist_ok=True,parents=True)
def sha(b):return hashlib.sha256(b).hexdigest()
def filedata(b,name=None):
    t=tarfile.open(fileobj=io.BytesIO(b))
    return t.extractfile(name if name else t.next()).read()
def member(b):
    d=zlib.decompressobj(31)
    payload=d.decompress(b)
    if not d.eof:raise ValueError('truncated archive')
    return payload,d.unused_data,b[:len(b)-len(d.unused_data)]
def get(uri,path):
    if not path.is_file():
        tmp=path.with_suffix('.partial')
        subprocess.run(['curl','--proto','=https','--fail','--silent','--show-error','--retry','2','--max-time','180','-o',str(tmp),uri],check=True)
        tmp.rename(path)
    return path.read_bytes()
def resolve():
    key=cache/'alpine.rsa.pub'
    if sha(get('https://alpinelinux.org/keys/alpine-devel@lists.alpinelinux.org-616ae350.rsa.pub',key))!='d11f6b21c61b4274e182eb888883a8ba8acdbf820dcc7a6d82a7d9fc2fd2836d': raise ValueError('unexpected key')
    pkgs={};provides={}
    for repo in ['main','community']:
        sig,tar,_=member(get(url+repo+'/aarch64/APKINDEX.tar.gz',cache/(repo+'.tar.gz')))
        with tempfile.NamedTemporaryFile() as tmp:
            tmp.write(filedata(sig));tmp.flush()
            subprocess.run(['openssl','dgst','-sha1','-verify',str(key),'-signature',tmp.name],input=tar,check=True)
        for entry in filedata(tar,'APKINDEX').decode().split('\n\n'):
            row=dict(l.split(':',1) for l in entry.splitlines() if ':' in l)
            if 'P' not in row:continue
            row['repo']=repo
            pkgs[row['P']]=row
            for item in row.get('p','').split():provides.setdefault(item.split('=')[0],row['P'])
    chosen={}
    def add(name):
        if name.startswith('!'):return
        name=re.split('[~=<>]',name)[0]
        if name not in pkgs:name=provides[name]
        if name in chosen:return
        row=chosen[name]=pkgs[name]
        if name!='linux-virt':
            for dep in row.get('D','').split():add(dep)
    for name in 'linux-virt musl busybox xvfb xinput xsetroot xcalc xeyes xterm nano libxtst libxi python3 python3-tkinter py3-pillow font-dejavu font-misc-misc font-alias font-cursor-misc'.split():add(name)
    plan=[]
    for n,d in sorted(chosen.items()):
        plan.append(dict(name=n,version=d['V'],repository=d['repo'],size=int(d['S']),license=d['L'],origin=d.get('o',n),commit=d.get('c',''),digest=d['C'],url=url+d['repo']+'/aarch64/'+n+'-'+d['V']+'.apk'))
    print(len(plan),'packages',sum(p['size'] for p in plan)//1000000,'MB')
    print(' '.join(sorted(chosen)))
    (cache/'plan.json').write_text(json.dumps(plan,indent=2))
def download(item):
    b=get(item['url'],cache/(item['name']+'.apk'))
    if 'sha256' in item:
        if sha(b)!=item['sha256']:raise ValueError(item['name'])
        return
    _,raw,_=member(b)
    meta,data,block=member(raw)
    fields=filedata(meta,'.PKGINFO').decode()
    if 'Q1'+base64.b64encode(hashlib.sha1(block).digest()).decode()!=item['digest'] or 'datahash = '+sha(data) not in fields:
        raise ValueError('Bad checksum: '+item['name'])
    item['sha256']=sha(b)
if __name__=='__main__':
    if sys.argv[1]=='resolve':resolve()
    elif sys.argv[1] in ('fetch','lock'):
        lock=sys.argv[1]=='lock'
        plan=json.loads(((cache/'plan.json') if lock else (root/'alpine.lock.json')).read_text())
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            list(pool.map(download,plan))
        if lock:(root/'alpine.lock.json').write_text(json.dumps(plan,indent=2)+'\n')
        print('Verified',len(plan),'packages')
