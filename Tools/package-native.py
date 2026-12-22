"""Create a release from the clean source tree and its universal Mac build."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import zipfile
from sparkle_feed import generate, sdk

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
sample = "Twinpoint.app/Contents/Helpers/Twinpoint Sample.app/Contents/MacOS/Sample"
executables = (entry,helper,lab,sample) + viewers
# Sign the app-only archive. Copy its exact representation (including
# Sparkle's framework symlinks) into the larger first-install download.
sparkle = sdk()
app = build/"Twinpoint.app"
check(plistlib.loads((app/"Contents/Info.plist").read_bytes()) ==
      plistlib.loads((root/"Native/Info.plist").read_bytes()), "Use a fresh production build")
for name in executables + ("Twinpoint.app/Contents/Frameworks/Sparkle.framework/Sparkle",):
    path = build/name.removeprefix("Examples/")
    archs = subprocess.check_output(["lipo","-archs",str(path)]).decode().split()
    check(set(archs) == {"arm64","x86_64"}, "Expected universal "+name)
with tempfile.TemporaryDirectory(dir=build) as stage:
    signed, appcast = generate(app, Path(stage), sparkle)
    update, feed = out/signed.name, out/appcast.name
    shutil.copyfile(signed,update)
    shutil.copyfile(appcast,feed)
shutil.copyfile(update,package)
with zipfile.ZipFile(package, "a", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    path = build/"Window Lab.app"
    subprocess.run(["codesign","--verify","--deep","--strict",str(path)],check=True)
    info = plistlib.loads((path/"Contents/Info.plist").read_bytes())
    check(info["CFBundleIdentifier"] == "local.twinpoint.windows.lab" and
          info["CFBundleShortVersionString"] == version, "Use a fresh Window Lab build")
    for child in sorted(path.rglob("*")):
        check(not child.is_symlink(), "Unexpected example symlink")
        if child.is_file() and not child.name.startswith("."):
            z.write(child,"Examples/"+str(child.relative_to(build)))
    z.write(root/"Native/Start Here.txt","Start Here.txt")
    z.write(root/"docs/windows.md","Guide.md")
with zipfile.ZipFile(package) as z:
    check(z.testzip() is None,"Damaged Mac archive")
    for name in executables:
        check((z.getinfo(name).external_attr >> 16) & 0o111,"Missing executable mode on "+name)
    sample_info = plistlib.loads(z.read(sample.split("MacOS/")[0]+"Info.plist"))
    check(sample_info["CFBundleIdentifier"] == "local.twinpoint.windows.sample" and
          sample_info["CFBundleShortVersionString"] == version and sample_info["LSUIElement"] is True and
          "TwinpointSampleOffscreen" not in sample_info,
          "Mismatched control sample")
    for i, binary in enumerate(viewers,1):
        viewer = plistlib.loads(z.read(binary.split("MacOS/")[0]+"Info.plist"))
        check(viewer["CFBundleIdentifier"] == f"local.twinpoint.windows.viewer{i}" and
              viewer["TwinpointWindowSlot"] == i and viewer["CFBundleShortVersionString"] == version,
              "Mismatched Dock viewer")
    check(not any(f.startswith(("build/","Twinpoint.app/Contents/Resources/Virtual/",
                               "Twinpoint.app/Contents/Resources/UI/")) for f in z.namelist()),
          "Unexpected classic app content")
for archive in (package,update):
    with tempfile.TemporaryDirectory(dir=build) as temp:
        subprocess.run(["ditto","-x","-k",archive,temp],check=True)
        bundle = Path(temp)/"Twinpoint.app"
        subprocess.run(["codesign","--verify","--deep","--strict",bundle],check=True)
        check((bundle/"Contents/Frameworks/Sparkle.framework/Sparkle").is_symlink(),
              "Broken updater framework")
        check((bundle/"Contents/MacOS/Twinpoint").read_bytes() == (build/entry).read_bytes(),
              "Bundle changed during packaging")
git("archive","--format=zip","--prefix=Twinpoint/","--output="+str(source),"HEAD")
with zipfile.ZipFile(source) as z:
    check(z.testzip() is None and z.comment == git("rev-parse","HEAD"),"Incorrect source revision")
    for file in git("ls-files","-z").decode().split("\0"):
        if file:
            check(z.read("Twinpoint/"+file) == (root/file).read_bytes(), "Changed source "+file)
with (out/"SHA256SUMS.txt").open("w",encoding="utf-8") as sums:
    for path in (package,source,update,feed):
        print(hashlib.sha256(path.read_bytes()).hexdigest()+"  "+path.name,file=sums)
        print(path.name,path.stat().st_size,"bytes")
print("Packaged Twinpoint",version,git("rev-parse","--short","HEAD").decode())
