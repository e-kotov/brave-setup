# brave-setup

A small command-line tool for the [Brave](https://brave.com) browser on macOS:

1. **New profile with Brave's extras switched off.** Creates a Brave profile
   with Rewards, Wallet, VPN, Leo, News, sponsored images and similar extras
   hidden or switched off in that profile only.
2. **Copy key settings between profiles.** Choose any profile and copy its
   key settings into a new profile, or into another existing one.

Only Brave's ordinary per-profile settings are changed, the same ones as in
`brave://settings`. Other profiles are not touched.

## Install

Copy this into Terminal and press Return:

```bash
curl -fsSL https://github.com/e-kotov/brave-setup/releases/latest/download/install.sh | bash
```

This installs the latest tested release as `~/.local/bin/brave-setup` (for
your user only; no administrator password) and adds `~/.local/bin` to your
PATH for zsh (`~/.zprofile`), bash (the login file bash already reads) or fish
if it is not there yet. It never replaces a `brave-setup` it did not install,
and it does not edit a start-up file that is a symbolic link (it prints the
line to add instead). Running it again updates the installation. Open a new terminal window
afterwards. Read [install.sh](install.sh) and [brave-setup](brave-setup)
first if you like; both use only tools that come with macOS. To install
without touching your shell's start-up files, download `install.sh` and run
`bash install.sh --no-path`. From a clone of this repository, `./install.sh`
installs the copy next to it.

## Uninstall

```bash
curl -fsSL https://github.com/e-kotov/brave-setup/releases/latest/download/uninstall.sh | bash
```

The installer lists everything it creates in
`~/.local/share/brave-setup/install-record`, and the uninstaller removes
exactly that: the `brave-setup` file (only if unchanged, by checksum), the
two lines it added to a shell start-up file (only if both are unchanged),
the folder it added to fish's PATH, and files or folders it created, if they
are empty again. Nothing else is changed; anything that was changed since
installation is left in place and reported. Brave and the profiles you made with brave-setup stay; delete
profiles in `brave://profile-picker`.

macOS protects Brave's data folder. Before the first run, allow your terminal
app in System Settings → Privacy & Security → Full Disk Access, then quit
and reopen the terminal.

## Use

```bash
brave-setup                                   # asks for a name and where to copy settings from
brave-setup list                              # Brave's profiles
brave-setup new Work                          # new profile, minimal preset (extras off)
brave-setup new Work --from Personal          # new profile with Personal's key settings
brave-setup new Work --from Personal --only extras   # only Personal's choices about Brave's extras
brave-setup copy --from Personal --to Work    # replace Work's key settings with Personal's
brave-setup show Personal                     # the settings that would be copied
brave-setup new Work --from Personal --dry-run       # what would be set, without changing anything
```

`PROFILE` is the name shown in Brave (any case) or the profile's folder name
(`Default`, `Profile 3`, …). If a name could mean two profiles (two
profiles with the same name, or a name that is also another profile's
folder), brave-setup refuses and asks for `folder:FOLDER`, for example
`--from "folder:Profile 3"`; `brave-setup list` shows names and folders.

If Brave is opened while brave-setup runs, brave-setup stops. It then may
not be able to restore which profile Brave opens at startup; quit Brave and
run `brave-setup restore-startup`.

Brave must be closed while profiles are created or changed. brave-setup asks
before closing it (about ten seconds) and opens it again afterwards. Open tabs
come back if Brave restores them at startup, which is the default. Commands
that only read (`list`, `show`, `--dry-run`) work while Brave is open.

## What is copied

Settings are copied by group; `--only` selects groups (comma-separated).

| Group | Settings |
| --- | --- |
| `extras` | Rewards, Wallet, VPN, Leo and News buttons and features; sponsored images; New Tab page widgets for Rewards, News, VPN and Talk; Speedreader, Playlist, Wayback Machine, Web Discovery, PSST, email aliases; hidden sidebar items |
| `privacy` | Shields defaults (ads and trackers, fingerprinting, cosmetic filtering, cookies, HTTPS upgrades, scripts, "forget me when I close this site"); site-wide permission defaults (location, camera, microphone, notifications, pop-ups and others); de-AMP, debouncing, language fingerprinting; address-bar suggestions; payment and autofill checks; Safe Browsing, Do Not Track, WebRTC policy; download prompt |
| `layout` | bookmarks bar, wide address bar, toolbar buttons, rounded corners, close-window warning, tab options and vertical tabs, full URLs, New Tab page layout and background (colour or Brave image only), "Allow JavaScript from Apple Events" (View → Developer) |
| `translation` | whether Brave offers to translate pages, and the languages it never offers to translate |

A setting the source profile has left at Brave's default is reset to the
default in the target, so the target ends up with the source's choices.
Each listed setting was tested to survive a Brave restart with a non-default
value; settings Brave resets at startup by itself are not copied. If
the source profile uses Brave Sync with settings sync on, its synced settings
are used, because those are the ones Brave applies; `show` and `--dry-run`
mark them "(from Sync)". If Sync is set up but not working, Brave may be
applying older local values instead; compare with `brave://settings` then.

The **minimal preset** (`new NAME` without `--from`) switches off only
Brave's extras and changes nothing else. To give a new profile the same
extras switched off as an existing profile, use
`new NAME --from PROFILE --only extras`.

**Never copied:** passwords, cookies, history, bookmarks, extensions, open
tabs, per-site exceptions (Shields or permissions set for particular
websites), Brave Rewards and Wallet data, and account and sync data. The home
button, home page, startup pages and default search engine are not copied
either: Brave protects these settings against changes from outside and would
reset them. Set them in `brave://settings`.

**Brave Sync is never touched.** Every profile brave-setup creates starts
with Sync off, also when the source profile uses it: sync data is never
copied, and the new profile joins a sync chain only if you set that up
yourself in `brave://settings/braveSync`. `copy --to` refuses a profile that
uses Sync with settings sync, because Brave would apply its synced values
anyway; copy into a new profile instead.

Settings for all of Brave (for example usage statistics in
`brave://settings/privacy`) are not per profile and are not changed.

## Remove a profile

Open `brave://profile-picker`, then on the profile choose ⋮ → Delete.

## Test

`.github/test.sh` runs brave-setup against a real Brave in a new scratch
folder. It checks the settings as Brave itself reports them after a restart,
not only what was written to the files. Needs Brave, node 22+ and python3.

## License

MIT
