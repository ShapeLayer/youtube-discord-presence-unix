#!/usr/bin/env bash
#
# Shared helpers for the YouTubeDiscordPresence Unix (macOS + Linux) installer.
# Sourced by build.sh, install.sh and uninstall.sh.
#
# This file defines paths and helper functions only. It must not perform
# any side effects when sourced.

# --- Platform detection ------------------------------------------------------
case "$(uname -s)" in
    Darwin) YTDP_OS="macos" ;;
    Linux)  YTDP_OS="linux" ;;
    *)      printf 'ERROR: unsupported OS "%s". This installer supports macOS and Linux.\n' "$(uname -s)" >&2
            printf '       On Windows, use the upstream YTDPsetup.msi instead.\n' >&2
            exit 1 ;;
esac

# --- Upstream source ---------------------------------------------------------
# By default we pin to a known-good upstream tag for reproducibility.
# Override at runtime, e.g.:
#   YTDP_REF=main ./scripts/install.sh        # latest main branch
#   YTDP_REF=1.7.0 ./scripts/install.sh       # a specific tag
#   YTDP_REPO=https://github.com/you/fork.git ./scripts/install.sh
YTDP_REPO="${YTDP_REPO:-https://github.com/XFG16/YouTubeDiscordPresence.git}"
YTDP_REF="${YTDP_REF:-1.7.0}"

# --- Node runtime mode -------------------------------------------------------
# Controls which Node.js runtime the generated wrapper uses at runtime:
#   bundled : download a self-contained Node.js runtime into build/runtime and
#             always use it. Immune to the user later changing/removing their
#             system Node. (default)
#   system  : resolve `node` from PATH at runtime. Always tracks whatever Node
#             the user currently has. Requires Node to be on PATH when the
#             browser launches the host.
#   pinned  : hard-code the absolute path of the Node found at build time.
#             Breaks if that specific Node install is later moved/removed.
#
# Override at runtime, e.g.:
#   YTDP_NODE_MODE=system ./scripts/install.sh
#   YTDP_NODE_MODE=pinned ./scripts/install.sh
#   YTDP_NODE_VERSION=v20.18.1 ./scripts/install.sh   # for bundled mode
YTDP_NODE_MODE="${YTDP_NODE_MODE:-bundled}"
# Node.js version to download in bundled mode (must be a full "vX.Y.Z" tag).
YTDP_NODE_VERSION="${YTDP_NODE_VERSION:-v20.18.1}"

validate_node_mode() {
    case "${YTDP_NODE_MODE}" in
        bundled|system|pinned) ;;
        *) die "Invalid YTDP_NODE_MODE='${YTDP_NODE_MODE}'. Use one of: bundled, system, pinned." ;;
    esac
}

# --- Layout ------------------------------------------------------------------
# REPO_ROOT is this installer repo (the directory containing scripts/).
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR_DIR="${REPO_ROOT}/vendor"               # upstream checkout lives here
UPSTREAM_DIR="${VENDOR_DIR}/YouTubeDiscordPresence"
NODEHOST_DIR="${UPSTREAM_DIR}/NodeHost"
APP_JS="${NODEHOST_DIR}/src/app.js"

BUILD_DIR="${REPO_ROOT}/build"
WRAPPER="${BUILD_DIR}/YTDPhost"                 # generated launcher the browser execs
RUNTIME_DIR="${BUILD_DIR}/runtime"             # bundled Node.js runtime (bundled mode)
BUNDLED_NODE="${RUNTIME_DIR}/bin/node"

# --- Install location (outside TCC-protected folders) ------------------------
# The host executable referenced by the manifest must NOT live under macOS
# privacy-protected folders (~/Documents, ~/Desktop, ~/Downloads, iCloud Drive,
# etc.), otherwise Chrome may be blocked from launching it. install.sh copies
# the built artifacts here and points the manifest at this stable location.
if [ "${YTDP_OS}" = "macos" ]; then
    INSTALL_DIR="${HOME}/Library/Application Support/YouTubeDiscordPresence"
