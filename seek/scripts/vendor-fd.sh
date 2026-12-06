#!/usr/bin/env bash
#
# Vendor a pinned, universal `fd` binary into seek/Resources/bin/fd.
#
#   scripts/vendor-fd.sh 10.5.2      # fetch the pinned release, lipo both slices, write/verify the manifest
#   scripts/vendor-fd.sh --verify    # offline: verify the vendored binary against the manifest
#
# The manifest (Resources/fd-manifest.json) is the source of truth for the version and the
# SHA256 of every slice and of the resulting universal binary. Re-vendoring the pinned
# version must reproduce byte-identical output; a mismatch fails the script instead of
# silently shipping a different binary.
#
# Files produced:
#   Resources/bin/fd                    universal binary (arm64 + x86_64), mode 755
#   Resources/fd-manifest.json          version + per-arch/per-universal SHA256
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SEEK_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
MANIFEST="${SEEK_DIR}/Resources/fd-manifest.json"
BIN_DIR="${SEEK_DIR}/Resources/bin"
BIN="${BIN_DIR}/fd"
LICENSE_FILE="${SEEK_DIR}/Resources/ThirdPartyNotices/fd-LICENSE-MIT.txt"
UPSTREAM="https://github.com/sharkdp/fd"
ARCHES=(arm64 x86_64)

usage() {
    cat <<'EOF'
usage: vendor-fd.sh <version>     fetch + lipo + verify a pinned fd release (e.g. 10.5.2)
       vendor-fd.sh --verify      verify the vendored binary against Resources/fd-manifest.json
       vendor-fd.sh --help        this message

Environment:
  FD_DOWNLOAD_DIR   keep the downloaded archives in this directory instead of a temp dir
  CURL_OPTS         extra options passed to curl (default: --retry 3 --connect-timeout 20)
EOF
}

die() {
    echo "error: $*" >&2
    exit 1
}

note() {
    echo "==> $*"
}

# target triple + release asset name for a manifest arch key.
target_for_arch() {
    case "$1" in
    arm64) echo "aarch64-apple-darwin" ;;
    x86_64) echo "x86_64-apple-darwin" ;;
    *) die "unsupported arch '$1'" ;;
    esac
}

sha256_file() {
    # shasum is present on every macOS install; sha256sum is the Linux fallback.
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print $1}'
    else
        sha256sum "$1" | awk '{print $1}'
    fi
}

file_size() {
    stat -f '%z' "$1" 2>/dev/null || stat -c '%s' "$1"
}

manifest_get() {
    plutil -extract "$1" raw -o - "${MANIFEST}" 2>/dev/null || true
}

manifest_version() {
    manifest_get version
}

