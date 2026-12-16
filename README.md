<img src="assets/icon.svg" width="72" height="72" alt="Vyvanse">

# Vyvanse

Keep your Mac awake without digging into System Settings.

Vyvanse is a minimal macOS menu bar app for the moments your Mac shouldn't fall asleep: presentations, screen shares, long downloads, backups, or stepping away without coming back to a locked screen.

- **Set a window and walk away.** Keep your Mac up for a timed stretch or indefinitely, without a forgotten setting draining your battery later.
- **Screen off, work uninterrupted.** Let your display go dark while large transfers, exports, or backups finish in the background.
- **Nothing in your way.** No Dock icon, no extra windows, no clutter. Just a capsule in your menu bar when you need it.

## Install

Requires macOS 13 or later.

Open **Terminal** and run:

```sh
git clone https://github.com/ansysic/vyvanse.git
cd vyvanse
make install
```

Once finished, Vyvanse opens automatically in your menu bar.

If macOS prompts you to install Command Line Developer Tools, accept the prompt and run the commands again when it completes.

## Updates

Vyvanse checks GitHub Releases on launch and every 24 hours. You can also choose **Check for Updates**. If a newer stable release is available, the same menu item changes to **Install Update**. Choose it to download and build the update. Otherwise the menu stays unchanged. If you have an older build without this updater, quit it and install this version manually once on each Mac.

Before extracting any source, Vyvanse verifies an Ed25519 signature covering the version and archive. Your Mac then builds the app with the Command Line Tools and signs it locally with an ad-hoc signature. Each Mac needs internet access and a writable app folder. Only the publisher needs the private key.

Installation waits until the keep-awake session ends. Quitting discards a pending installation. If the replacement fails to launch or does not signal startup within 30 seconds, the installer attempts to restore the previous app.

## Publishing a release

Use the publishing machine with Python 3, Git, OpenSSL 3 or later and an authenticated GitHub CLI. Set `OPENSSL` to the OpenSSL executable if it isn't on your path. Keep the private key at `~/.config/vyvanse/signing.key` with permissions `600` and store an encrypted backup separately. The matching public key in `UpdateKey.txt` ships with the app. Losing the private key requires a manual installation to establish trust in a new key.

1. Update `CFBundleShortVersionString` in `Info.plist` to a higher `x.y.z` version and increment `CFBundleVersion`. Commit and push the release commit.
2. Run `make test` on macOS and `make test-release` on the publishing machine. Optionally run `make package VERSION=1.0.2` to produce the signed files locally.
3. From the clean checkout, run `make release VERSION=1.0.2` with the committed version. This signs a Git archive of HEAD and publishes both the archive and detached signature to the GitHub release tagged `v1.0.2` in `ansysic/vyvanse`.

Signing happens locally. No GitHub Actions secrets or Apple Developer ID are needed.
