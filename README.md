# PkgDrop

A native Mac app that sends `.pkg` files to a PS4 over your local network — by drag and drop, or from a link. For homebrew and copies of your own games. **This project contains no packages and no links to them.**

![PkgDrop main window](docs/img/main.png)

![The same window in light mode](docs/img/light.png)

## What it does

- Drop files or folders on the window, or paste a link (including GitHub releases).
- Sends packages one after another: game, then update, then add-ons.
- Updates itself from GitHub Releases in one click.
- Shows progress, speed and time left. Pause, resume or cancel any transfer.
- Reads each package and shows its icon, title, version, size and required system version before sending.
- Sends split packages (name_0.pkg, name_1.pkg, …) as one and says "Installed" only when the PS4 confirms it.
- Shows the free space on the PS4, if you turn it on and GoldHEN's BinLoader is running ([how it works](console/README.md)).
- Finds consoles on your network and remembers several of them.
- Optional page for your phone, protected with a PIN.
- English and Polish, light and dark mode.

## Requirements

- macOS 13 or newer, Apple Silicon or Intel.
- A PS4 running GoldHEN (or another HEN) on a supported firmware.
- A Remote PKG Installer homebrew app (or similar application for example NextGen) **open on the PS4's screen** while you send.

Your Mac and PS4 must be on the same local network. Wi-Fi and wired on the same router count as one network.

## First launch

PkgDrop isn't signed with a paid Apple certificate, so macOS blocks it the first time.

1. Unzip and move **PkgDrop.app** to your Applications folder.
2. Open it once. When macOS blocks it, go to **System Settings → Privacy & Security** and choose **Open Anyway**.
3. Allow **Local Network** access when macOS asks — PkgDrop needs it to reach the PS4.
4. On the PS4, open Remote PKG Installer and leave it on screen, then follow the three setup steps in the app.

## Sending from your phone

Turn on the phone page under **Sending from the phone** in the sidebar. Scan the QR code or type the address into your phone's browser on the same Wi-Fi, then enter the PIN shown in the app. A file picked on the phone goes to the Mac first, then on to the PS4, so keep the Mac awake and the page open until it has uploaded.

The phone page works over plain HTTP, so only turn it on at home, on a network you trust.

## Troubleshooting

- **The console isn't found.** Check that Remote PKG Installer (or similar application) is open on the PS4's screen, that both devices are on the same network (matching first three numbers of the IP), and that PkgDrop has Local Network access. You can also type the PS4's IP by hand.
- **Slow copying.** The limit is usually the Mac's Wi-Fi. Move closer to the router, use 5 GHz, or connect the Mac with a USB-C to Ethernet adapter.
- **Pause or progress stops working.** The installer loses its connection when it's not on screen. Keep it on the foreground on the PS4.
- **Can I close the Mac's lid?** It depends on where the file comes from; the transfer in the queue says which case it is.
  - *The PS4 downloads it from the internet itself* (a direct `.pkg` link or a GitHub release, if the console accepts it): yes, once the progress bar is moving. The download doesn't pass through the Mac. The next item in the queue starts once the Mac is awake.
  - *The file goes through the Mac* (a local file, a file from your phone, or a link the console can't download itself): no. Closing the lid puts the Mac to sleep and stops the transfer. PkgDrop keeps the Mac from sleeping on its own while it sends, but it can't override a closed lid.
- **A GitHub link that isn't a direct `.pkg`.** Pasting a repository or releases page works: PkgDrop looks in the releases and finds the package. If a release has several `.pkg` files it asks which one; if it has none it says so. Any other page gives a clear message.
- **Something else.** Open **Event log** in the sidebar, copy it, and attach it to a GitHub issue.

## Build

`App/build.sh` produces `dist/PkgDrop.app` (Apple Silicon and Intel) and a ZIP. Run the tests with `swift test`. Every push to `main` builds, tests and, when `VERSION` changes, publishes a release automatically.

## License

MIT — see [LICENSE](LICENSE).

## Disclaimer

PkgDrop is provided as is, without warranty. It is a tool for installing homebrew and personal backups on a console you own. Use it only with content you have the right to use, and in line with the laws where you live.

## Contact

Questions and bug reports: **[GitHub Issues](https://github.com/mbudzio/PkgDrop/issues)**. By BudziO.

brewology forum: budzio