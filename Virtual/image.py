"""Build an initramfs directly from verified Alpine package data. No root or extraction."""
import io,json,gzip,hashlib,struct,sys,tarfile,stat,os,pathlib,shutil
from pathlib import Path
from packages import member,sha,root,cache
output=Path(sys.argv[3] if len(sys.argv)>3 else 'vm')
output.mkdir(parents=True,exist_ok=True)

class Cpio:
    def __init__(self,out):
        self.file=gzip.GzipFile(fileobj=out,mode='wb',compresslevel=2,mtime=0,filename='')
        self.nodes=set()
    def item(self,name,data=b'',mode=stat.S_IFREG|0o644,device=(0,0),owner=0):
        name=name.strip('/')
        if not name or name in self.nodes:return
        if '..' in name.split('/'):raise ValueError(name)
        if '/' in name:self.item(name.rsplit('/',1)[0],mode=stat.S_IFDIR|0o755)
        self.nodes.add(name)
        path=name.encode()+b'\0'
        nums=[len(self.nodes),mode,owner,owner,1,0,len(data),0,0,*device,len(path),0]
        self.file.write(b'070701'+''.join('%08x'%n for n in nums).encode()+path+b'\0'*((-(110+len(path)))%4))
        self.file.write(data);self.file.write(b'\0'*((-len(data))%4))
    def link(self,n,to):self.item(n,to.encode(),stat.S_IFLNK|0o777)
    def close(self):
        self.item('TRAILER!!!')
        self.file.close()

def makeBase():
    with (output/'base.cpio.gz').open('wb') as f:
        c=Cpio(f)
        for name in ('proc','sys','dev','etc','run','var/run','var/cache','usr/bin','app','bin','sbin','lib','var/log'):
            c.item(name,mode=stat.S_IFDIR|0o755)
        for name in ('tmp','tmp/.X11-unix','var/tmp','var/lib/xkb'):
            c.item(name,mode=stat.S_IFDIR|0o1777)
        for name in ('home/guest','run/user/1000'):
            c.item(name,mode=stat.S_IFDIR|0o700,owner=1000)
        c.item('dev/console',mode=stat.S_IFCHR|0o600,device=(5,1))
        c.item('dev/null',mode=stat.S_IFCHR|0o666,device=(1,3))
        c.item('etc/passwd',b'root:x:0:0:root:/root:/bin/false\nguest:x:1000:1000:guest:/home/guest:/bin/false\n')
        c.item('etc/group',b'root:x:0:\nguest:x:1000:\n')
        c.item('etc/hosts',b'127.0.0.1 localhost twinpoint\n')
        c.item('etc/nsswitch.conf',b'hosts: files\n')
        for x in ('sh','cat','env','echo','rm','mkdir','ls','ln','sleep','mount','umount','stty','chmod','chown','hostname','poweroff','true','false','grep','sed','uname'):
            c.link('bin/'+x,'busybox')
        for item in json.loads((root/'alpine.lock.json').read_text()):
            name=item['name']
            data=(cache/(name+'.apk')).read_bytes()
            if sha(data)!=item['sha256']:raise ValueError('checksum '+name)
            _,raw,_=member(data);_,archive,_=member(raw)
            with tarfile.open(fileobj=io.BytesIO(archive),mode='r:gz') as t:
                if name=='linux-virt':
                    img=t.extractfile('boot/vmlinuz-virt').read()
                    if img[4:8]==b'zimg':
                        offset,length=struct.unpack_from('<II',img,8)
                        img=gzip.decompress(img[offset:offset+length])
                    if img[56:60]!=b'ARMd':raise ValueError('expected an ARM64 Image')
                    (output/'Image').write_bytes(img)
                    continue
                for m in t:
                    path=m.name
                    if path.startswith(('.','usr/share/man/','usr/share/doc/','etc/init.d/')):continue
                    if m.isfile() or m.islnk():c.item(path,t.extractfile(m).read(),stat.S_IFREG|(m.mode&0o777))
                    elif m.issym():c.link(path,m.linkname)
                    elif m.isdir():c.item(path,mode=stat.S_IFDIR|(m.mode&0o777))
        c.close()
def finish():
    with (output/'Guest.gz').open('wb') as out:
        with (output/'base.cpio.gz').open('rb') as f:shutil.copyfileobj(f,out)
        c=Cpio(out)
        c.item('init',(root/'init').read_bytes(),stat.S_IFREG|0o755)
        for path in sorted((root/'guest').glob('*.py')):c.item('app/'+path.name,path.read_bytes())
        c.close()
if sys.argv[1]=='all':makeBase()
finish()
print('Built guest image',output)
