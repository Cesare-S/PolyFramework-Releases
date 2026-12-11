#!/bin/sh
set -eu

fail() { echo "poly installer: $*" >&2; exit 1; }

download() {
    curl -q --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 15 "$1" -o "$2"
}

fetch_binary() {
    asset=$1
    expected=$(awk -v file="$asset" '$2 == file {n++; hash=$1; if (NF != 2) exit 1} END {
        if (n != 1 || length(hash) != 64 || hash ~ /[^0-9a-f]/) exit 1
        print hash
    }' "$tmp/SHA256SUMS") || fail "missing or invalid checksum for $asset"
    download "$base/$asset" "$tmp/$asset"
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum < "$tmp/$asset")
    else
        actual=$(shasum -a 256 < "$tmp/$asset")
    fi
    [ "${actual%% *}" = "$expected" ] || fail "SHA-256 mismatch for $asset"
    chmod 755 "$tmp/$asset"
}

add_profile() {
    line='export PATH="$HOME/.local/bin:$PATH"'
    if ! grep -Fqx "$line" "$1" 2>/dev/null; then
        printf '\n%s\n' "$line" >> "$1"
    fi
}

install_poly() {
    case $(uname -s) in Linux) os=linux ;; Darwin) os=darwin ;; *) fail "use Linux, macOS or the Windows PowerShell installer" ;; esac
    case $(uname -m) in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) fail "unsupported CPU architecture: $(uname -m)" ;;
    esac
    if [ "$os" = darwin ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
        arch=arm64
    fi
    command -v curl >/dev/null || fail "install curl"
    command -v sha256sum >/dev/null || command -v shasum >/dev/null || fail "install sha256sum or shasum"

    dest=$HOME/.local/bin
    for candidate in "$dest" "$HOME/bin" /usr/local/bin; do
        case ":$PATH:" in
            *":$candidate:"*)
                if [ -w "$candidate" ] || { [ ! -e "$candidate" ] && [ "$candidate" != /usr/local/bin ]; }; then
                    dest=$candidate
                    break
                fi ;;
        esac
    done
    mkdir -p "$dest"
    tmp=$(mktemp -d "$dest/.poly-install.XXXXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    releases=https://github.com/Cesare-S/PolyFramework-Releases/releases
    version=${POLY_VERSION:-}
    if [ -z "$version" ]; then
        download "$releases/latest/download/VERSION" "$tmp/VERSION" || fail "unable to resolve the latest stable release"
        version=$(cat "$tmp/VERSION")
        case "$version" in *-*) fail "latest release marker must identify a stable version" ;; esac
    fi
    case "$version" in ''|*[!0-9A-Za-z.-]*) fail "invalid release version" ;; esac
    printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || fail "invalid release version"
    base=$releases/download/v$version
    download "$base/SHA256SUMS" "$tmp/SHA256SUMS"
    native=poly-$os-$arch
    fetch_binary "$native"
    [ "$("$tmp/$native" --version)" = "poly $version" ] || fail "unexpected executable version"
    companion=$dest/poly-linux-$arch-$version
    [ ! -d "$dest/poly" ] && [ ! -d "$companion" ] || fail "installation target is a directory"
    if [ "$os" != linux ]; then
        fetch_binary "poly-linux-$arch"
        mv -f "$tmp/poly-linux-$arch" "$companion"
    elif [ -f "$companion" ]; then
        # A previous source install may have left a sidecar for this version.
        cp "$tmp/$native" "$tmp/sidecar"
        mv -f "$tmp/sidecar" "$companion"
    fi
    mv -f "$tmp/$native" "$dest/poly"
    echo "Installed poly $version in $dest."
    case ":$PATH:" in
        *":$dest:"*) ;;
        *)
            add_profile "$HOME/.profile"
            shell_name=${SHELL:-sh}
            case "${shell_name##*/}" in
                zsh) add_profile "${ZDOTDIR:-$HOME}/.zshrc" ;;
                bash)
                    add_profile "$HOME/.bashrc"
                    if [ -f "$HOME/.bash_profile" ]; then add_profile "$HOME/.bash_profile"
                    elif [ -f "$HOME/.bash_login" ]; then add_profile "$HOME/.bash_login"; fi ;;
                fish)
                    mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d"
                    printf '%s\n' 'fish_add_path "$HOME/.local/bin"' > "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/poly-path.fish" ;;
            esac
            echo 'Open a new terminal or run: export PATH="$HOME/.local/bin:$PATH"' ;;
    esac
}

install_poly
