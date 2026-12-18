"""Create a release from the clean source tree and its universal Mac build."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import subprocess
import zipfile

root = Path(__file__).resolve().parents[1]
args = argparse.ArgumentParser()
args.add_argument("output", type=Path)
args.add_argument("--build", type=Path, default=root/"build/native/release")
options = args.parse_args()
out, build = options.output.resolve(), options.build.resolve()
out.mkdir(parents=True, exist_ok=True)
if any(out.iterdir()):
    raise SystemExit("Choose an empty output directory")
def git(*cmd):
    return subprocess.check_output(["git", *cmd], cwd=root).strip()
if git("status", "--porcelain"):
    raise SystemExit("Commit source changes before making a release archive")

def check(condition, label):
    if not condition:
        raise SystemExit(label)

version = plistlib.loads((root/"Native/Info.plist").read_bytes())["CFBundleShortVersionString"]
package = out/"Twinpoint-Mac.zip"
source = out/"Twinpoint-Source.zip"
entry = "Twinpoint.app/Contents/MacOS/Twinpoint"
helper = "Twinpoint.app/Contents/Helpers/TwinpointLink"
lab = "Examples/Window Lab.app/Contents/MacOS/WindowLab"
viewers = tuple(f"Twinpoint.app/Contents/Helpers/Twinpoint Window {i}.app/Contents/MacOS/TwinpointWindow"
                for i in range(1,7))
executables = (entry,helper,lab) + viewers
with zipfile.ZipFile(package, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for app, folder, bundle in [
        ("Twinpoint.app", "", "local.twinpoint.windows"),
        ("Window Lab.app", "Examples/", "local.twinpoint.windows.lab")
    ]:
        path = build/app
        subprocess.run(["codesign","--verify","--deep","--strict",str(path)],check=True)
        info = plistlib.loads((path/"Contents/Info.plist").read_bytes())
        check(info["CFBundleIdentifier"] == bundle and info["CFBundleShortVersionString"] == version,
              "Use a fresh production build of "+app)
        for child in sorted(path.rglob("*")):
            check(not child.is_symlink(), "Unexpected symlink")
            if not child.is_file() or child.name.startswith("."):
                continue
            key = folder + str(child.relative_to(build))
            if key in executables:
                archs = subprocess.check_output(["lipo","-archs",str(child)]).decode().split()
                check(set(archs) == {"arm64","x86_64"},"Expected universal "+key)
            z.write(child,key)
    z.write(root/"Native/Start Here.txt","Start Here.txt")
    z.write(root/"docs/windows.md","Guide.md")
with zipfile.ZipFile(package) as z:
    check(z.testzip() is None,"Damaged Mac archive")
    for name in executables:
        check((z.getinfo(name).external_attr >> 16) & 0o111,"Missing executable mode on "+name)
    for i, binary in enumerate(viewers,1):
        viewer = plistlib.loads(z.read(binary.split("MacOS/")[0]+"Info.plist"))
        check(viewer["CFBundleIdentifier"] == f"local.twinpoint.windows.viewer{i}" and
              viewer["TwinpointWindowSlot"] == i and viewer["CFBundleShortVersionString"] == version,
              "Mismatched Dock viewer")
    check(not any(f.startswith(("build/","Twinpoint.app/Contents/Resources/Virtual/",
                               "Twinpoint.app/Contents/Resources/UI/")) for f in z.namelist()),
          "Unexpected classic app content")
git("archive","--format=zip","--prefix=Twinpoint/","--output="+str(source),"HEAD")
with zipfile.ZipFile(source) as z:
    check(z.testzip() is None and z.comment == git("rev-parse","HEAD"),"Incorrect source revision")
    for file in git("ls-files","-z").decode().split("\0"):
        if file:
            check(z.read("Twinpoint/"+file) == (root/file).read_bytes(), "Changed source "+file)
with (out/"SHA256SUMS.txt").open("w",encoding="utf-8") as sums:
    for path in (package,source):
        print(hashlib.sha256(path.read_bytes()).hexdigest()+"  "+path.name,file=sums)
        print(path.name,path.stat().st_size,"bytes")
print("Packaged Twinpoint",version,git("rev-parse","--short","HEAD").decode())
