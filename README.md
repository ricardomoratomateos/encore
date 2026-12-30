# Encore

Everything you copied, one shortcut away. Press `⇧⌘V` and a strip of glass shows it: text, links, colours, code, pictures and files. Native macOS and written in [Blood](https://github.com/anomalyco/blood).

![A strip of glass at the bottom of the screen with copied text, a photo, a link, a colour, code and a screenshot](docs/hero.png)

## Install

1. Download [Encore.dmg](https://github.com/ricardomoratomateos/encore/releases/latest/download/Encore.dmg) (0.6 MB) and drag the app to Applications. It needs an Apple Silicon Mac with macOS 15.2 or newer.
2. Open it. macOS blocks it, because it is not notarized by Apple yet. Go to System Settings, **Privacy & Security**, and click **Open Anyway**. If you would rather not, [build it yourself](#build-it).
3. It lives in the menu bar and remembers what you copy from then on.

## Use it

| Key | What it does |
|---|---|
| `⇧⌘V` | Opens and closes the strip |
| `←` `→` | Moves; `⌘←` and `⌘→` go to the ends |
| type | Searches the text, the app it came from, or a word like `image`, `link` or `code` |
| `↵` | Pastes into the app you were in |
| `⌘⌫` | Forgets the card, when the search is empty |
| `esc` | Closes |

You can also click a card, double-click to paste it, and scroll.

To paste by itself, Encore needs permission: turn on **Paste for me** in its menu. Without it, the card goes to the clipboard and you press `⌘V`.

While Encore is open, `⇧⌘V` is its own, so apps that use it to paste without formatting do not get it.

## What it keeps

- The last 200 copies, up to 500 MB. Copying something again brings it to the front.
- Text without its formatting, and up to 1 MB of it. Files as where they are, not a copy of them.
- Nothing that an app marks as secret or passing, as password managers do. A password copied from anywhere else is kept like any other text: forget it with `⌘⌫`.
- All of it in `~/Library/Application Support/Encore`, which only you can read and Time Machine skips. It is not encrypted. Encore has no network code.

## Build it

You need the Xcode Command Line Tools and Blood 0.0.23.

```sh
blood check && blood lint && blood test
./packaging/build_app.sh
```

To try it without touching your clipboard, `encore --root /absolute/folder` uses one of its own.

## How it is built

- `domain/`: what a clip is, what is worth keeping, the limits and the search.
- `application/`: the use cases and their ports.
- `infrastructure/`: the bridge to macOS, the files and the words on the cards.
- `native/`: AppKit; `native/encore_mac.h` is the contract.

## License

[MIT](LICENSE)
