"""An ordinary single-focus editor process for the native X11 example."""
import tkinter as tk,sys
i=int(sys.argv[1])
t=tk.Tk()
t.title('Pad')
t.geometry('386x656+%d+32'%(26+i*404))
t.configure(bg='#fafbf8')
color=['#087f72','#d75430'][i]
tk.Frame(t,bg=color,height=7).pack(fill='x')
tk.Label(t,text='Pad '+str(i+1),fg=color,bg='#fafbf8',font=('DejaVu Sans',-23,'bold'),anchor='w').pack(fill='x',padx=19,pady=(18,6))
tk.Label(t,text='Click below to type',fg='#68746e',bg='#fafbf8',font=('DejaVu Sans',-15),anchor='w').pack(fill='x',padx=19,pady=(0,12))
area=tk.Text(t,font=('DejaVu Sans',-20),wrap='word',padx=13,pady=13,bg='#fff',fg='#1c312b',insertbackground=color,highlightbackground='#d4ded7',highlightcolor=color,bd=0,highlightthickness=1,exportselection=False)
area.pack(fill='both',expand=True,padx=16,pady=(0,18))
t.mainloop()
