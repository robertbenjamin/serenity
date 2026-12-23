# Serenity

![The Schedule tab of Serenity on a green hillside wallpaper](Assets/header.png)

A small macOS menu bar app that blocks distracting websites while you focus.

- **Focus sessions** with a countdown in the menu bar, and breaks on a budget.
- **Lists** that either block their sites or allow only their sites.
- **Schedules** that start a focus session on their own, each with its own list.
- **YouTube channels**: one line allows every video of a channel while the rest of YouTube stays blocked.
- **Locked mode**: a session you cannot switch off on a whim.

Works with Safari, Chrome and most other [browsers](#browsers) on macOS 26 or later.

## Install

Pick one of the two ways. Both install the same thing.

### Option 1: Download

1. Download [`Serenity.pkg`](https://github.com/robertbenjamin/serenity/releases/latest/download/Serenity.pkg).
2. Open it. macOS says it cannot check the package, because it is not signed by Apple yet.
3. Open **System Settings**, go to **Privacy & Security**, scroll down and click **Open Anyway**.
4. Follow the installer and enter your Mac password.

### Option 2: Terminal

```sh
curl -fsSLO https://github.com/robertbenjamin/serenity/releases/latest/download/Serenity.pkg
sudo installer -pkg Serenity.pkg -target /
```

No extra security step is needed this way.

### After installing

1. Look for the leaf icon in the menu bar. Serenity starts by itself, now and at every login.
2. Start a focus session from the menu. macOS asks once per browser if Serenity may read its tabs: click **Allow**.
3. Open **Settings…** from the menu to edit your lists and schedules.

Serenity downloads updates by itself. When one is ready and no locked session is running or about to start, choose **Update to …** in the menu and enter your Mac password. macOS may then ask again if Serenity may read your browser's tabs: click **Allow**. Your lists and settings stay.

To turn this off, use **Download updates automatically** in Settings, General. There you can also check for an update yourself and read its release notes. You can also install the newest package again by hand.

## Lists

Each list is plain text with one rule per line.

| Rule | Meaning |
|---|---|
| `reddit.com` | The site and its subdomains |
| `reddit.com/r/videos` | Every page under that path |
| `*.tumblr.com`, `example.com/*/private` | Wildcards |
| `/https://www\.google\.com/search\?.*golf.*/` | Regular expression |
| `+developers.facebook.com` | Exception: stays open in a block list |
| `+youtube.com/@veritasium` | A whole YouTube channel stays open |
| `# note` | Comment |

A list in **Allow Only These Sites** mode blocks everything that is not on it.

## Locked mode

With **Lock focus sessions** on, a running session cannot be ended or edited. Breaks still work, within the budget you set before the session started. A small root service, the guard, enforces it:

- The session and its break budget are stored where only root can change them.
- If Serenity is quit and stays away for 20 seconds, the guard closes all browsers and starts it again.
- A browser that Serenity cannot read or move for 20 seconds is closed, for example when its permission is missing.
- Browsers without tab access (Firefox, Orion, DuckDuckGo and others) stay closed, except during a break.
- Changing the clock does not end a session. A session lasts at most 24 hours.

To leave early, choose **Unlock with Password** in the menu, enter your Mac password and wait (10 minutes by default). The terminal works too:

```sh
sudo serenity-guard unlock            # starts the wait
sudo serenity-guard unlock --cancel   # changes your mind
```

## Use it on several Macs

In **Settings…**, **General**, choose a **Settings folder** such as one in iCloud Drive. Every Mac that points to the same folder shares its lists and schedules. Running sessions stay on each Mac.

## Uninstall

In **Settings…**, **General**, click **Uninstall…**. Or in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/robertbenjamin/serenity/main/Scripts/uninstall.sh | sudo sh
```

Your lists stay in `~/Library/Application Support/Serenity`. A locked session must end first.

## Browsers

| Browser | Support |
|---|---|
| Safari, Chrome | Tested, in daily use |
| Edge, Brave, Vivaldi, Opera, Comet, Chromium, Chrome Canary, Safari Technology Preview | Should work, not tested yet. They share the tab scripting of Chrome or Safari. |
| Arc, Dia | Should work, not tested yet. They have their own tab scripting. |
| Orion | Not yet |
| Firefox, Zen, Tor Browser, DuckDuckGo, ChatGPT Atlas | No. They do not expose tab addresses. |

"Should work" means the browser's own scripting dictionary has what Serenity needs, but nobody has run it there yet. If Serenity sees that it cannot read or move a browser in a locked session, the guard closes it. Browsers in the last two rows are closed in a locked session.

Does one of them not work for you? Please [open an issue](https://github.com/robertbenjamin/serenity/issues).

## Limits

- In a browser that shows two pages side by side, only the page in front is read.
- Videos embedded in other sites and web views inside other apps are not seen.
- Anyone with your Mac password can remove the guard. The wait only applies to the official exit.
- A browser the guard does not know by name, or another device, is not covered.
- Locking starts when a session starts. Before that, lists and schedules can still be edited.

<details>
<summary><b>Build from source</b></summary>

Needs macOS 26 and the Swift toolchain (Xcode or the Command Line Tools).

```sh
Scripts/test.sh               # tests of the rule engine
Scripts/bundle.sh             # builds build/Serenity.app
Scripts/bundle.sh --install   # also installs it with the guard (asks for your password)
Scripts/bundle.sh --pkg       # builds the installer build/Serenity.pkg
sudo Scripts/uninstall.sh     # removes everything except your lists
```

A local build is signed ad hoc, so macOS asks for the browser permission again after each rebuild.

</details>

<details>
<summary><b>How it works</b></summary>

- Serenity reads the tab addresses of the supported browsers once a second with Apple Events and sends blocked tabs to a local block page. Tabs come back when the session ends or a break starts. Video tabs keep a Reopen link so they do not all start playing.
- The guard only listens to the exact Serenity build that was installed (checked by code hash), and it restarts Serenity if it stops.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) looks up the videos of allowed YouTube channels. The installer puts it in the root-owned `/Library/Application Support/Serenity`, and installing again updates it.
- Your data lives in `~/Library/Application Support/Serenity`, or in the settings folder you chose: `config.json` and `lists/*.txt`.
- Another Chromium browser is one more line in `Browser.supported`.

</details>
