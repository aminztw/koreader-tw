#!/bin/sh
# Name: Install KOReaderTW
# Author: aminztw

# Standalone PC-free installer for KOReaderTW on jailbroken Kindles (PW2 and
# newer, including Véra / KindleHF devices). Works both via `curl ... | sh`
# (from kTerm or KOReader's terminal plugin) and as a library scriptlet placed
# in /mnt/us/documents/.

set -eu

REPOSITORY="${KOREADER_TW_REPO:-aminztw/koreader-tw}"
CHANNEL="${KOREADER_TW_CHANNEL:-stable}"
INSTALL_ROOT="${KOREADER_TW_INSTALL_ROOT:-/mnt/us}"
DOCUMENTS_DIR="${INSTALL_ROOT}/documents"
ARMHF_LOADER="${KOREADER_TW_ARMHF_LOADER:-/lib/ld-linux-armhf.so.3}"
STAGED_SCRIPTLET="${DOCUMENTS_DIR}/Install-KOReaderTW.sh"
INSTALLER_URL="${KOREADER_TW_INSTALLER_URL:-https://github.com/${REPOSITORY}/releases/latest/download/install-kindle.sh}"
INSTALLER_FALLBACK_URL="${KOREADER_TW_INSTALLER_FALLBACK_URL:-https://raw.githubusercontent.com/${REPOSITORY}/koreader-tw/product/scripts/install-kindle.sh}"

usage() {
    cat <<'EOF'
Usage: install-kindle.sh [--stable|--nightly]

Install or update KOReaderTW on a jailbroken Kindle (PW2 and newer).
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --stable)
            CHANNEL="stable"
            ;;
        --nightly | --development)
            CHANNEL="nightly"
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
    shift
done

case "${CHANNEL}" in
    stable | nightly) ;;
    *)
        echo "Unsupported channel: ${CHANNEL} (expected stable or nightly)." >&2
        exit 1
        ;;
esac

if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required to download KOReaderTW." >&2
    exit 1
fi

if ! command -v tar >/dev/null 2>&1; then
    echo "Error: tar is required to extract KOReaderTW." >&2
    exit 1
fi

if [ -n "${KOREADER_TW_TARGET:-}" ]; then
    TARGET="${KOREADER_TW_TARGET}"
elif [ -f "${ARMHF_LOADER}" ]; then
    TARGET="kindlehf"
else
    TARGET="kindlepw2"
fi

case "${TARGET}" in
    kindlehf | kindlepw2) ;;
    *)
        echo "Unsupported Kindle target: ${TARGET} (expected kindlehf or kindlepw2)." >&2
        exit 1
        ;;
esac

is_koreader_running() {
    if [ "${KOREADER_TW_IS_RUNNING:-}" = "1" ]; then
        return 0
    fi
    if [ "${KOREADER_TW_IS_RUNNING:-}" = "0" ]; then
        return 1
    fi

    for cmdline in /proc/[0-9]*/cmdline; do
        [ -r "${cmdline}" ] || continue
        [ "${cmdline}" = "/proc/$$/cmdline" ] && continue
        case "$(tr '\0' ' ' <"${cmdline}" 2>/dev/null || true)" in
            *reader.lua*)
                return 0
                ;;
        esac
    done

    return 1
}

is_staged_self() {
    [ -f "$0" ] || return 1
    [ "$(basename "$0")" = "$(basename "${STAGED_SCRIPTLET}")" ] || return 1
    script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
    [ "${script_dir}" = "${DOCUMENTS_DIR}" ]
}

require_https_url() {
    case "$1" in
        https://*) ;;
        *)
            echo "Error: Refusing non-HTTPS download URL: $1" >&2
            exit 1
            ;;
    esac
}

compute_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print tolower($1)}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print tolower($1)}'
    elif command -v openssl >/dev/null 2>&1; then
        openssl dgst -sha256 "$1" | awk '{print tolower($NF)}'
    else
        echo "Error: No SHA-256 tool found (expected sha256sum, shasum, or openssl)." >&2
        exit 1
    fi
}

