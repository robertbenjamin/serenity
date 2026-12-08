# Serenity

A small macOS menu bar app that blocks distracting sites during focus sessions.

- **Quick and custom focus sessions** with a countdown in the menu bar, breaks and a locked mode.
- **Lists**: each list either blocks its sites or allows only its sites.
- **Schedules**: each schedule picks its own list.
- **YouTube channels**: one line such as `+youtube.com/@veritasium` allows every video and playlist of that channel.
- **Tabs come back** when a session ends or a break starts. Video tabs keep a Reopen link so they do not all start playing.

## Rules

One rule per line, in a plain text file per list.

| Rule | Meaning |
|---|---|
| `reddit.com` | The site and its subdomains |
| `reddit.com/r/videos` | Every page under that path |
| `*.tumblr.com`, `example.com/*/private` | Wildcards |
| `/https://www\.google\.com/search\?.*golf.*/` | Regular expression |
| `+developers.facebook.com` | Exception: stays open in a block list |
| `youtube.com/@channel` | A whole YouTube channel |
| `# note` | Comment |

## Install

Download `Serenity.pkg` from the [latest release](https://github.com/robertbenjamin/serenity/releases/latest) and open it. It installs the app and its root guard and asks for your password.

The package is not signed by Apple yet. macOS blocks it the first time: open System Settings, Privacy & Security, and click "Open Anyway".

Or install it from the terminal, which skips that step:

```sh
curl -fsSLO https://github.com/robertbenjamin/serenity/releases/latest/download/Serenity.pkg
sudo installer -pkg Serenity.pkg -target /
```

## Build from source

```sh
Scripts/test.sh               # tests of the rule engine
Scripts/bundle.sh             # builds build/Serenity.app
Scripts/bundle.sh --install   # also installs it with the root guard (asks for your password)
Scripts/bundle.sh --pkg       # builds the installer build/Serenity.pkg
sudo Scripts/uninstall.sh     # removes everything except your lists
```

Needs macOS 26 and the Swift toolchain (Xcode or the Command Line Tools).

## Locked mode and the guard

With Locked mode on, a session is handed to `serenity-guard`, a small service that runs as root.

- The guard keeps the session (time left, list, mode) in a root-owned file. Nothing running as you can change it.
- It only listens to the exact Serenity build that was installed (checked by code hash).
- If Serenity is killed, paused or loses its browser permission for 20 seconds, the guard quits Safari and Chrome until Serenity is back. It also restarts Serenity.
- Browsers that Serenity cannot read (Firefox, Arc, Brave and others) are quit for the whole locked session.
- A locked session has no breaks and no settings changes. It lasts at most 24 hours.
- The guard counts time itself, so changing the clock does not end a session.

To leave a locked session early:

```sh
sudo serenity-guard unlock            # starts the exit wait (10 minutes by default)
sudo serenity-guard unlock --cancel   # changes your mind
```

Without the guard installed, Locked mode only disables the End Focus menu item.

## How it works

- Serenity reads the tab addresses of Safari and Chrome once a second with Apple Events and sends blocked tabs to a local block page. macOS asks once per browser for permission.
- Another Chromium browser is one more line in `Browsers.names`.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) ships inside the app. The installer puts it in the root-owned `/Library/Application Support/Serenity`, and installing again updates it. Without the guard it is unpacked to your own Application Support folder and updates itself weekly.
- Data lives in `~/Library/Application Support/Serenity`: `config.json`, `lists/*.txt` and `channels.json`.
- Settings, General, Settings folder moves `config.json` and `lists/` to a folder you pick, such as one in iCloud Drive. Every Mac that points to the same folder shares them, and edits made elsewhere are picked up within a second. Running sessions and `channels.json` stay on each Mac.

## Limits

- Videos embedded in other sites and web views inside other apps are not seen.
- Firefox is not supported: it does not expose tab addresses.
- The app is signed ad hoc, so macOS asks for the browser permission again after each rebuild.
- Anyone with your admin password can remove the guard. The exit wait only applies to the official exit.
- A browser the guard does not know by name, a renamed browser copy, or another device is not covered.
- Protection starts when a locked session starts. Before that, schedules and lists can still be edited.
