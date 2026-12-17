"""Run a standard Tkinter program in an Xvfb window with virtual focus per user.

All of this code executes inside the Linux VM. The app runs once, owns its
normal widgets, and sees ordinary variable traces and button/slider commands.
"""
import os,sys,tkinter as tk,runpy,json,types
from tkinter import ttk
from dataclasses import dataclass

COLORS=['#087f72','#d75430','#7355cd','#2469ca','#b73074','#937016']
api=types.ModuleType('twinpoint')
api.seat=0
api.colors=COLORS
sys.modules['twinpoint']=api

@dataclass
class Seat:
    widget:object=None
    anchor:int=0
    caret:int=0
    marker:object=None
    grab:object=None
    x:int=0
    y:int=0

def editable(w):
    return isinstance(w,(tk.Entry,tk.Text,ttk.Entry,tk.Spinbox,ttk.Spinbox))

def active(w):
    if not w or not w.winfo_exists():return False
    if 'state' in w.keys() and str(w.cget('state')) in ('disabled','readonly'):return False
    if isinstance(w,ttk.Widget) and (w.instate(['disabled']) or w.instate(['readonly'])):return False
    return True

def get(w):
    return w.get('1.0','end-1c') if isinstance(w,tk.Text) else w.get()

def at(w,i):return '1.0 + %d chars'%i if isinstance(w,tk.Text) else i

def index(w,x,y):
    if isinstance(w,tk.Text):
        return len(w.get('1.0',w.index('@%d,%d'%(x,y))))
    n=int(w.index('@%d'%x))
    box=w.tk.call(w._w,'bbox',n)
    if box and n<len(get(w)) and x>int(box[0])+int(box[2])/2:n+=1
    return min(n,len(get(w)))

def show(w,seat):
    # Tk normally has only one flashing insert cursor. Draw an extra
    # non-focusable caret per seat, including two editing the same field.
    if not active(w):return
    n=len(get(w));seat.caret=min(n,max(0,seat.caret))
    seat.anchor=min(n,max(0,seat.anchor))
    i=at(w,seat.caret)
    a,b=sorted((seat.anchor,seat.caret))
    if isinstance(w,tk.Text):
        w.tag_remove('sel','1.0','end')
        if a!=b:w.tag_add('sel',at(w,a),at(w,b))
        w.mark_set('insert',i);w.see(i)
    else:
        w.icursor(i)
        w.selection_clear()
        if a!=b:w.selection_range(a,b)
        if n and (seat.caret<n*w.xview()[0] or seat.caret>=n*w.xview()[1]):w.xview(i)
    refresh(w)

def refresh(w):
    if not active(w):return
    w.update_idletasks()
    n=len(get(w))
    for who,s in enumerate(seats):
        if s.widget is not w:continue
        seatpos=min(n,s.caret)
        if not s.marker or not s.marker.winfo_exists():
            s.marker=tk.Frame(w,takefocus=False,bg=COLORS[who],borderwidth=0,highlightthickness=0)
            s.marker._twin_caret=True
        if isinstance(w,tk.Text):
            box=w.bbox(at(w,seatpos))
            if not box:s.marker.place_forget();continue
            x,y,_,h=box
        else:
            box=w.tk.call(w._w,'bbox',max(0,min(seatpos,n-1)))
            if box:
                x,y,dx,h=map(int,box)
                if seatpos>=n and n:x+=dx
            else:x,y,h=6,5,w.winfo_height()-10
        s.marker.place(x=max(1,min(x,w.winfo_width()-4)),y=max(1,y),width=3,height=max(10,h),bordermode='outside')

def blur(s):
    if s.marker and s.marker.winfo_exists():s.marker.destroy()
    if s.widget and s.widget.winfo_exists():
        if isinstance(s.widget,tk.Text):s.widget.tag_remove('sel','1.0','end')
        else:s.widget.selection_clear()
    s.marker=None;s.widget=None;s.anchor=s.caret=0

def focus(s,w,pos):
    if s.widget is not w:blur(s)
    s.widget=w;s.anchor=s.caret=pos
    w.configure(exportselection=False)
    show(w,s)

def replace(s,w,a,b,insert):
    before=get(w)
    if len(before)-(b-a)+len(insert)>100000:return
    if a!=b:w.delete(at(w,a),at(w,b))
    if insert:w.insert(at(w,a),insert)
    if not active(w):return
    added=len(get(w))-len(before)+b-a
    def update(pos):
        if pos<a:return pos
        if pos<=b:return a+added
        return pos+added-b+a
    for other in seats:
        if other.widget is w:
            other.caret=update(other.caret);other.anchor=update(other.anchor)
    s.caret=s.anchor=max(0,a+added)
    show(w,s)
    w.event_generate('<<ModifiedBySeat>>',when='tail')

