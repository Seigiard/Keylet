# Keylet

Keylet runs in the macOS menu bar. Click the keyboard to open Settings, pause, or quit.
An outlined keyboard means paused. A filled keyboard means active. Keylet has no Dock icon.

## Install

Requires macOS 13 or later on Apple silicon or Intel.

```sh
brew install --cask seigiard/tap/keylet
open /Applications/Keylet.app
```

Homebrew selects the correct archive for your Mac. For manual downloads, use
`Keylet-arm64.zip` on Apple silicon or `Keylet-x86_64.zip` on Intel.

Quit Keylet before running `brew upgrade --cask seigiard/tap/keylet`.
Releases from 0.1.2 use a stable self-signed certificate. Apple has not notarized them. If macOS blocks launch,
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

The selected macOS keyboard layout controls the grave and section keys.
Hyper reserves F18. Keylet temporarily maps Caps Lock to F18 to receive both press and release.
If any keyboard already maps Caps Lock or F18, a warning triangle appears in the menu bar.
Keylet pauses Hyper and its navigation shortcuts on all keyboards because macOS does not tell
the event tap which keyboard sent F18. Layout switching and double-tapping right Shift still work.
Keylet leaves other mappings alone, even an identical Caps Lock → F18 mapping unless it matches
Keylet’s saved state. With Hyper enabled, Keylet checks every five seconds and resumes automatically
once the conflict clears.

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

## Release signing

GitHub Actions runs `make universal` without signing credentials. On the release Mac,
install age and Homebrew OpenSSL 3 or later. Run `make release` to build and verify the
signed Apple silicon and Intel archives. After pushing the release commit to main, use `make publish` to build,
sign and publish that commit. Then run the tap's `update-keylet` script for that version.

The encrypted PEM bundle lives at `~/Library/Application Support/Keylet Signing/release.pem.age`.
Each enrolled Mac decrypts it with its own `~/.config/chezmoi/key.txt`. Override the locations
with KEYLET_SIGNING_KEY and AGE_IDENTITY. Signing imports the identity into a temporary keychain
and deletes it on exit. The release fails if the signing certificate does not match the pinned
fingerprint. Never commit the identity, the PEM bundle or the temporary keychain.

Before retiring a Mac, generate an age identity on its replacement. On an enrolled Mac, re-encrypt
the bundle for all retained public recipients and the new public recipient in a single pipeline.
Write to a fresh file and keep the previous copy until the new Mac passes `make release`.

```sh
age -d -i "$HOME/.config/chezmoi/key.txt" "$HOME/Library/Application Support/Keylet Signing/release.pem.age" |
  age -r "$RETAINED_RECIPIENT" -r "$NEW_RECIPIENT" -o next.pem.age
```

Transfer only the encrypted file to the replacement. If all enrolled identities are lost, the
encrypted copies alone cannot restore the signing key.
