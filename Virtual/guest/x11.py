"""XInput2 seats for a private Xvfb instance. One X client per seat."""
import ctypes as c
import subprocess,re,time,os
from PIL import Image

P,I,U,L,D,B=c.c_void_p,c.c_int,c.c_uint,c.c_ulong,c.c_double,c.c_char_p
by=c.byref
x=c.CDLL('libX11.so.6')
xi=c.CDLL('libXi.so.6')
xt=c.CDLL('libXtst.so.6')

def fn(l,name,restype,*args):
    f=getattr(l,name)
    f.restype=restype; f.argtypes=list(args)
    return f

Open=fn(x,'XOpenDisplay',P,B)
Root=fn(x,'XDefaultRootWindow',L,P)
Flush=fn(x,'XFlush',I,P)
Sync=fn(x,'XSync',I,P,I)
Free=fn(x,'XFree',I,P)
SetPointer=fn(xi,'XISetClientPointer',I,P,L,I)
QueryPointer=fn(x,'XQueryPointer',I,P,L,P,P,P,P,P,P,P)
SetFocus=fn(xi,'XISetFocus',I,P,I,L,L)
GetFocus=fn(xi,'XIGetFocus',I,P,I,P)
Keycode=fn(x,'XKeysymToKeycode',c.c_ubyte,P,L)
Keysym=fn(x,'XStringToKeysym',L,B)
Motion=fn(xt,'XTestFakeMotionEvent',I,P,I,I,I,L)
Button=fn(xt,'XTestFakeButtonEvent',I,P,U,I,L)
Key=fn(xt,'XTestFakeKeyEvent',I,P,U,I,L)
class XImage(c.Structure):
    _fields_=[('width',I),('height',I),('xoffset',I),('format',I),('data',P),('order',I),('unit',I),
              ('bit_order',I),('pad',I),('depth',I),('stride',I),('bits',I)]
GetImage=fn(x,'XGetImage',c.POINTER(XImage),P,L,I,I,U,U,L,I)
Destroy=fn(x,'XDestroyImage',I,c.POINTER(XImage))
class Error(c.Structure):
    _fields_=[('type',I),('dpy',P),('resource',L),('serial',L),('error',c.c_ubyte),('request',c.c_ubyte),('minor',c.c_ubyte)]
@c.CFUNCTYPE(I,P,c.POINTER(Error))
def error_handler(_,e):
    print('X11 error',e.contents.error,e.contents.request,e.contents.minor,flush=True)
    return 0
fn(x,'XSetErrorHandler',P,P)(error_handler)
def readscreen(display,root,width,height):
    img=GetImage(display,root,0,0,width,height,0xffffffff,2)
    if not img:raise RuntimeError('no image')
    try:
        data=img.contents
        if data.bits!=32 or data.stride!=width*4:raise ValueError('unsupported depth')
        return Image.frombytes('RGB',(width,height),c.string_at(data.data,data.stride*height),'raw','BGRX')
    finally:Destroy(img)

class Seat:
    def __init__(self,number):
        label='Virtual core' if number==0 else 'Room'+str(number)
        if number:subprocess.run(['xinput','create-master',label],check=True,stderr=subprocess.DEVNULL)
        self.pointer,self.keyboard=[int(subprocess.check_output(['xinput','list','--id-only',label+' '+d])) for d in ('pointer','keyboard')]
        self.d=Open(None)
        self.root=Root(self.d)
        SetPointer(self.d,0,self.pointer)
        Sync(self.d,0)
        self.pressed=False
    def position(self):
        d=self.d
        root,child,rx,ry,wx,wy,mask=L(),L(),I(),I(),I(),I(),U()
        QueryPointer(d,self.root,by(root),by(child),by(rx),by(ry),by(wx),by(wy),by(mask))
        return rx.value,ry.value,child.value,mask.value
    def focus(self,w):
        SetFocus(self.d,self.keyboard,w,0)
        Flush(self.d)
    def where(self):
        out=L()
        GetFocus(self.d,self.keyboard,by(out))
        return out.value
    def move(self,x,y):
        Motion(self.d,0,x,y,0)
        Flush(self.d)
    def click(self,down):
        Button(self.d,1,int(down),0)
        Flush(self.d)
        self.pressed=down
    def key(self,sym,down):
        code=Keycode(self.d,sym)
        if code: Key(self.d,code,int(down),0)
        Flush(self.d)
