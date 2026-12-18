"""Exercise Sparkle itself with a throwaway key and loopback-only test apps.

No production bundle, signing identity or update feed is used. A failed or
skipped installation is a failure. Run with python3 -B Tools/verify-updates.py.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time
import uuid
from sparkle_feed import generate, sdk

ROOT = Path(__file__).resolve().parents[1]


def run(*args, **kwargs):
    return subprocess.run(list(args), check=True, **kwargs)


def build(app, release, binary, sparkle, identifier, public, origin):
    info = plistlib.loads((ROOT / "Native/Info.plist").read_bytes())
    info.update(CFBundleIdentifier=identifier, CFBundleShortVersionString=f"0.0.{release}",
                CFBundleVersion=str(release), CFBundleDisplayName="Twinpoint Update Test",
                CFBundleName="Twinpoint Update Test", CFBundleExecutable="Probe",
                TestReleaseRoot=origin, SUPublicEDKey=public,
                SUFeedURL=f"{origin}/latest/download/appcast.xml",
                NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
    info.pop("CFBundleIconFile")
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    (contents / "Frameworks").mkdir()
    shutil.copy2(binary, contents / "MacOS/Probe")
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    run("ditto", sparkle / "Sparkle.framework", contents / "Frameworks/Sparkle.framework")
    run("codesign", "--force", "--sign", "-", "--timestamp=none", app)
    run("codesign", "--verify", "--deep", "--strict", app)


def validate(temp, binary, sparkle, public, test_key, mode):
    print("TEST", mode, flush=True)
    downloads, requests = {}, []

    class SmallServer(BaseHTTPRequestHandler):
        def do_GET(self):
            path = self.path.split("?", 1)[0]
            requests.append(path)
            if path not in downloads:
                self.send_error(404)
                return
            payload = downloads[path]
            self.send_response(200)
            self.send_header("Content-Type", "application/xml" if path.endswith(".xml") else "application/zip")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def log_message(self, _, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), SmallServer) as server:
        root = f"http://127.0.0.1:{server.server_port}"
        name = "Twinpoint Update Test.app"
        old, new = temp / mode / "installed" / name, temp / mode / "candidate" / name
        identifier = "local.twinpoint.updateprobe." + uuid.uuid4().hex
        build(old, 1, binary, sparkle, identifier, public, root)
        build(new, 2, binary, sparkle, identifier, public, root)
        archive, feed = generate(new, temp / mode / "feed", sparkle, test_key=test_key, origin=root)
        feed_bytes, archive_bytes = feed.read_bytes(), archive.read_bytes()
        if mode == "tamper-feed":
            # Keep XML valid, modifying only the signed title.
            assert b"<title>" in feed_bytes
            feed_bytes = feed_bytes.replace(b"<title>", b"<title>edited ", 1)
        if mode == "tamper-archive":
            archive_bytes = archive_bytes[:123] + bytes([archive_bytes[123] ^ 1]) + archive_bytes[124:]
        downloads["/latest/download/appcast.xml"] = feed_bytes
        zip_path = "/download/v0.0.2/Twinpoint-Update.zip"
        downloads[zip_path] = archive_bytes
        listener = threading.Thread(target=server.serve_forever, daemon=True)
        listener.start()
        try:
            outcome = subprocess.run([old / "Contents/MacOS/Probe"], capture_output=True, text=True, timeout=72)
        finally:
            server.shutdown()
            listener.join()
        log = outcome.stdout
        print(log, "GET", requests, flush=True)
        if outcome.returncode or "TIMEOUT" in log or "UNEXPECTED RELAUNCH" in log:
            print(outcome.stderr[-2000:])
            raise RuntimeError("Updater probe did not finish normally")

        def version():
            try:
                return plistlib.loads((old / "Contents/Info.plist").read_bytes())["CFBundleVersion"]
            except FileNotFoundError:
                return None

        assert "/latest/download/appcast.xml" in requests
        if mode == "valid":
            assert "STAGED" in log and "QUITTING OLD BUILD" in log and zip_path in requests
            for _ in range(100):
                if version() == "2":
                    break
                time.sleep(0.15)
            assert version() == "2", "Update did not finish installing on quit"
        else:
            assert "REJECTED" in log and "STAGED" not in log
            assert (zip_path in requests) == (mode == "tamper-archive")
            time.sleep(0.5)
            assert version() == "1", "An invalid update changed the installed app"
        run("codesign", "--verify", "--deep", "--strict", old)
        print("PASS", mode, flush=True)


def main():
    os.umask(0o077)
    sparkle = sdk()
    base = ROOT / "build"
    with tempfile.TemporaryDirectory(prefix="probe-", dir=base) as work:
        temp = Path(work)
        binary = temp / "Probe"
        key = temp / "ephemeral"
        run("swiftc", "-parse-as-library", "-D", "UPDATE_TEST", "-F", sparkle, "-framework", "Sparkle",
            "-module-cache-path", base / "mac/cache", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
            ROOT / "Native/Updates.swift", ROOT / "Tests/UpdateProbe.swift", "-o", binary)
        env = dict(os.environ, DYLD_FRAMEWORK_PATH=str(sparkle))
        public = subprocess.check_output([binary, "--test-key", key], text=True, env=env).strip()
        for mode in ["valid", "tamper-feed", "tamper-archive"]:
            validate(temp, binary, sparkle, public, key, mode)
    print("PASS Signed automatic update and both rejection paths")


if __name__ == "__main__":
    main()
