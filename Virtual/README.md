# The virtual desk

Twinpoint 0.3 uses [Apple’s Virtualization framework](https://developer.apple.com/documentation/virtualization/running-linux-in-a-virtual-machine) on an Apple silicon host. The bundled Linux guest is a disposable environment. Guests on other computers only need the lightweight 0.3 client. No VM needs to be installed on those computers.

## How input works

The host launches one ARM64 Linux guest for the whole room with 2 virtual CPUs, 1,280 MiB of RAM, entropy, a diagnostic console and a private serial channel. There is no virtual network adapter, persistent block device, shared path, hardware keyboard, microphone, clipboard or USB attachment. The host room's encrypted TCP connections run outside Linux.

Inside the VM, Xvfb renders a 1152 × 720 X11 desktop. The guest agent creates six XInput2 pointer and keyboard pairs. The host chooses a slot based on each admitted connection. The client cannot pick a slot or change the app. Mouse coordinates are relative to the displayed image. The host validates event types, values, active surface and room membership, and releases abandoned controls. Changed display frames arrive over the serial port as JPEGs with a maximum target of 15 fps. Twinpoint overlays participant names and cursors on the client.

[X.Org’s Multi-Pointer X](https://zachr.pages.freedesktop.org/xorg-wiki/guide/concepts/) supports more than one pointer and keyboard focus. Applications can still have a single active widget, drag object, or text insertion position. In tests an ordinary Tk process combined two people's letters into the same field. This is why the application has two input paths.

- **Linux windows** and **Open with X11 input** send real X11 input in the guest using one X client connection per participant. Clicks choose each keyboard's target window. Separate application windows work best. The included two Linux pads are separate processes and xcalc is the stock Alpine X11 calculator.
- **Poster studio** and **Open a Tkinter app** run a single instance of a Tkinter application. The guest adapter tracks each participant's target, insertion point, selection and drag separately. It directs editing to Tk widgets and invokes standard controls. It forwards canvas gestures with the participant number exposed as the optional Python attribute `twinpoint.seat`. The example in **Examples/Swatches.py** uses no Twinpoint imports. The poster canvas uses the seat number only to distinguish concurrent drags on different pieces of lettering.

The host copies only the chosen program into Linux, in bounded chunks requested by the guest. The file runs as an unprivileged guest user. Guests receive the display, not the script as a download. A script can display its own source or other information within the guest. Run trusted code and keep all secrets out of the room. This prototype has not had an independent security review.

## Supported app shape

A single UTF-8 Python file up to 256 KiB. Python 3.12, Tcl/Tk 8.6, Pillow and DejaVu fonts are available. Use a single Tk root, standard Entry, Text, Scale, Button, Checkbutton or Radiobutton controls, Tk variables and command callbacks. The adapter can handle normal clicks, editing, drag selection, sliders and basic canvas events. A custom canvas with a global selection variable can still have conflicts. Standard mode does not reproduce every Tk binding. Some menus, popups, right-click actions, modifier shortcuts, custom widgets, input methods, and scripts expecting a terminal or extra files do not work. The program runs without a window manager. Fit the UI within 1152 × 720.

There is no general network access from the guest, package installer UI, host shell interface, shared clipboard or file export from Linux. A host-initiated save panel writes a newly encoded PNG from validated screen pixels. **Save poster** crops the 478 × 606 print. Other modes save the entire 1152 × 720 guest display. Both exclude Twinpoint's annotations and pointers. This is a snapshot and has the resolution and compression limits of the source frame.

## Rebuild

The distributed host includes the complete guest image. These instructions apply only to rebuilding from source.

From the source root, use **./prepare-guest.sh** to download the pinned Alpine packages from the official repository and build **Virtual/system/Image** and **Virtual/system/Guest.gz**. Requires Python 3.9 or newer, curl, and about 700 MB of scratch space. Package archives are verified against the included SHA-256 lock before being read. The writer emits Linux newc archives directly on macOS. It never installs packages on the host or runs their install scripts. No root access is needed.

For an offline rebuild using a copy of the delivered host instead of downloading packages, copy the pair from **Twinpoint.app/Contents/Resources/Virtual** to **Virtual/system** or set **GUEST_DIR** to the absolute path of that existing directory. This reuses the packaged guest, including its existing Python modules.

After changing only the Python guest modules or init script, rebuild with **python3 Virtual/image.py finish build/alpine Virtual/system** if **base.cpio.gz** from a previous full preparation exists. A full preparation is needed when package contents change. Source archives omit the Linux binaries and caches.

**Virtual/alpine.lock.json** records all package versions, hashes, origin names, source commits and declared licenses. **Virtual/COMPONENTS.md** links to the corresponding Alpine build files. If a pinned package has disappeared from a mirror, reuse the bundled image or retrieve an exact matching cached package. Do not silently accept changed archives. Maintainers can resolve fresh signed indexes in a new cache using **python3 Virtual/packages.py resolve build/new-alpine** followed by **python3 Virtual/packages.py lock build/new-alpine**. This updates the lock and requires a full rebuild and retest. The initial resolution verified the repository indexes with the pinned Alpine signing key, checked the package metadata digest and data hash, then recorded a SHA-256 hash for each full archive.

The **verify.sh --classic** suite uses only local sockets and test content. It includes an end-to-end pair of WebKit surfaces, simultaneous input in Poster studio and a separate real guest running the supplied standard Tkinter sample. The latter validates resulting pixel colors, rejection of forged seat IDs, stale events and VM commands, and disconnect cleanup.