def keyboard(s,e):
    w=s.widget
    key=e.get('k','')
    if not active(w):blur(s);return
    text=get(w);n=len(text)
    s.caret=min(n,s.caret);s.anchor=min(n,s.anchor)
    a,b=sorted((s.anchor,s.caret))
    if key=='BackSpace':
        if a==b:a=max(0,a-1)
        replace(s,w,a,b,'')
    elif key=='Delete':
        if a==b:b=min(n,b+1)
        replace(s,w,a,b,'')
    elif key=='Return' and isinstance(w,tk.Text):replace(s,w,a,b,'\n')
    elif key=='Return':
        w.event_generate('<<TwinpointReturn>>',when='tail')
        if w.bind('<Return>'):
            w.focus_force();w.event_generate('<Return>',when='tail')
    elif key=='Tab':
        other=w
        for _ in range(80):
            other=other.tk_focusPrev() if e.get('shift') else other.tk_focusNext()
            if other==w or not other:break
            if editable(other) and active(other):
                focus(s,other,len(get(other)));break
    elif key=='Escape':blur(s)
    elif key=='All':s.anchor=0;s.caret=n;show(w,s)
    elif key in ('Left','Right','Home','End','Up','Down'):
        j=s.caret
        start=text.rfind('\n',0,j)+1
        end=text.find('\n',j)
        if end<0:end=n
        move={'Left':j-1,'Right':j+1,'Home':start,'End':end}
        move['Up']=min(start-1,text.rfind('\n',0,max(0,start-1))+1+j-start)
        next_end=text.find('\n',end+1)
        move['Down']=min(n if next_end<0 else next_end,end+1+j-start)
        dest=move[key]
        if not e.get('shift') and a!=b and key in ('Left','Right'):dest=a if key=='Left' else b
        s.caret=min(n,max(0,dest))
        if not e.get('shift'):s.anchor=s.caret
        show(w,s)
    elif e.get('text'):
        insertion=e['text']
        if not isinstance(w,tk.Text):insertion=insertion.replace('\n',' ')
        replace(s,w,a,b,insertion)

def scale(w,x,y):
    vertical=str(w.cget('orient'))=='vertical'
    lo=float(w.cget('from'));hi=float(w.cget('to'))
    length=w.winfo_height() if vertical else w.winfo_width()
    margin=10
    if isinstance(w,tk.Scale):margin=3+float(w.cget('sliderlength'))/2
    f=max(0,min(1,((y if vertical else x)-margin)/max(1,length-2*margin)))
    w.set(lo+f*(hi-lo))

def handle(e):
    who=e['s'];api.seat=who;s=seats[who];op=e['op']
    if op=='key':keyboard(s,e);return
    if op=='reset':
        if isinstance(s.grab,tk.Canvas) and s.grab.winfo_exists():
            s.grab.event_generate('<ButtonRelease-1>',x=s.x-s.grab.winfo_rootx(),y=s.y-s.grab.winfo_rooty())
        blur(s);s.grab=None;return
    px=e.get('x',s.x);py=e.get('y',s.y)
    s.x,s.y=px,py
    under=main.winfo_containing(px,py)
    if getattr(under,'_twin_caret',False):under=under.master
    if op=='down':s.grab=under
    w=s.grab or under
    if op=='up':s.grab=None
    if not active(w):return
    x=px-w.winfo_rootx();y=py-w.winfo_rooty()
    if op=='wheel':
        if hasattr(w,'yview_scroll'):w.yview_scroll(e['dir']*3,'units')
        else:w.event_generate('<Button-5>' if e['dir']>0 else '<Button-4>',x=x,y=y)
        return
    if op=='down' and w is not s.widget:blur(s)
    if editable(w):
        if op=='down':focus(s,w,index(w,x,y))
        elif op=='move' and s.grab is w and s.widget is w:
            s.caret=index(w,x,y);show(w,s)
        return
    if isinstance(w,(tk.Scale,ttk.Scale)):
        if op=='down' or (op=='move' and s.grab):scale(w,x,y)
    elif isinstance(w,(tk.Button,tk.Checkbutton,tk.Radiobutton,ttk.Button,ttk.Checkbutton,ttk.Radiobutton)):
        if op=='up' and w==under:w.invoke()
    else:
        # Ordinary Canvas and Frame bindings work without a global pointer grab.
        # Programs with one global drag variable can key it by twinpoint.seat.
        if op=='down':w.event_generate('<ButtonPress-1>',x=x,y=y)
        elif op=='up':w.event_generate('<ButtonRelease-1>',x=x,y=y)
        elif op=='move':w.event_generate('<Motion>',x=x,y=y,state=256 if s.grab else 0)

seats=[Seat() for _ in range(6)]
main=None
pending=b''
def input_ready(fd,mask):
    global pending
    chunk=os.read(fd,8192)
    if not chunk:main.destroy();return
    pending+=chunk
    while b'\n' in pending:
        raw,pending=pending.split(b'\n',1)
        try:handle(json.loads(raw))
        except (tk.TclError,ValueError,IndexError,AttributeError,KeyError) as err:print('Widget',err,flush=True)
def start(root):
    global main
    if main is not None:return
    main=root
    root.createfilehandler(0,tk.READABLE,input_ready)
    def place():
        if root.winfo_width()<1080 and root.winfo_height()<665:
            root.geometry('+%d+%d'%((1152-root.winfo_width())//2,(720-root.winfo_height())//2))
    root.after(180,place)
original=tk.Tk.__init__
def init(self,*args,**kwargs):
    original(self,*args,**kwargs)
    start(self)
tk.Tk.__init__=init
if __name__=='__main__':
    runpy.run_path(sys.argv[1],run_name='__main__')

