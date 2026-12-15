<img src="assets/icon.svg" width="72" height="72" alt="">

# Vyvanse

A small macOS menu bar app that prevents idle sleep. The capsule is gray when off. When awake, it turns black in light mode and white in dark mode.

## Install

On macOS 13 or later with Xcode Command Line Tools (Swift 5.9 or later), open Terminal in this folder and run

```sh
make install
```

This builds and locally signs the app, copies it to `~/Applications`, and opens it. Look for the capsule in the menu bar. There's no Dock icon. If the developer tools are missing, install them with `xcode-select --install` first.

## Use

- Pick **30 minutes**, **1 hour**, **2 hours**, **4 hours**, **8 hours**, or **Indefinitely** from the menu to start keeping awake. Each selection replaces the previous timer; clicking the active item or **Turn Off** stops it.
- The remaining time and end time appear at the top of the menu.
- **Keep Display Awake** defaults to on. Turn it off to let the screen sleep during a download or long job. Changing it preserves the current timer and the preference is saved.
- **Launch at Login** is optional. Vyvanse always starts with sleep prevention off.
- The app version appears near the bottom of the menu.

Turning the session off, quitting, or reaching the deadline releases Vyvanse’s request to stay awake. Normal sleep settings then apply. The app does not override closing a laptop lid or choosing Sleep manually.

## Development

`make run` builds and opens the app in `build/` without installing it. `make test` parses the Swift sources and runs the platform-independent session tests. To check the native behavior on a Mac, start a one-minute custom timer and run `pmset -g assertions`. Look for Vyvanse, change the display switch, and check again after expiry. Its assertion should change type and then disappear.