normalize_version() {
    local version="$1"
    version="${version#v}"
    [[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "invalid fd version '${1}' (expected e.g. 10.5.2)"
    echo "${version}"
}

json_array() {
    local out="" item
    for item in "$@"; do
        out+="${out:+, }\"${item}\""
    done
    echo "[${out}]"
}

write_manifest() {
    # $1 version, then arm64/x86_64 entries exported through VENDOR_* variables.
    local version="$1"
    cat >"${MANIFEST}.new" <<EOF
{
  "schemaVersion": 1,
  "name": "fd",
  "version": "${version}",
  "releaseTag": "v${version}",
  "upstream": "${UPSTREAM}",
  "releaseURL": "${UPSTREAM}/releases/tag/v${version}",
  "license": "MIT",
  "licenseFile": "Resources/ThirdPartyNotices/fd-LICENSE-MIT.txt",
  "vendorScript": "scripts/vendor-fd.sh",
  "binary": {
    "path": "Resources/bin/fd",
    "name": "fd",
    "architectures": $(json_array "${ARCHES[@]}"),
    "size": ${VENDOR_UNIVERSAL_SIZE},
    "sha256": "${VENDOR_UNIVERSAL_SHA}"
  },
  "slices": {
    "arm64": {
      "target": "$(target_for_arch arm64)",
      "asset": "fd-v${version}-aarch64-apple-darwin.tar.gz",
      "assetURL": "${UPSTREAM}/releases/download/v${version}/fd-v${version}-aarch64-apple-darwin.tar.gz",
      "assetSha256": "${VENDOR_ARM64_ASSET_SHA}",
      "sha256": "${VENDOR_ARM64_SHA}"
    },
    "x86_64": {
      "target": "$(target_for_arch x86_64)",
      "asset": "fd-v${version}-x86_64-apple-darwin.tar.gz",
      "assetURL": "${UPSTREAM}/releases/download/v${version}/fd-v${version}-x86_64-apple-darwin.tar.gz",
      "assetSha256": "${VENDOR_X86_64_ASSET_SHA}",
      "sha256": "${VENDOR_X86_64_SHA}"
    }
  }
}
EOF
    plutil -convert json -o /dev/null "${MANIFEST}.new" >/dev/null 2>&1 || {
        rm -f "${MANIFEST}.new"
        die "generated manifest is not valid JSON"
    }
    mv "${MANIFEST}.new" "${MANIFEST}"
    note "manifest written: ${MANIFEST#"${SEEK_DIR}"/} (fd ${version})"
}

verify_manifest_static() {
    [ -f "${MANIFEST}" ] || die "manifest missing: ${MANIFEST#"${SEEK_DIR}"/}"
    local version
    version="$(manifest_version)"
    [ -n "${version}" ] || die "manifest has no version: ${MANIFEST#"${SEEK_DIR}"/}"
    local path
    path="$(manifest_get binary.path)"
    [ "${path}" = "Resources/bin/fd" ] || die "manifest binary.path is '${path}', expected 'Resources/bin/fd'"
    local name
    name="$(manifest_get binary.name)"
    [ "${name}" = "fd" ] || die "manifest binary.name is '${name}', expected 'fd'"
    local sha
    sha="$(manifest_get binary.sha256)"
    [ -n "${sha}" ] || die "manifest has no binary.sha256"
    [ -f "${LICENSE_FILE}" ] || die "license file missing: ${LICENSE_FILE#"${SEEK_DIR}"/}"
    echo "${version}"
}

verify_binary() {
    local version="$1"
    [ -f "${BIN}" ] || die "bundled fd is missing: ${BIN#"${SEEK_DIR}"/}
       run 'scripts/vendor-fd.sh ${version}' to fetch fd ${version}"
    [ -x "${BIN}" ] || die "bundled fd is not executable: ${BIN#"${SEEK_DIR}"/} (run 'chmod 755' / re-vendor)"

    local expected actual
    expected="$(manifest_get binary.sha256)"
    actual="$(sha256_file "${BIN}")"
    [ "${expected}" = "${actual}" ] || die "bundled fd checksum mismatch
       expected ${expected}
       actual   ${actual}
       the binary does not match the pinned fd ${version}; re-run 'scripts/vendor-fd.sh ${version}'"

    local archs
    archs="$(lipo -archs "${BIN}" 2>/dev/null || true)"
    [ -n "${archs}" ] || die "bundled fd is not a Mach-O binary: ${BIN#"${SEEK_DIR}"/}"
    local arch slice_expected slice_actual thin
    for arch in "${ARCHES[@]}"; do
        case " ${archs} " in
        *" ${arch} "*) ;;
        *) die "bundled fd is missing the ${arch} slice (lipo -archs: ${archs})" ;;
        esac
        slice_expected="$(manifest_get "slices.${arch}.sha256")"
        [ -n "${slice_expected}" ] || continue
        thin="$(mktemp -t "fd-thin-${arch}")"
        lipo "${BIN}" -thin "${arch}" -output "${thin}" 2>/dev/null ||
            die "cannot extract the ${arch} slice from ${BIN#"${SEEK_DIR}"/}"
        slice_actual="$(sha256_file "${thin}")"
        rm -f "${thin}"
        [ "${slice_expected}" = "${slice_actual}" ] ||
            die "${arch} slice checksum mismatch
       expected ${slice_expected}
       actual   ${slice_actual}"
    done

    local reported
    reported="$("${BIN}" --version 2>/dev/null || true)"
    [ "${reported}" = "fd ${version}" ] ||
        die "bundled fd reports '${reported:-<no output>}', expected 'fd ${version}'"

    note "bundled fd OK: ${BIN#"${SEEK_DIR}"/} (fd ${version}, ${archs// /+}, $(file_size "${BIN}") bytes)"
}

