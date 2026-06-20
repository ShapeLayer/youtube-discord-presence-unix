#!/usr/bin/env bash
#
# uninstall.sh - Remove the Native Messaging manifest from all browsers and
#                delete the installed host (INSTALL_DIR) plus the build wrapper.
#                Leaves the vendored upstream checkout intact unless --purge.
#
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

PURGE=0
for arg in "$@"; do
    case "${arg}" in
        --purge) PURGE=1 ;;
        *) die "Unknown argument: ${arg} (supported: --purge)" ;;
    esac
done

log "==> Removing Native Messaging manifests"
REMOVED=0
while IFS= read -r dir; do
    [ -n "${dir}" ] || continue
    if [ -f "${dir}/${MANIFEST_NAME}" ]; then
        rm -f "${dir}/${MANIFEST_NAME}"
        log "    removed ${dir}/${MANIFEST_NAME}"
        REMOVED=$((REMOVED + 1))
    fi
done < <(browser_manifest_dirs)

if [ -e "${WRAPPER}" ]; then
    rm -f "${WRAPPER}"
    log "    removed build wrapper ${WRAPPER}"
fi

# Remove the staged install location (host wrapper, NodeHost, bundled runtime).
if [ -d "${INSTALL_DIR}" ]; then
    rm -rf "${INSTALL_DIR}"
    log "    removed installed host ${INSTALL_DIR}"
fi

if [ "${PURGE}" -eq 1 ]; then
    # BUILD_DIR also contains the bundled Node runtime (build/runtime), if any.
    rm -rf "${VENDOR_DIR}" "${BUILD_DIR}"
    log "    purged vendored upstream, build artifacts, and bundled runtime"
fi

log ""
log "Done. Removed ${REMOVED} manifest(s)."
