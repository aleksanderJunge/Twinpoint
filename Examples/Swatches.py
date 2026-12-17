"""An ordinary, standalone Tkinter application. Requires only Python and Tk."""
import tkinter as tk

app = tk.Tk()
app.title("Swatches")
app.geometry("1152x720+0+0")
ink, muted, bg = "#182f32", "#596b6d", "#f3f3ef"
app.configure(bg=bg)

def label(parent, text, x, y, size, bold=False, color=ink):
    obj = tk.Label(parent, text=text, bg=parent.cget("bg"), fg=color,
                   font=("DejaVu Sans", -size, "bold" if bold else "normal"), bd=0)
    obj.place(x=x, y=y)
    return obj

label(app, "Swatches", 44, 24, 36, True)
label(app, "Name a color, then adjust its channels to build a pair.", 46, 77, 18, color=muted)

def panel(x, name, rgb):
    frame = tk.Frame(app, bg="#ffffff", bd=0)
    frame.place(x=x, y=134, width=515, height=536)
    namefield = tk.Entry(frame, font=("DejaVu Sans", -25, "bold"), bd=0, fg=ink,
                         bg="#f3f5f4", justify="center", exportselection=False)
    namefield.insert(0, name)
    namefield.place(x=23, y=22, width=469, height=51)
    tile = tk.Label(frame, font=("DejaVu Sans Mono", -32, "bold"), bd=0)
    tile.place(x=23, y=90, width=469, height=162)
    values = [tk.IntVar(value=i) for i in rgb]

    def update(*_):
        r, g, b = (v.get() for v in values)
        code = "#%02X%02X%02X" % (r, g, b)
        foreground = "#10232a" if r*3+g*6+b > 1500 else "white"
        tile.configure(text=code, bg=code, fg=foreground)

    for i, (title, value) in enumerate(zip(["Red", "Green", "Blue"], values)):
        y = 282 + 54*i
        label(frame, title, 23, y, 17, True)
        tk.Scale(frame, orient="horizontal", from_=0, to=255, showvalue=False,
                 variable=value, width=21, bd=0, sliderlength=22, sliderrelief="flat",
                 bg=ink, troughcolor="#dee7e5", highlightthickness=0).place(x=106, y=y, width=319, height=25)
        tk.Label(frame, textvariable=value, bg="white", fg=ink,
                 font=("DejaVu Sans Mono", -18)).place(x=433, y=y-3, width=57, height=32)
        value.trace_add("write", update)

    def flip():
        for v in values:
            v.set(255-v.get())

    def reset():
        for v, initial in zip(values, rgb):
            v.set(initial)

    for i, (title, fn) in enumerate([("Invert", flip), ("Reset", reset)]):
        tk.Button(frame, text=title, font=("DejaVu Sans", -17, "bold"),
                  command=fn, bg="#e8eeed", fg=ink, bd=0, relief="flat").place(
                      x=23+i*242, y=462, width=227, height=49)
    update()

panel(46, "Lagoon", (13, 135, 121))
panel(591, "Papaya", (240, 112, 58))
app.mainloop()
