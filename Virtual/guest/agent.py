"""Twinpoint Linux guest agent. No TCP listener. Runs unprivileged after opening hvc1."""
import sys,os,time,tty,subprocess,select,struct,json,io,base64,signal
from PIL import Image
from x11 import Seat,readscreen,Keysym,Sync
W,H=1152,720
port=os.open('/dev/hvc1',os.O_RDWR|os.O_NOCTTY)
tty.setraw(port)
os.setgroups([])
os.setgid(1000)
os.setuid(1000)
os.umask(0o077)

def send(tag,body=b''):
    data=memoryview(tag+struct.pack('!I',len(body))+body)
    while data:
        n=os.write(port,data)
        if not n:raise EOFError
        data=data[n:]
def read():
    global pending
    chunk=os.read(port,8192)
    if not chunk:raise EOFError
    pending+=chunk
    if len(pending)>65536:raise ValueError('too much input')
def receive():
    global pending
    while b'\n' not in pending:read()
    raw,pending=pending.split(b'\n',1)
    return json.loads(raw)
def spawn(command,feed=False):
    return subprocess.Popen(command,stdin=subprocess.PIPE if feed else subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL if command[0]=='Xvfb' else None,close_fds=True)
pending=b''
def setup():
    send(b'R')
    config=receive()
    mode=config['mode']
    if mode not in ('poster','desk','python','raw'):raise ValueError('mode')
    path='/app/poster.py'
    if mode in ('python','raw'):
        path='/home/guest/Shared.py'
        wanted=config['length']
        assert 0<wanted<=262144
        data=bytearray()
        while len(data)<wanted:
            send(b'C')
            data.extend(base64.b64decode(receive()['chunk'],validate=True))
        if len(data)!=wanted:raise ValueError('program')
        with open(path,'xb') as f:f.write(data)
    display=spawn(['Xvfb',':0','-screen','0',str(W)+'x'+str(H)+'x24','-nolisten','tcp','-noreset','-ac','-extension','GLX'])
    for _ in range(140):
        if os.path.exists('/tmp/.X11-unix/X0'):break
        time.sleep(.015)
    time.sleep(.08)
    seats=[Seat(i) for i in range(6)]
    for s in seats:
        s.target=0
        s.move(1,1)
    subprocess.run(['xsetroot','-solid','#1b3531'])
    if mode=='desk':
        apps=[spawn(['python3','/app/pad.py',str(i)]) for i in range(2)]
        apps.append(spawn(['xcalc','-geometry','292x432+836+144']))
        managed=None
    elif mode=='raw':
        apps=[spawn(['python3',path])]
        managed=None
    else:
        apps=[spawn(['python3','/app/seatkit.py',path],True)]
        managed=apps[0].stdin
    time.sleep(.37)
    return display,seats,apps,managed

def native_key(s,e):
    if not s.target:return
    s.focus(s.target)
    combos=[]
    key=e.get('k')
    if key=='All':combos=[(ord('a'),'Control_L')]
    elif key:combos=[(Keysym(key.encode()),'Shift_L' if e.get('shift') else '')]
    else:
        lower="1234567890-=[]\\;',./\x60"
        upper='!@#$%^&*()_+{}|:"<>?~'
        for ch in e.get('text',''):
            if ch in upper:combos.append((ord(lower[upper.index(ch)]),'Shift_L'))
            elif 'A'<=ch<='Z':combos.append((ord(ch.lower()),'Shift_L'))
            elif ' '<=ch<='~':combos.append((ord(ch),''))
    for sym,mod in combos:
        if mod:s.key(Keysym(mod.encode()),1)
        s.key(sym,1);s.key(sym,0)
        if mod:s.key(Keysym(mod.encode()),0)
def run():
    display,seats,apps,managed=setup()
    frame_time=0;last_sent=0;last_hash=None;waiting=False
    startup=time.monotonic()
    from x11 import Button,Flush
    while display.poll() is None and any(p.poll() is None for p in apps):
        now=time.monotonic()
        if now>=frame_time and (not waiting or now-last_sent>2.0):
            img=readscreen(seats[0].d,seats[0].root,W,H)
            digest=hash(img.tobytes())
            if digest!=last_hash and (last_hash is not None or now-startup>1 or any(lo!=hi for lo,hi in img.getextrema())):
                f=io.BytesIO()
                img.save(f,'JPEG',quality=86,subsampling=0)
                send(b'J',f.getvalue())
                waiting=True;last_sent=now;last_hash=digest
            frame_time=now+1/15
        delay=.04 if waiting else max(0,min(.055,frame_time-time.monotonic()))
        if b'\n' not in pending and not select.select([port],[],[],delay)[0]:continue
        e=receive()
        op=e['op']
        if op=='ack':waiting=False;continue
        if op=='quit':return
        s=seats[e['s']]
        if op in ('down','up','move','wheel'):
            s.move(e['x'],e['y'])
        if managed:
            if op=='down':s.pressed=True
            if op in ('reset','up'):s.pressed=False
            managed.write((json.dumps(e,separators=(',',':'))+'\n').encode())
            managed.flush()
        elif op=='down':
            if s.pressed:s.click(False)
            s.target=s.position()[2]
            if s.target:s.focus(s.target)
            s.click(True)
        elif op in ('up','reset'):
            if s.pressed:s.click(False)
            if op=='reset':s.target=0
        elif op=='wheel':
            b=4 if e['dir']<0 else 5
            Button(s.d,b,1,0);Button(s.d,b,0,0);Flush(s.d)
        elif op=='key':native_key(s,e)
if __name__=='__main__':
    try:run()
    except Exception:
        import traceback
        traceback.print_exc()
        send(b'E')
    else:send(b'Q')
