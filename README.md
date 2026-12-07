<p><img src="Tools/AppIcon.png" width="112" alt="Command X for Finder app icon"></p>

# Command X for Finder

**New to Mac? Keep your cut-and-paste muscle memory.** If you’re used to pressing **Ctrl+X** and **Ctrl+V** to move files in Windows, Command X gives you the same two-step workflow in Finder with the Mac’s Command key.

| Move a file | At the source | In the destination folder |
| --- | --- | --- |
| Windows File Explorer | Ctrl+X | Ctrl+V |
| Finder’s built-in shortcut | ⌘C | ⌥⌘V |
| Finder with Command X | ⌘X | ⌘V |

## Download

Get the Mac app from [GitHub Releases](https://github.com/gokulkamal/command-x-for-finder/releases/latest). It supports macOS 14 and later on Apple silicon and Intel.

1. Unzip the download and move **Command X.app** to **Applications**.
2. Open the app and choose **Open System Settings**.
3. Enable **Command X** in **Privacy & Security → Device Control and Data Access**. On older versions of macOS, this section is named **Accessibility**.

Look for **⌘** in the menu bar. You can pause the shortcuts, enable a sound on cut, or set the app to launch at login. The release is signed for local use and has no Apple notarization ticket, so macOS may show a first-launch warning.

## What happens when you cut a file?

Select one or more files or folders in Finder, press **⌘X**, then open the destination folder and press **⌘V**. **Your files stay where they are until you paste.** Command X translates the shortcuts and lets Finder perform the move, including any name-conflict prompts. If you change your mind, leave the files where they are and carry on. **⌘C** followed by **⌘V** still copies items.

Command X also supports [ForkLift](https://binarynights.com/). It runs in the background after setup, and it performs no network requests or telemetry.

If macOS shows the permission switch as enabled after an update but the app still asks for access, remove the old entry and add the current copy from Applications again.

## Build from source

With Xcode Command Line Tools installed, run:

```sh
./Tools/build.sh
./Tools/test.sh
```

The build creates `build/Command X.app`. Use `FOLDERSHIFT_ARCHS=arm64` for an Apple silicon-only build or set `FOLDERSHIFT_SIGN_IDENTITY` to use a Developer ID certificate.

Command X for Finder is an independent project.
