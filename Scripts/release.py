"""Package a committed release locally. Only --publish contacts GitHub."""
import argparse
import base64
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile


def output(*args):
    return subprocess.check_output(args)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    version = args.version
    if not re.fullmatch(r"(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}", version):
        parser.error("Use VERSION=x.y.z")
    if output("git", "status", "--porcelain"):
        parser.error("Commit your changes before packaging")
    commit = output("git", "rev-parse", "HEAD").decode().strip()
    info = plistlib.loads(output("git", "show", commit + ":Info.plist"))
    if info["CFBundleShortVersionString"] != version:
        parser.error("VERSION must match the committed Info.plist")

    key = Path.home() / ".config/vyvanse/signing.key"
    if not key.is_file() or key.stat().st_mode & 0o077:
        parser.error(f"Expected a private signing key with permissions 600 at {key}")
    openssl = os.environ.get("OPENSSL", "openssl")
    public = output(openssl, "pkey", "-in", key, "-pubout", "-outform", "DER")
    pinned = base64.b64decode(output("git", "show", commit + ":UpdateKey.txt").strip(), validate=True)
    # RFC 8410 SubjectPublicKeyInfo header for a raw 32-byte Ed25519 key.
    if len(pinned) != 32 or public != bytes.fromhex("302a300506032b6570032100") + pinned:
        parser.error("Signing key does not match UpdateKey.txt")

    tag = "v" + version
    archive = Path("build") / f"Vyvanse-{version}.tar.gz"
    signature = Path(str(archive) + ".sig")
    archive.parent.mkdir(exist_ok=True)
    source = output("git", "archive", "--format=tar.gz", commit)
    # Bind the release version to the bytes before any extraction or build.
    with tempfile.TemporaryDirectory() as directory:
        message = Path(directory) / "message"
        message.write_bytes(f"Vyvanse {version}\n".encode() + source)
        sig = output(openssl, "pkeyutl", "-sign", "-rawin", "-inkey", key, "-in", message)
    archive.write_bytes(source)
    signature.write_bytes(sig)
    print(archive, signature)
    if args.publish:
        subprocess.run(["gh", "release", "create", tag, archive, signature,
                        "--repo", "ansysic/vyvanse", "--target", commit,
                        "--title", f"Vyvanse {version}", "--generate-notes"], check=True)


if __name__ == "__main__":
    main()
