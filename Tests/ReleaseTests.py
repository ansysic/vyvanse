"""Exercise the publisher offline with a disposable repository and key."""
import base64
import os
from pathlib import Path
import plistlib
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
OPENSSL = os.environ.get("OPENSSL", "openssl")


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.repo = home / "repo"
        self.repo.mkdir()
        self.env = dict(os.environ, HOME=str(home), PATH=str(home) + os.pathsep + os.environ["PATH"])
        self.key = home / ".config/vyvanse/signing.key"
        self.key.parent.mkdir(parents=True)
        self.command(OPENSSL, "genpkey", "-algorithm", "ED25519", "-out", self.key)
        public = self.command(OPENSSL, "pkey", "-in", self.key, "-pubout", "-outform", "DER")
        (self.repo / "UpdateKey.txt").write_bytes(base64.b64encode(public[-32:]))
        (self.repo / "Info.plist").write_bytes(plistlib.dumps({"CFBundleShortVersionString": "1.0.2"}))
        (self.repo / ".gitignore").write_text("/build/\n")
        (home / "gh").write_text('#!/bin/sh\nprintf "%s\\n" "$@" > build/gh-args\n')
        (home / "gh").chmod(0o700)
        self.command("git", "init", "-q")
        self.command("git", "add", ".")
        self.command("git", "-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-qm", "test")

    def command(self, *args, succeeds=True):
        result = subprocess.run(args, cwd=self.repo, env=self.env, capture_output=True)
        self.assertEqual(result.returncode == 0, succeeds, result.stderr)
        return result.stdout

    def test_release(self):
        self.command("python3", ROOT / "Scripts/release.py", "1.0.2", "--publish")
        archive = self.repo / "build/Vyvanse-1.0.2.tar.gz"
        signature = Path(str(archive) + ".sig")
        args = (self.repo / "build/gh-args").read_text().splitlines()
        self.assertEqual(args[:5], ["release", "create", "v1.0.2", "build/" + archive.name, "build/" + signature.name])
        self.assertEqual(args[args.index("--target") + 1], self.command("git", "rev-parse", "HEAD").decode().strip())
        with tarfile.open(archive) as source:
            self.assertEqual(set(source.getnames()), {".gitignore", "Info.plist", "UpdateKey.txt"})
        public = self.repo / "build/key.pem"
        self.command(OPENSSL, "pkey", "-in", self.key, "-pubout", "-out", public)
        message = self.repo / "build/message"
        for version, extra, valid in [("1.0.2", b"", True), ("1.0.3", b"", False), ("1.0.2", b"x", False)]:
            message.write_bytes(f"Vyvanse {version}\n".encode() + archive.read_bytes() + extra)
            self.command(OPENSSL, "pkeyutl", "-verify", "-rawin", "-pubin", "-inkey", public,
                         "-sigfile", signature, "-in", message, succeeds=valid)

    def test_reject_invalid_publication(self):
        publish = ["python3", ROOT / "Scripts/release.py"]
        self.command(*publish, "1.0.3", succeeds=False)
        self.command(*publish, "1.0.2-beta", succeeds=False)
        self.key.chmod(0o644)
        self.command(*publish, "1.0.2", succeeds=False)
        self.key.chmod(0o600)
        self.command(OPENSSL, "genpkey", "-algorithm", "ED25519", "-out", self.key)
        self.command(*publish, "1.0.2", succeeds=False)

    def test_install_and_rollback(self):
        # Replace macOS utilities only in the test copy of the bundled script.
        script = (ROOT / "Scripts/update.sh").read_text()
        for tool, substitute in [("/usr/bin/ditto", "cp -R"), ("/usr/bin/codesign", "true"),
                                 ("/usr/bin/open", "launch")]:
            script = script.replace(tool, substitute)
        script = script.replace("sleep 1", "true")
        (self.repo / "update.sh").write_text(script)
        app = self.repo / "My Apps/Vyvanse.app"
        app.mkdir(parents=True)
        stage = self.repo / "vyvanse-update-test"
        for mode in ["success", "failure", "timeout"]:
            (app / "version").write_text("old")
            new = stage / "source/build/Vyvanse.app"
            new.mkdir(parents=True)
            (new / "version").write_text("new")
            launch = self.repo.parent / "launch"
            action = {"success": 'touch "$HOME/repo/vyvanse-update-test/started"',
                      "failure": "exit 1", "timeout": "exit 0"}[mode]
            launch.write_text('#!/bin/sh\n[ "$3" = --vyvanse-rollback ] && exit 0\n' + action + '\n')
            launch.chmod(0o700)
            self.command("sh", "update.sh", "install", "99999999", app, stage, succeeds=mode == "success")
            self.assertEqual((app / "version").read_text(), "new" if mode == "success" else "old")
            self.assertFalse(stage.exists())
            self.assertEqual(list(app.parent.iterdir()), [app])


if __name__ == "__main__":
    unittest.main()
