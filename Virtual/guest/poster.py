"""A single ordinary Linux Tkinter program. The input adapter handles all
its standard controls. Only the canvas drag dictionary uses a seat number."""
import tkinter as tk
from PIL import Image,ImageDraw,ImageFont,ImageTk
import math
try:import twinpoint
except ImportError:
    class twinpoint:seat=0

app=tk.Tk()
app.title('Poster studio')
app.geometry('1152x720+0+0')
app.configure(bg='#fdfdfb')
ink='#193531'
muted='#61726d'
paper='#fdfdfb'
left='#e3e9e5'
def font(n,bold=False):return ('DejaVu Sans',-n,'bold' if bold else 'normal')
def label(text,x,y,n=16,bold=False,fg=ink,bg=paper):
    l=tk.Label(app,text=text,font=font(n,bold),fg=fg,bg=bg,anchor='w',bd=0,padx=0,pady=0)
    l.place(x=x,y=y)
    return l
def rect(x,y,w,h,c):
    f=tk.Frame(app,bg=c);f.place(x=x,y=y,width=w,height=h);return f

rect(0,0,662,720,left)
label('PREVIEW',37,24,14,True,muted,left)
label('Drag the title or subtitle to move it',316,22,16,False,muted,left)
X,Y,W,H=92,60,478,606
rect(X+4,Y+6,W,H,'#d0d8d2')
preview=tk.Canvas(app,background='#fff5d8',width=W,height=H,borderwidth=0,highlightthickness=0)
preview.place(x=X,y=Y)
palettes=[
    ('Forest','#fff0ce','#ff7545','#efab59','#6fa58d','#247968','#13453f','#16372f'),
    ('Coast','#ffe8c1','#e44d36','#f5b567','#74b8bb','#33749b','#183e66','#163557'),
    ('Dusk','#e8d9f3','#fff1bb','#f4a98c','#cf7187','#7f5684','#423456','#322643')]