else
    INSTALL_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/YouTubeDiscordPresence"
fi
INSTALLED_WRAPPER="${INSTALL_DIR}/YTDPhost"
INSTALLED_NODEHOST="${INSTALL_DIR}/NodeHost"
INSTALLED_APP_JS="${INSTALLED_NODEHOST}/src/app.js"

TEMPLATE="${REPO_ROOT}/templates/com.ytdp.discord.presence.template.json"
MANIFEST_NAME="com.ytdp.discord.presence.json"

# Detect whether a path lives under a macOS TCC-protected location.
is_protected_path() {
    case "$1" in
        "${HOME}/Documents"/*|"${HOME}/Desktop"/*|"${HOME}/Downloads"/*) return 0 ;;
        "${HOME}/Library/Mobile Documents"/*|"${HOME}/Library/CloudStorage"/*) return 0 ;;
        *) return 1 ;;
    esac
}

# --- Browser Native Messaging host directories -------------------------------
# Both macOS and Linux register native hosts as JSON files in a per-browser
# "NativeMessagingHosts" directory; only the parent location differs.
browser_manifest_dirs() {
    local root
    if [ "${YTDP_OS}" = "macos" ]; then
        root="${HOME}/Library/Application Support"
        cat <<EOF
${root}/Google/Chrome/NativeMessagingHosts
${root}/Google/Chrome Beta/NativeMessagingHosts
${root}/Google/Chrome Canary/NativeMessagingHosts
${root}/Google/Chrome Dev/NativeMessagingHosts
${root}/Chromium/NativeMessagingHosts
${root}/BraveSoftware/Brave-Browser/NativeMessagingHosts
${root}/BraveSoftware/Brave-Browser-Beta/NativeMessagingHosts
${root}/Microsoft Edge/NativeMessagingHosts
${root}/Vivaldi/NativeMessagingHosts
${root}/Opera Software/Opera Stable/NativeMessagingHosts
${root}/Arc/User Data/NativeMessagingHosts
EOF
    else
        # Linux. Respect XDG_CONFIG_HOME when set.
        root="${XDG_CONFIG_HOME:-${HOME}/.config}"
        cat <<EOF
${root}/google-chrome/NativeMessagingHosts
${root}/google-chrome-beta/NativeMessagingHosts
${root}/google-chrome-unstable/NativeMessagingHosts
${root}/chromium/NativeMessagingHosts
${root}/BraveSoftware/Brave-Browser/NativeMessagingHosts
${root}/BraveSoftware/Brave-Browser-Beta/NativeMessagingHosts
${root}/microsoft-edge/NativeMessagingHosts
${root}/vivaldi/NativeMessagingHosts
${root}/opera/NativeMessagingHosts
EOF
    fi
}

# --- Logging -----------------------------------------------------------------
log()  { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- node discovery ----------------------------------------------------------
# The browser launches the native host without the user's interactive shell
# PATH, so we must resolve an absolute node path and bake it into the wrapper.
find_node() {
    if command -v node >/dev/null 2>&1; then
        command -v node
        return 0
    fi
    local candidate
    local candidates=(
        /usr/bin/node
        /usr/local/bin/node
        "${HOME}/.nvm/versions/node"/*/bin/node
        "${HOME}/.volta/bin/node"
        "${HOME}/.fnm"/*/bin/node
    )
    if [ "${YTDP_OS}" = "macos" ]; then
        candidates=(
            /opt/homebrew/bin/node
            /opt/local/bin/node
            "${candidates[@]}"
        )
    else
        candidates=(
            "${candidates[@]}"
            /snap/bin/node
            /usr/lib/node_modules/.bin/node
        )
    fi
    for candidate in "${candidates[@]}"; do
        if [ -x "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

# --- Bundled Node.js runtime download metadata -------------------------------
# Maps the current OS/arch to the official Node.js distribution tarball naming.
# Prints "<dist-os> <dist-arch> <ext>" (e.g. "darwin arm64 tar.gz").
node_dist_triplet() {
    local dist_os dist_arch ext
    case "${YTDP_OS}" in
        macos) dist_os="darwin"; ext="tar.gz" ;;
        linux) dist_os="linux";  ext="tar.xz" ;;
        *) die "Bundled Node download not supported on OS '${YTDP_OS}'." ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64) dist_arch="x64" ;;
        arm64|aarch64) dist_arch="arm64" ;;
        armv7l) dist_arch="armv7l" ;;
        ppc64le) dist_arch="ppc64le" ;;
        s390x) dist_arch="s390x" ;;
        *) die "Unsupported CPU architecture for bundled Node: $(uname -m). Try YTDP_NODE_MODE=system." ;;
    esac
    echo "${dist_os} ${dist_arch} ${ext}"
}

# Full download URL for the bundled Node.js runtime.
node_dist_url() {
    local triplet dist_os dist_arch ext
    triplet="$(node_dist_triplet)"
    dist_os="$(echo "${triplet}" | cut -d' ' -f1)"
    dist_arch="$(echo "${triplet}" | cut -d' ' -f2)"
    ext="$(echo "${triplet}" | cut -d' ' -f3)"
    echo "https://nodejs.org/dist/${YTDP_NODE_VERSION}/node-${YTDP_NODE_VERSION}-${dist_os}-${dist_arch}.${ext}"
}

# Download (if needed) and extract the bundled Node.js runtime into
# ${RUNTIME_DIR} so that ${BUNDLED_NODE} is an executable node binary.
provision_bundled_node() {
    # Skip if the correct version is already present.
    if [ -x "${BUNDLED_NODE}" ]; then
        local have
        have="$("${BUNDLED_NODE}" --version 2>/dev/null || true)"
        if [ "${have}" = "${YTDP_NODE_VERSION}" ]; then
            log "    bundled node already present: ${BUNDLED_NODE} (${have})"
            return 0
        fi
    fi

    local url triplet dist_os dist_arch ext base tmp archive
    url="$(node_dist_url)"
    triplet="$(node_dist_triplet)"
    dist_os="$(echo "${triplet}" | cut -d' ' -f1)"
    dist_arch="$(echo "${triplet}" | cut -d' ' -f2)"
    ext="$(echo "${triplet}" | cut -d' ' -f3)"
    base="node-${YTDP_NODE_VERSION}-${dist_os}-${dist_arch}"

    command -v tar >/dev/null 2>&1 || die "tar is required to unpack the bundled Node runtime."

    tmp="$(mktemp -d)"
    archive="${tmp}/${base}.${ext}"
    log "    downloading ${url}"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "${url}" -o "${archive}" || { rm -rf "${tmp}"; die "Failed to download Node runtime from ${url}"; }
    elif command -v wget >/dev/null 2>&1; then
        wget -q "${url}" -O "${archive}" || { rm -rf "${tmp}"; die "Failed to download Node runtime from ${url}"; }
    else
        rm -rf "${tmp}"
        die "Neither curl nor wget is available to download the bundled Node runtime."
    fi

    log "    extracting runtime"
    tar -xf "${archive}" -C "${tmp}" || { rm -rf "${tmp}"; die "Failed to extract Node runtime archive."; }

    rm -rf "${RUNTIME_DIR}"
    mkdir -p "$(dirname "${RUNTIME_DIR}")"
    mv "${tmp}/${base}" "${RUNTIME_DIR}"
    rm -rf "${tmp}"

    [ -x "${BUNDLED_NODE}" ] || die "Bundled Node runtime missing expected binary at ${BUNDLED_NODE}."
    if [ "${YTDP_OS}" = "macos" ]; then
        xattr -dr com.apple.quarantine "${RUNTIME_DIR}" 2>/dev/null || true
    fi
    log "    bundled node: ${BUNDLED_NODE} ($("${BUNDLED_NODE}" --version 2>/dev/null))"
}
