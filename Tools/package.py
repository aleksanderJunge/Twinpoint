"""Package an already built, clean checkout. No publication or signing here."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import shutil
import subprocess
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument("destination", type=Path)
parser.add_argument("--vm-sources", type=Path, help="Optional Linux source companion ZIP")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
version = plistlib.loads((root/"Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
release = root/"build/release"
out = args.destination.resolve()
out.mkdir(parents=True, exist_ok=True)
if any(out.iterdir()):
    raise SystemExit("Choose an empty output directory")
if subprocess.check_output(["git","status","--porcelain"], cwd=root).strip():
    raise SystemExit("Commit the release sources first so the archive matches the tree")

guide = (root/"docs/guide.md").read_text().replace(
    "../Examples/Swatches.py", "https://github.com/aleksanderJunge/Twinpoint/blob/v"+version+"/Examples/Swatches.py"
).replace("../DEVELOPMENT.md","https://github.com/aleksanderJunge/Twinpoint/blob/v"+version+"/DEVELOPMENT.md")
def include(archive, path, name):
    if path.is_symlink():
        raise ValueError("Unexpected symlink in "+name)
    if path.is_file():
        if path.name.startswith("."):
            return
        archive.write(path,name,zipfile.ZIP_STORED if name.endswith(".gz") else zipfile.ZIP_DEFLATED)
    else:
        for child in sorted(path.iterdir()):
            include(archive,child,name+"/"+child.name)

def mac(folder,name):
    with zipfile.ZipFile(out/name,"w",compression=zipfile.ZIP_DEFLATED) as archive:
        for app in ["Twinpoint.app","Window Lab.app"]:
            bundle=release/folder/app
            subprocess.run(["codesign","--verify","--deep","--strict",str(bundle)],check=True)
            plist=plistlib.loads((bundle/"Contents/Info.plist").read_bytes())
            if plist["CFBundleShortVersionString"]!=version or plist["CFBundleIdentifier"].endswith(".tests"):
                raise ValueError("Unexpected bundle version or test build")
            include(archive,bundle,app if app=="Twinpoint.app" else "Examples/"+app)
        archive.writestr("README.md",guide)
        if folder=="mac":
            include(archive,root/"Examples/Swatches.py","Examples/Swatches.py")
            for file in ["COMPONENTS.md","alpine.lock.json"]:
                include(archive,root/"Virtual"/file,file)

mac("mac","Twinpoint-Host-Mac.zip")
mac("lite","Twinpoint-Guest-Mac.zip")
for platform,exe in [("Linux","Twinpoint-Guest"),("Windows","Twinpoint-Guest.exe")]:
    with zipfile.ZipFile(out/("Twinpoint-Guest-"+platform+"-x64.zip"),"w",compression=zipfile.ZIP_DEFLATED) as archive:
        include(archive,release/"guests"/exe,exe)
        for file in ["Go-LICENSE.txt","Network-Licenses.txt"]:
            include(archive,root/"Resources"/file,file)
        archive.writestr("README.md",guide)
        launch=exe if platform=="Windows" else "./"+exe
        archive.writestr("Start Here.txt",f"""Twinpoint {version} for {platform} x64

Unzip the folder, then run {launch}. Keep the terminal open.
Your default browser displays the guest interface on this computer.
If needed, copy the entire local address printed by the helper into
your browser on this computer. Keep that address private.

Paste the host's invitation into Private invite in Twinpoint.
For Internet sessions, you may be asked to copy a reply. Return it
privately to the host. Keep the page open and compare the six digits.
Choose Quit guest app when you are finished.

Please use trusted hosts. Internet connections disclose your IP to
your peer. IPv4 address discovery uses Cloudflare STUN. There is no
media relay. See README.md for permissions, limitations and controls.
""")
subprocess.run(["git","archive","--format=zip","--prefix=Twinpoint/","-o",str(out/"Twinpoint-Source.zip"),"HEAD"],cwd=root,check=True)
if args.vm_sources:
    with zipfile.ZipFile(args.vm_sources) as vm:
        if vm.read("Twinpoint-VM-Sources/alpine.lock.json")!=(root/"Virtual/alpine.lock.json").read_bytes():
            raise ValueError("Source companion package list mismatch")
    shutil.copyfile(args.vm_sources,out/"Twinpoint-VM-Sources.zip")
with (out/"SHA256SUMS.txt").open("w") as sums:
    for path in sorted(out.glob("*.zip")):
        with zipfile.ZipFile(path) as archive:
            if archive.testzip() is not None:
                raise ValueError("Bad zip file")
            for item in archive.infolist():
                # Alpine sources include non-executable scripts used as data
                # by the distribution build. Only check our own entry points.
                script = item.filename in {"Twinpoint/"+s for s in ("build.sh","prepare-guest.sh","test.sh","verify.sh")}
                if script or item.filename.endswith(("/MacOS/Twinpoint","/MacOS/WindowLab","/Helpers/TwinpointLink")) or item.filename=="Twinpoint-Guest":
                    if (item.external_attr>>16)&0o111==0:
                        raise ValueError("Missing executable bits on "+item.filename)
        digest=hashlib.sha256()
        with path.open("rb") as file:
            for block in iter(lambda:file.read(1024*1024),b""):
                digest.update(block)
        print(digest.hexdigest()+"  "+path.name,file=sums)
        print(path.name,path.stat().st_size)
