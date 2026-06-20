# YouTubeDiscordPresence for macOS & Linux (unofficial installer)

A small, self-contained installer that builds and registers the
[YouTubeDiscordPresence](https://github.com/XFG16/YouTubeDiscordPresence)
desktop component on macOS and Linux.

The upstream project only ships a Windows `.msi`. This repo fetches the upstream
source with `git`, builds its Node.js desktop component (`NodeHost/src/app.js`),
and registers it as a Chrome Native Messaging host for your browser.

![](./.static/ext-incompatible.png)

> [!NOTE]  
> Since the extension of the original project is used as-is, the extension of the original project displays an incompatibility warning like the image if the execution environment is not Windows. To verify that the host program installation was performed correctly, check whether the "Desktop" item is properly displayed in the version information at the bottom of the extension popup.  

![](./.static/ext-working.png)

## Node.js runtime modes

The wrapper needs a Node.js runtime to run `app.js`. You choose how it is
resolved with `YTDP_NODE_MODE`:

| Mode | What the wrapper runs | Survives changing/removing system Node? |
|------|-----------------------|------------------------------------------|
| `bundled` (default) | A self-contained Node.js downloaded into `build/runtime` | **Yes** — fully isolated |
| `system` | `node` resolved from `PATH` at runtime | Tracks whatever Node you currently have |
| `pinned` | The absolute path of the Node found at build time | No — breaks if that install moves/removes |

```sh
# Default: download and bundle a Node.js runtime (recommended)
./scripts/install.sh

# Use whatever `node` is on PATH at runtime
YTDP_NODE_MODE=system ./scripts/install.sh

# Hard-code the build-time node's absolute path
YTDP_NODE_MODE=pinned ./scripts/install.sh

# Pick the bundled Node.js version (bundled mode only)
YTDP_NODE_VERSION=v20.18.1 ./scripts/install.sh
```

`bundled` is the default because it is immune to the user later upgrading,
removing, or relocating their Node.js installation: the host keeps working
because it carries its own runtime under `build/runtime`. A build-time Node.js
is still required (to run `npm install` and the precompile step), but in
`bundled`/`system` modes that build-time Node is not what the host runs.

## Requirements

- macOS or Linux
- [Node.js](https://nodejs.org/) and npm (e.g. `brew install node`, or your
  distro's package manager)
- `git`
- A Chromium-based browser (Chrome, Brave, Edge, Vivaldi, Chromium, Opera, ...)
- The Discord desktop app

## Install

> [!NOTE]  
> The installer supports homebrew installation. You can install it with the following command:  
> `brew install shapelayer/ytdp-host/ytdp-host`  
>  
> For detailed information of the formula, visit [here](https://github.com/ShapeLayer/homebrew-ytdp-host).

```sh
./scripts/install.sh
```

This will:

1. Clone/fetch the upstream repo into `vendor/` (pinned to a known-good tag).
2. Run `npm install` in `NodeHost/` (this also applies the required
   `discord-rpc` patch and generates `version.json`).
3. Provision the Node.js runtime according to `YTDP_NODE_MODE` (by default,
   download a bundled runtime into `build/runtime`).
4. Generate `build/YTDPhost`, a wrapper that launches `app.js` with that runtime.
5. Copy a Native Messaging manifest pointing at the wrapper into every
   installed Chromium browser's `NativeMessagingHosts` directory.

The OS is detected automatically (`uname`), and manifests are written to the
correct per-browser location:

- macOS: `~/Library/Application Support/<browser>/NativeMessagingHosts/`
- Linux: `${XDG_CONFIG_HOME:-~/.config}/<browser>/NativeMessagingHosts/`

The host executable, the NodeHost source, and (in bundled mode) the Node runtime
are copied to a stable install directory that is outside macOS
privacy-protected folders, and the manifest points there:

- macOS: `~/Library/Application Support/YouTubeDiscordPresence/`
- Linux: `${XDG_DATA_HOME:-~/.local/share}/YouTubeDiscordPresence/`

This matters because on macOS, Chrome can be silently blocked from launching a
native messaging host that lives under `~/Documents`, `~/Desktop`, `~/Downloads`
or iCloud Drive (TCC privacy protection). Staging into Application Support
means it works no matter where you cloned this installer. The browser still
relaunches the host automatically; you never run it by hand.

You still need the browser extension itself from the
[Chrome Web Store](https://chrome.google.com/webstore/detail/youtubediscordpresence/hnmeidgkfcbpjjjpmjmpehjdljlaeaaa);
this installer only sets up the desktop component. After installing, fully quit
and reopen your browser, and make sure Discord is running with
`Settings > Activity Privacy > Share my activity` enabled.

## Choosing the upstream version

By default the installer pins to a stable upstream tag for reproducibility.
Override with environment variables:

```sh
# Latest upstream main branch
YTDP_REF=main ./scripts/install.sh

# A specific tag or commit
YTDP_REF=1.7.0 ./scripts/install.sh

# A fork
YTDP_REPO=https://github.com/you/fork.git YTDP_REF=main ./scripts/install.sh
```

## Build only (no install)

```sh
./scripts/build.sh
```

Produces `build/YTDPhost` without touching any browser configuration.

## Uninstall

```sh
./scripts/uninstall.sh           # remove manifests + generated wrapper
./scripts/uninstall.sh --purge   # also delete vendor/ and build/
```

## How it works

```
browser extension  --(stdio, Chrome Native Messaging)-->  <install-dir>/YTDPhost
                                                              |
                                                              v
                                          node <install-dir>/NodeHost/src/app.js
                                                              |
                                                              v
                                  Discord IPC socket ($XDG_RUNTIME_DIR/$TMPDIR/discord-ipc-N)
```

(`build/` holds the freshly built artifacts; `install.sh` copies them to the
install directory and points the manifest there.)

The upstream `app.js` is platform-independent: `discord-rpc` resolves its IPC
socket path from `XDG_RUNTIME_DIR`/`TMPDIR` on non-Windows platforms (covering
both macOS and Linux), and the host speaks the platform-independent Native
Messaging stdio protocol.
