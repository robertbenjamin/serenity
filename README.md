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

## Build

```sh
Scripts/test.sh               # tests of the rule engine
Scripts/bundle.sh --install   # builds Serenity.app and copies it to /Applications
```

Needs macOS 26 and the Swift toolchain (Xcode or the Command Line Tools).

## How it works

- Serenity reads the tab addresses of Safari and Chrome once a second with Apple Events and sends blocked tabs to a local block page. macOS asks once per browser for permission.
- Another Chromium browser is one more line in `Browsers.names`.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) ships inside the app. On first run it is unpacked to `~/Library/Application Support/Serenity/yt-dlp`, where it updates itself weekly.
- Data lives in `~/Library/Application Support/Serenity`: `config.json`, `lists/*.txt` and `channels.json`.

## Limits

- Videos embedded in other sites and web views inside other apps are not seen.
- Firefox is not supported: it does not expose tab addresses.
- The app is signed ad hoc, so macOS asks for the browser permission again after each rebuild.
