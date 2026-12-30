# Keylet

Keylet runs in the macOS menu bar. Click the keyboard to open Settings, pause, or quit.
An outlined keyboard means paused. A filled keyboard means active. Keylet has no Dock icon.

## Install

Requires macOS 13 or later on Apple silicon or Intel.

```sh
brew install --cask seigiard/tap/keylet
open /Applications/Keylet.app
```

Quit Keylet before running `brew upgrade --cask seigiard/tap/keylet`.
Release builds are ad hoc signed. Apple has not notarized them. If macOS blocks launch,
verify the source and use **Privacy & Security → Open Anyway** only if you trust the release.
Updates may require you to grant keyboard permissions again.

## Build from source

Install Xcode Command Line Tools and run these commands from the repository root.
Use one installation at a time to avoid running two keyboard monitors.

```sh
make test
make install
open ~/Applications/Keylet.app
```

The build targets the current Mac and uses an ad hoc signature. Quit Keylet before replacing it.
macOS may require new permission grants after a rebuild.

## First use

1. If you use Karabiner, switch it to **Disable all** or quit it. Keep it installed until you have tried Keylet.
2. Allow Keylet in **Privacy & Security → Accessibility** and **Input Monitoring**. Reopen the app if macOS asks.
3. Pick enabled layouts for each Command key and for Command-Space. The default Seigiard layouts are custom layouts and are not bundled. **Keep current** disables that switch.
4. Click **Enable**. Try the shortcuts below in TextEdit. Then check your window shortcuts.
5. Turn on **Open at login** to start Keylet when you sign in.

Pause or quit Keylet before turning Karabiner back on. Keylet restores the mappings it saved if they
still match what it applied. If Keylet quits unexpectedly, reopen it and pause. Reconnecting the
keyboard or restarting macOS also clears temporary HID mappings.

## Controls

Type intervals in milliseconds and press Return or leave the field. Keylet rounds to the nearest
25 ms. The Command tap timeout accepts 100–800 ms and the right Shift interval accepts 100–500 ms.
An empty or invalid entry restores the previous value.

| Gesture | Default result |
| --- | --- |
| Tap left or right Command within 300 ms | Seigiard English or Cyrillic |
| Command-Space | Select English and pass the shortcut through |
| Hold Caps Lock with a key | Control-Shift-Command on that key |
| Caps Lock with H, J, K, L | Left, down, up, right |
| Hold D or F during navigation | Add Shift or Option |
| Caps Lock with U, O, semicolon | Command-Up, Command-Down, Command-Right |
| Double-tap right Shift within 150 ms | Toggle Caps Lock |

The ISO key swap follows the Seigiard Cyrillic input source. Turn it off if you do not use that layout.
Hyper reserves F18. Keylet temporarily maps Caps Lock to F18 to receive both press and release.
It modifies keyboard events in the signed-in session. Secure input can prevent interception.
Mouse gestures and per-app rules for remote desktops are outside this version.

`make test` exercises synthetic events and runs a read-only check of the settings view, layouts
and keyboard services. It does not grant permissions, send events to other apps or remap hardware.

## Share settings between Macs

Keylet reads `~/.config/keylet/settings.json` on launch and writes changes from Settings to it.
The first launch without a file imports earlier preferences and the current login item state.
Quit Keylet before replacing the file. Reopen it to apply the new settings, including
`enabled` and `openAtLogin`. A temporary failure to access the keyboard leaves the requested
state intact. Approve permissions and login items separately on each Mac.
Keyboard recovery snapshots stay in local macOS preferences.

## Local release signing

To sign a universal archive with an existing code signing identity in your login keychain,
run `make release RELEASE_IDENTITY="<certificate fingerprint>"`. Use the 40-character
fingerprint shown by `security find-identity -p codesigning`. Keep using the same certificate
and bundle identifier across updates. Compare `codesign -d -r- build/Keylet.app` between builds.

The default release uses an ad hoc signature. Switching identities may require new permissions.
A self-signed certificate does not provide Apple notarization or Gatekeeper approval.
Keep the private key on the signing Mac. Only distribute the signed archive and its checksum.