palette=0
contents=[tk.StringVar(value='SUMMIT'),tk.StringVar(value='A weekend in the wild')]
sizes=[tk.IntVar(value=77),tk.IntVar(value=23)]
positions=[[W//2,80],[W//2,143]]
drag={}
bounds=[None,None]
cache={}
buttons=[]

def face(size,bold=False):
    return ImageFont.truetype('/usr/share/fonts/dejavu/DejaVuSans'+('-Bold' if bold else '')+'.ttf',size)
def scene(index):
    if index in cache:return cache[index]
    name,bg,sun,haze,mid,front,deep,dark=palettes[index]
    img=Image.new('RGB',(W,H),bg)
    d=ImageDraw.Draw(img)
    d.ellipse((246,205,403,362),fill=sun)
    for h in range(4):
        y=292+h*13
        d.rectangle((235,y,420,y+h+1),fill=bg)
    d.polygon([(0,301),(40,253),(98,298),(145,241),(190,277),(223,252),(326,325),(394,283),(478,326),(478,606),(0,606)],fill=haze)
    d.polygon([(0,321),(105,267),(222,368),(272,337),(330,383),(478,307),(478,606),(0,606)],fill=mid)
    d.polygon([(0,268),(87,331),(122,323),(272,424),(320,404),(478,462),(478,606),(0,606)],fill=front)
    d.polygon([(0,460),(82,412),(151,452),(243,439),(478,336),(478,606),(0,606)],fill=deep)
    def pine(x,y,h,c):
        d.rectangle((x-1,y-h*.7,x+1,y+3),fill=c)
        for a in range(4):
            yy=y-h+a*h*.18
            r=h*(.085+.032*a)
            d.polygon([(x,yy),(x-r,yy+.35*h),(x+r,yy+.35*h)],fill=c)
    for k in range(23):
        x=k*23-6
        y=458-90*max(0,x-225)/240
        pine(x,y,42+31*math.sin(2.33*k)**2,deep)
    for x,y,h in [(30,480,160),(75,460,93),(429,411,112),(462,421,157),(384,447,95)]:pine(x,y,h,deep)
    for x,y,s in [(64,210,11),(106,188,9),(137,201,6)]:
        d.line((x-s,y-3,x,y+2,x+s,y-4),fill=dark,width=2)
    d.line((36,533,W-36,533),fill=bg,width=1)
    d.text((36,559),'FIELD GUIDE',font=face(14,True),fill=bg,anchor='lm')
    d.text((W-36,559),'Nº  01    /    2026',font=face(13),fill=bg,anchor='rm')
    cache[index]=img
    return img
def redraw(*args):
    img=scene(palette).copy()
    d=ImageDraw.Draw(img)
    for i,variable in enumerate(contents):
        text=variable.get()[:80]
        n=sizes[i].get()
        f=face(max(9,n),i==0)
        if f.getlength(text)>W-40:
            f=face(max(9,int(n*(W-40)/f.getlength(text))),i==0)
        x,y=positions[i]
        w=f.getlength(text)/2
        x=max(w+8,min(W-w-8,x)) if w<W/2-8 else W//2
        color=palettes[palette][1 if y>359 else 7]
        d.text((x,y),text,fill=color,font=f,anchor='mm')
        bounds[i]=(x-max(w,35)-4,y-max(14,f.size*.54),x+max(w,35)+4,y+max(14,f.size*.54))
    preview.photo=ImageTk.PhotoImage(img)
    preview.delete('all');preview.create_image(0,0,anchor='nw',image=preview.photo)
def press(e):
    for i in (1,0):
        a,b,c,d=bounds[i]
        if (a<=e.x<=c and b<=e.y<=d) and i not in [v[0] for v in drag.values()]:
            drag[twinpoint.seat]=(i,e.x-positions[i][0],e.y-positions[i][1])
            return
def move(e):
    if twinpoint.seat not in drag:return
    i,dx,dy=drag[twinpoint.seat]
    positions[i]=[max(10,min(W-10,e.x-dx)),max(35,min(508,e.y-dy))]
    redraw()
preview.bind('<ButtonPress-1>',press)
preview.bind('<B1-Motion>',move)
preview.bind('<ButtonRelease-1>',lambda e:drag.pop(twinpoint.seat,None))
def select(idx):
    global palette
    palette=idx
    for i,btn in enumerate(buttons):
        btn.config(bg=palettes[i][6] if i==idx else '#edf0ec',fg='white' if i==idx else palettes[i][6])
    redraw()
def center():
    positions[:]=[[W//2,80],[W//2,143]]
    redraw()

label('Poster studio',700,35,32,True)
label('Change the same print together.',701,85,17,False,muted)
rect(700,126,410,1,'#dce5df')
for i,(title,y,lo,hi) in enumerate([('Title',152,25,100),('Subtitle',326,12,44)]):
    label(title,700,y,17,True)
    rect(700,y+34,410,53,'#cdd8d3')
    e=tk.Entry(app,textvariable=contents[i],font=font(21),relief='flat',bg='white',fg=ink,
        highlightthickness=0,selectbackground='#c4e9e1',selectforeground=ink,insertwidth=0,exportselection=False)
    e.place(x=701,y=y+35,width=408,height=51)
    e.config(justify='center')
    label('Size',701,y+109,15,False,muted)
    tk.Scale(app,from_=lo,to=hi,variable=sizes[i],orient='horizontal',showvalue=False,bg='#137a6d',activebackground='#137a6d',
        troughcolor='#dce5df',borderwidth=0,highlightthickness=0,width=18,sliderlength=21,sliderrelief='flat',relief='flat').place(x=760,y=y+108,width=282,height=22)
    value=tk.Label(app,textvariable=sizes[i],font=font(16,True),bg=paper,fg=ink)
    value.place(x=1053,y=y+102,width=57,height=32)
    sizes[i].trace_add('write',redraw)
    contents[i].trace_add('write',redraw)
label('Palette',700,502,17,True)
for i,row in enumerate(palettes):
    btn=tk.Button(app,text=row[0],font=font(16,True),relief='flat',borderwidth=0,command=lambda j=i:select(j))
    btn.place(x=700+141*i,y=538,width=128,height=45)
    buttons.append(btn)
tk.Button(app,text='Reset text positions',font=font(16,True),relief='flat',fg=ink,borderwidth=0,bg='#edf0ec',command=center).place(x=700,y=623,width=410,height=49)
select(0)
app.mainloop()

