# Changelog

A heading that ends in "(pre-release)" creates a pre-release on GitHub. Removing the marker turns it into a regular release.

## 2.3.2

- The PS4 downloads packages from GitHub releases by itself, without the Mac in between. If it
  can't, the Mac passes the file on as before.
- Each transfer says whether it goes through the Mac, so you know if you can close the lid.
- A transfer is no longer reported as stalled right after the Mac wakes up.

## 2.3.1

- The PS4's free space is now large and at the top of the queue, with a bar that shows how
  full the drive is. It turns orange when space is low or the queue won't fit.

## 2.3

- Free space on the PS4, always up to date and with any installer. When you turn it on,
  PkgDrop starts a tiny program through GoldHEN's BinLoader. It runs in the console's
  memory, only reads the drives, and ends by itself a minute after PkgDrop closes.
- PkgDrop warns before sending a package that won't fit.
- "Unknown" no longer appears in place of the free space.

## 2.2.2

- A pasted link is always visible, in the light and dark theme. Formatting, spaces and
  line breaks copied along with it are removed.
- The link field is wider and skips spell checking and other writing aids, which add
  work on every paste.
- Package icons are decoded once instead of on every refresh of the list.

## 2.2.1

- Playing a game during a download no longer shows a red "installer isn't responding"
  message. PkgDrop says that the PS4 is downloading in the background, and warns only
  when the download really stops.

## 2.2

- "Installed" appears only when the console confirms it. Until then the package shows
  that the PS4 is installing it, and "Sent" means the console didn't confirm.
- Split packages (name_0.pkg, name_1.pkg, …) are recognized and sent as one.
- "Test connection" also checks that the PS4 can download files from this Mac.
- A console's address can include a port for installers that don't use 12800.

## 2.1

- Downloads survive closing PkgDrop: the PS4 pauses, and the package continues from the
  same place when PkgDrop opens again. If the PS4 no longer has the download, the file
  is sent again.
- Packages skipped earlier are also kept and can be continued.

## 2.0.1

- Larger text and buttons in the drop zone, and a link field that is easier to see.
- "Add link" is always clearly visible.
- The cursor no longer starts in the link field.
- "Check for updates" is now in the window too: under the version number and in About.

## 2.0

- A new window with a sidebar: file queue, sending from the phone, event log, settings
  and about, all in one place.
- Light and dark mode, following the system or chosen in Settings.
- New app icon and menu bar icon.
- A warning above the queue when the console isn't responding, with a network scan that
  can switch to the console's new address in one click.
- The drop zone, including a field for links, is always visible.
- A switch for the local server. Turning it off pauses the queue.
- Free space on the PS4 is shown when the installer reports it correctly.
- Files sent from the phone have their own list.

## 1.1

- A clearer queue in four sections: Now, Needs attention, Up next and Sent. Waiting
  packages are numbered and can be dragged into another order.
- A summary at the top shows how many packages and gigabytes are left and how long
  it will take, with one button to pause or resume the whole queue.
- Updates and add-ons stay with their game, also when added later, and wait if the
  game couldn't be sent.
- A paused package can be skipped: it stays paused on the PS4 while the next one is
  sent, and continues later from where it stopped.
- Retry puts a package first in line.
- PkgDrop checks that a package fits on the PS4 when the installer reports its free
  space correctly.
- Fixed: a queue paused before quitting had no button to resume it.

## 1.0.9

- The queue is saved: packages stay on the list after quitting or updating PkgDrop,
  and waiting ones continue when it opens again.
- Stopping a transfer keeps the package on the list with a Retry button instead of
  removing it.
- The same file is no longer queued twice; adding it again replaces a finished or
  stopped entry.
- When stopping, PkgDrop first ends the task on the PS4 and only then cuts the
  connection, so the installer can clean up.
- Clearer wording in "Test connection".

## 1.0.8

- A package that was fully downloaded but never installed no longer blocks sending
  it again: PkgDrop makes sure the PS4 isn't still installing it, removes the stuck
  task and resends the file.
- "Test connection" now checks that the installer actually answers, not just that
  its port is open, and explains what to do when another app is using the port.

## 1.0.7

- Safer updates: the current app is kept until the new one is in place, and an
  update without a matching checksum is never installed.
- "Check for Updates" now says when GitHub can't be reached, instead of claiming
  you're on the latest version.
- Updating waits until the current transfer to the PS4 is finished.

## 1.0.6

- In-app updates: PkgDrop checks GitHub for a newer release on launch and from the
  menu (Check for Updates), and installs it in one click, then relaunches. Because
  PkgDrop downloads it itself, macOS doesn't re-show the "unidentified developer"
  warning on each update.
- New "Test connection" button in Settings → Consoles: checks the console is
  reachable, shows which Mac address will be used to reach it, and warns when the
  Mac and PS4 are on different subnets.

## 1.0.4

- Fixed a false "PS4 isn't responding" warning that could stay on screen while the
  download was actually still progressing. Live progress now always clears it.
- Clearer wording when the console ignores a pause/resume command.

## 1.0.3

- When a send fails because a partly-downloaded file from an earlier attempt is
  still on the PS4, PkgDrop now clears it and retries automatically.
- Clearer message for that case instead of a raw error code.

## 1.0.2

- Fixed hard-to-read dark text in input fields, for example when pasting a link.

## 1.0.1

Redesigned interface with a dark theme.

- A new dark look across the whole app.
- Larger logo on the left and a visible settings button in the toolbar.
- Filters (All, Active, Done) and total speed moved to the top of the window.
- One clear transfer list with tidier progress bars and buttons.

## 1.0

A native Mac app that sends `.pkg` files to a PS4 over your local network, by drag and drop or from a link. For homebrew and copies of your own games.

- Its own window, Dock and menu bar icons, and a normal quit with ⌘Q.
- Drag and drop for files and folders, plus links, including GitHub releases.
- A queue that sends one package at a time, with progress, speed, time left, pause, resume and cancel.
- A package card with icon, title, version, size and required system version.
- Console search and support for several consoles.
- An optional phone page, protected with a PIN.
- English and Polish.

Requires macOS 13 or newer (Apple Silicon or Intel). The app isn't signed with a paid Apple certificate: after opening it once, go to System Settings, Privacy & Security, and choose Open Anyway.