vendor() {
    local version
    version="$(normalize_version "$1")"
    local manifest_version=""
    if [ -f "${MANIFEST}" ]; then
        manifest_version="$(manifest_version)"
    fi

    local work
    if [ -n "${FD_DOWNLOAD_DIR:-}" ]; then
        work="${FD_DOWNLOAD_DIR}"
        mkdir -p "${work}"
    else
        work="$(mktemp -d -t fd-vendor)"
        # shellcheck disable=SC2064
        trap "rm -rf '${work}'" EXIT
    fi

    local arch asset url archive extracted thin sha expected_slice_archive expected_slice_bin
    local thins=()
    for arch in "${ARCHES[@]}"; do
        asset="fd-v${version}-$(target_for_arch "${arch}").tar.gz"
        url="${UPSTREAM}/releases/download/v${version}/${asset}"
        archive="${work}/${asset}"
        if [ ! -f "${archive}" ]; then
            note "download ${url}"
            # shellcheck disable=SC2086
            curl -fSL --retry 3 --connect-timeout 20 ${CURL_OPTS:-} -o "${archive}" "${url}" ||
                die "download failed: ${url}"
        fi
        sha="$(sha256_file "${archive}")"
        if [ "${manifest_version}" = "${version}" ]; then
            expected_slice_archive="$(manifest_get "slices.${arch}.assetSha256")"
            if [ -n "${expected_slice_archive}" ] && [ "${expected_slice_archive}" != "${sha}" ]; then
                die "${asset} checksum mismatch
       expected ${expected_slice_archive}
       actual   ${sha}"
            fi
        fi
        rm -rf "${work:?}/${asset%.tar.gz}"
        mkdir -p "${work}/${asset%.tar.gz}"
        tar -xzf "${archive}" -C "${work}/${asset%.tar.gz}"
        extracted="${work}/${asset%.tar.gz}/fd-v${version}-$(target_for_arch "${arch}")/fd"
        [ -f "${extracted}" ] || die "fd binary not found inside ${asset}"
        thin="${work}/fd-${arch}"
        cp "${extracted}" "${thin}"
        chmod 755 "${thin}"
        if [ "${manifest_version}" = "${version}" ]; then
            expected_slice_bin="$(manifest_get "slices.${arch}.sha256")"
            if [ -n "${expected_slice_bin}" ]; then
                local thin_sha
                thin_sha="$(sha256_file "${thin}")"
                [ "${expected_slice_bin}" = "${thin_sha}" ] ||
                    die "${arch} fd binary checksum mismatch
       expected ${expected_slice_bin}
       actual   ${thin_sha}"
            fi
        fi
        thins+=("${thin}")
        case "${arch}" in
        arm64)
            VENDOR_ARM64_SHA="$(sha256_file "${thin}")"
            VENDOR_ARM64_ASSET_SHA="${sha}"
            ;;
        x86_64)
            VENDOR_X86_64_SHA="$(sha256_file "${thin}")"
            VENDOR_X86_64_ASSET_SHA="${sha}"
            ;;
        esac

        if [ -f "${extracted%fd}LICENSE-MIT" ]; then
            mkdir -p "$(dirname "${LICENSE_FILE}")"
            cp "${extracted%fd}LICENSE-MIT" "${LICENSE_FILE}"
        fi
    done

    if [ ! -f "${LICENSE_FILE}" ]; then
        # The tarball layout changed (or FD_DOWNLOAD_DIR carried a partial unpack): fetch the
        # licence straight from the pinned tag so the notice always ships.
        note "fetch licence from ${UPSTREAM}/raw/v${version}/LICENSE-MIT"
        mkdir -p "$(dirname "${LICENSE_FILE}")"
        # shellcheck disable=SC2086
        curl -fSL --retry 3 --connect-timeout 20 ${CURL_OPTS:-} -o "${LICENSE_FILE}" \
            "${UPSTREAM}/raw/v${version}/LICENSE-MIT" || die "could not fetch the fd licence"
    fi
    grep -q "MIT License" "${LICENSE_FILE}" || die "licence file does not look like the fd MIT licence"

    mkdir -p "${BIN_DIR}"
    local staged="${BIN}.staged"
    lipo -create -output "${staged}" "${thins[@]}" || die "lipo failed"
    chmod 755 "${staged}"
    local universal_sha archs
    universal_sha="$(sha256_file "${staged}")"
    archs="$(lipo -archs "${staged}")"
    for arch in "${ARCHES[@]}"; do
        case " ${archs} " in
        *" ${arch} "*) ;;
        *) die "lipo produced a binary without the ${arch} slice (${archs})" ;;
        esac
    done

    if [ "${manifest_version}" = "${version}" ]; then
        local expected_universal
        expected_universal="$(manifest_get binary.sha256)"
        [ "${expected_universal}" = "${universal_sha}" ] || die "universal fd checksum mismatch
       expected ${expected_universal}
       actual   ${universal_sha}
       lipo output is not reproducible from the pinned slices"
        mv "${staged}" "${BIN}"
    else
        VENDOR_UNIVERSAL_SHA="${universal_sha}"
        VENDOR_UNIVERSAL_SIZE="$(file_size "${staged}")"
        mv "${staged}" "${BIN}"
        write_manifest "${version}"
    fi
    chmod 755 "${BIN}"
    note "vendored: ${BIN#"${SEEK_DIR}"/} (fd ${version}, ${archs// /+})"
}

main() {
    [ $# -eq 1 ] || {
        usage
        exit 2
    }
    case "$1" in
    -h | --help | help)
        usage
        ;;
    --verify | verify | -V)
        local version
        version="$(verify_manifest_static)"
        verify_binary "${version}"
        ;;
    -*)
        usage
        exit 2
        ;;
    *)
        vendor "$1"
        ;;
    esac
}

main "$@"