fetch_release_sha256() {
    api_url="$1"
    asset_name="$2"
    api_json="${INSTALL_ROOT}/.koreader-tw-api.tmp.$$.json"
    curl -fsSL --retry 3 --connect-timeout 20 -H "Accept: application/vnd.github+json" "${api_url}" -o "${api_json}"
    digest="$(tr -d '\r\n' <"${api_json}" | awk -v asset="${asset_name}" '
    {
        gsub(/[[:space:]]+/, "")
        gsub(/\},\{/, "}\n{")
        n = split($0, parts, "\n")
        for (i = 1; i <= n; i++) {
            if (index(parts[i], "\"name\":\"" asset "\"") > 0 &&
                match(parts[i], /"digest":"sha256:[0-9a-fA-F]+"/)) {
                s = substr(parts[i], RSTART, RLENGTH)
                sub(/^"digest":"sha256:/, "", s)
                sub(/"$/, "", s)
                print tolower(s)
                exit
            }
        }
    }')"
    rm -f "${api_json}"
    printf '%s\n' "${digest}"
}

verify_sha256() {
    file_path="$1"
    expected="$2"
    label="$3"
    expected_lower="$(printf '%s' "${expected}" | tr '[:upper:]' '[:lower:]')"
    case "${expected_lower}" in
        '' | *[!0-9a-f]*)
            echo "Error: Invalid expected SHA-256 digest for ${label}." >&2
            exit 1
            ;;
    esac
    if [ "${#expected_lower}" -ne 64 ]; then
        echo "Error: Invalid expected SHA-256 length for ${label}." >&2
        exit 1
    fi
    actual="$(compute_sha256 "${file_path}")"
    if [ "${actual}" != "${expected_lower}" ]; then
        echo "Error: SHA-256 mismatch for ${label}." >&2
        echo "  Expected: ${expected_lower}" >&2
        echo "  Actual:   ${actual}" >&2
        exit 1
    fi
}

stage_scriptlet() {
    mkdir -p "${DOCUMENTS_DIR}"
    staged_tmp="${STAGED_SCRIPTLET}.tmp.$$"

    if [ -r "$0" ] && [ -f "$0" ]; then
        if is_staged_self; then
            return 0
        fi
        cp "$0" "${staged_tmp}"
    else
        require_https_url "${INSTALLER_URL}"
        if curl -fsSL --retry 3 --connect-timeout 20 "${INSTALLER_URL}" -o "${staged_tmp}"; then
            if [ -z "${KOREADER_TW_INSTALLER_URL:-}" ]; then
                script_sha="$(fetch_release_sha256 "https://api.github.com/repos/${REPOSITORY}/releases/latest" "install-kindle.sh")"
                if [ -z "${script_sha}" ]; then
                    rm -f "${staged_tmp}"
                    echo "Error: Could not obtain SHA-256 digest for install-kindle.sh." >&2
                    exit 1
                fi
                verify_sha256 "${staged_tmp}" "${script_sha}" "install-kindle.sh"
            fi
        else
            require_https_url "${INSTALLER_FALLBACK_URL}"
            curl -fsSL --retry 3 --connect-timeout 20 "${INSTALLER_FALLBACK_URL}" -o "${staged_tmp}"
        fi
    fi

    if [ ! -s "${staged_tmp}" ]; then
        rm -f "${staged_tmp}"
        echo "Error: Failed to stage the library installer script." >&2
        exit 1
    fi

    first_line="$(sed -n '1p' "${staged_tmp}")"
    if [ "${first_line}" != "#!/bin/sh" ]; then
        rm -f "${staged_tmp}"
        echo "Error: Downloaded installer script has an unexpected header." >&2
        exit 1
    fi

    mv "${staged_tmp}" "${STAGED_SCRIPTLET}"
    chmod 755 "${STAGED_SCRIPTLET}"
}

if is_koreader_running; then
    echo "KOReader is currently running; skipping direct overwrite to protect your installation."
    stage_scriptlet
    echo "Saved library installer to: ${STAGED_SCRIPTLET}"
    echo "Exit KOReader, then tap 'Install KOReaderTW' in your Kindle library."
    exit 0
fi

if [ "${CHANNEL}" = "nightly" ]; then
    ARCHIVE_ASSET="koreader-${TARGET}-latest-nightly.targz"
    RELEASE_API_URL="https://api.github.com/repos/${REPOSITORY}/releases/tags/nightly"
    DEFAULT_URL="https://github.com/${REPOSITORY}/releases/download/nightly/${ARCHIVE_ASSET}"
else
    ARCHIVE_ASSET="koreader-${TARGET}-latest-stable.targz"
    RELEASE_API_URL="https://api.github.com/repos/${REPOSITORY}/releases/latest"
    DEFAULT_URL="https://github.com/${REPOSITORY}/releases/latest/download/${ARCHIVE_ASSET}"
fi

if [ -n "${KOREADER_TW_ARCHIVE_URL:-}" ]; then
    URL="${KOREADER_TW_ARCHIVE_URL}"
    ARCHIVE_SHA256="${KOREADER_TW_ARCHIVE_SHA256:-}"
else
    URL="${DEFAULT_URL}"
    ARCHIVE_SHA256="${KOREADER_TW_ARCHIVE_SHA256:-auto}"
fi

require_https_url "${URL}"

mkdir -p "${INSTALL_ROOT}" "${DOCUMENTS_DIR}"
TMP_ARCHIVE="${INSTALL_ROOT}/.koreader-tw-install.tmp.$$.targz"

cleanup() {
    rm -f "${TMP_ARCHIVE}" "${INSTALL_ROOT}/.koreader-tw-api.tmp.$$.json"
}
trap cleanup EXIT INT TERM

echo "Downloading KOReaderTW (${CHANNEL}, ${TARGET})..."
curl -fsSL --retry 3 --connect-timeout 20 "${URL}" -o "${TMP_ARCHIVE}"

if [ "${ARCHIVE_SHA256}" = "auto" ]; then
    echo "Fetching SHA-256 digest for ${ARCHIVE_ASSET}..."
    ARCHIVE_SHA256="$(fetch_release_sha256 "${RELEASE_API_URL}" "${ARCHIVE_ASSET}")"
    if [ -z "${ARCHIVE_SHA256}" ]; then
        echo "Error: Could not obtain SHA-256 digest for ${ARCHIVE_ASSET} from GitHub Releases API." >&2
        exit 1
    fi
fi

echo "Verifying package integrity..."
if [ -n "${ARCHIVE_SHA256}" ]; then
    verify_sha256 "${TMP_ARCHIVE}" "${ARCHIVE_SHA256}" "KOReaderTW archive"
fi
tar -tzf "${TMP_ARCHIVE}" >/dev/null

echo "Extracting to ${INSTALL_ROOT}..."
tar -xzf "${TMP_ARCHIVE}" -C "${INSTALL_ROOT}"
rm -f "${TMP_ARCHIVE}"

if [ -f "${DOCUMENTS_DIR}/KOReader-TW.sh" ]; then
    chmod 755 "${DOCUMENTS_DIR}/KOReader-TW.sh"
fi

if is_staged_self; then
    rm -f "${STAGED_SCRIPTLET}"
fi

echo "KOReaderTW installation complete. Open 'KOReaderTW' from your Kindle library."
