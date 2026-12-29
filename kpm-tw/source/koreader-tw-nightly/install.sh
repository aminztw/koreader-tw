#!/bin/sh

# KPM invokes this from the unpacked package directory, so CHANNEL is part of
# this package.
set -eu

REPOSITORY="aminztw/koreader-tw"
PACKAGE_ID="koreader-tw-nightly"
CHANNEL="$(cat ./channel)"
TMP_DIR="/mnt/us/kmc/kpm/tmp"
TMP_ARCHIVE="${TMP_DIR}/${PACKAGE_ID}.targz"
TMP_API_JSON="${TMP_DIR}/${PACKAGE_ID}.api.json"

mkdir -p "${TMP_DIR}"

cleanup() {
    rm -f "${TMP_ARCHIVE}" "${TMP_API_JSON}"
}
trap cleanup EXIT INT TERM

compute_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print tolower($1)}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print tolower($1)}'
    elif command -v openssl >/dev/null 2>&1; then
        openssl dgst -sha256 "$1" | awk '{print tolower($NF)}'
    else
        echo "Error: No SHA-256 tool found." >&2
        exit 1
    fi
}

if [ -f /lib/ld-linux-armhf.so.3 ]; then
    TARGET="kindlehf"
else
    TARGET="kindlepw2"
fi

if [ "${CHANNEL}" = "nightly" ]; then
    ASSET="koreader-${TARGET}-latest-nightly.targz"
    API_URL="https://api.github.com/repos/${REPOSITORY}/releases/tags/nightly"
    URL="https://github.com/${REPOSITORY}/releases/download/nightly/${ASSET}"
else
    ASSET="koreader-${TARGET}-latest-stable.targz"
    API_URL="https://api.github.com/repos/${REPOSITORY}/releases/latest"
    URL="https://github.com/${REPOSITORY}/releases/latest/download/${ASSET}"
fi

echo "Installing KOReader TW (${CHANNEL}, ${TARGET})..."
curl -fsSL --retry 3 --connect-timeout 20 "${URL}" -o "${TMP_ARCHIVE}"

echo "Verifying SHA-256 checksum..."
curl -fsSL --retry 3 --connect-timeout 20 -H "Accept: application/vnd.github+json" "${API_URL}" -o "${TMP_API_JSON}"
EXPECTED_SHA256="$(tr -d '\r\n' <"${TMP_API_JSON}" | awk -v asset="${ASSET}" '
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
if [ "${#EXPECTED_SHA256}" -ne 64 ]; then
    echo "Error: Could not obtain valid SHA-256 digest for ${ASSET}." >&2
    exit 1
fi
ACTUAL_SHA256="$(compute_sha256 "${TMP_ARCHIVE}")"
if [ "${ACTUAL_SHA256}" != "${EXPECTED_SHA256}" ]; then
    echo "Error: SHA-256 mismatch for ${ASSET}." >&2
    exit 1
fi

tar -tzf "${TMP_ARCHIVE}" >/dev/null

# The Kindle release archive owns koreader/, extensions/, and
# documents/KOReader-TW.sh.
tar -xzf "${TMP_ARCHIVE}" -C /mnt/us
rm -f "${TMP_ARCHIVE}" "${TMP_API_JSON}"

if [ -f '/mnt/us/documents/KOReader-TW.sh' ]; then
    chmod 755 '/mnt/us/documents/KOReader-TW.sh'
fi

echo "KOReader TW installation complete."
