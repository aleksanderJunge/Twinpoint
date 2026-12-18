"""Sign the app-only ZIP and produce a single-release Sparkle appcast."""
from pathlib import Path
import plistlib
import subprocess
import xml.etree.ElementTree as ET

ACCOUNT = "local.twinpoint.windows.updates"
ROOT = "https://github.com/aleksanderJunge/Twinpoint/releases"
NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def sdk():
    tools = Path(__file__).resolve().parent
    return Path(subprocess.check_output([tools / "prepare-sparkle.sh"], text=True).strip())


def checked(condition, label):
    if not condition:
        raise ValueError(label)


def generate(app, out, sparkle, *, test_key=None, origin=ROOT):
    """The working folder must contain only the intended auto-update asset."""
    out.mkdir(exist_ok=True)
    checked(not any(out.iterdir()), "Appcast staging folder must be empty")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    prefix = f"{origin}/download/v{version}/"
    checked(info["SUFeedURL"] == f"{origin}/latest/download/appcast.xml", "Unexpected feed URL")
    checked(all(info.get(key) is True for key in (
        "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier")),
        "Missing verification settings")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    if test_key is None:
        checked(origin == ROOT and info["CFBundleIdentifier"] == "local.twinpoint.windows",
                "Only a Twinpoint production release may use the Keychain signing identity")
        identity = ["--account", ACCOUNT]
        public = subprocess.check_output([sparkle / "bin/generate_keys", *identity, "-p"], text=True).strip()
        checked(public == info["SUPublicEDKey"], "The Sparkle Keychain key does not match this build")
    else:
        checked(origin.startswith("http://127.0.0.1:") and
                info["CFBundleIdentifier"].startswith("local.twinpoint.updateprobe."), "Invalid test identity")
        identity = ["--ed-key-file", str(test_key)]

    archive = out / "Twinpoint-Update.zip"
    subprocess.run(["ditto", "-c", "-k", "--keepParent", "--norsrc", app, archive], check=True)
    subprocess.run([sparkle / "bin/generate_appcast", *identity, "--maximum-deltas", "0",
                    "--download-url-prefix", prefix, "--link", f"{origin}/tag/v{version}", out], check=True)
    feed = out / "appcast.xml"
    tree = ET.parse(feed)
    items = tree.findall("channel/item")
    checked(len(items) == 1, "Expected exactly one release in feed")
    item = items[0]
    checked(item.findtext(NS + "version") == info["CFBundleVersion"] and
            item.findtext(NS + "shortVersionString") == version, "Wrong release in appcast")
    checked(tree.findtext("channel/" + NS + "bundleIdentifier") == info["CFBundleIdentifier"],
            "Bundle identifier missing from the signed feed")
    entry = item.find("enclosure")
    checked(entry.get("url") == prefix + archive.name and int(entry.get("length")) == archive.stat().st_size,
            "Bad enclosure URL or size")
    signature = entry.attrib[NS + "edSignature"]
    subprocess.run([sparkle / "bin/sign_update", *identity, "--verify", archive, signature], check=True)
    subprocess.run([sparkle / "bin/sign_update", *identity, "--verify", feed], check=True)
    return archive, feed
