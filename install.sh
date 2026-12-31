#!/bin/bash
# Downloads the latest Eave, checks it, puts it in Applications and opens it. Run it again to update.
#   curl -fsSL https://raw.githubusercontent.com/nathanhambleton1/eave/main/install.sh | bash
#
# EAVE_FOLDER=~/Applications puts it somewhere else. EAVE_OPEN=no doesn't open it.
set -euo pipefail

main() {
  local from="https://github.com/nathanhambleton1/eave/releases/latest/download"
  local folder="${EAVE_FOLDER:-/Applications}" work major

  say() { printf '\033[38;2;255;123;114m>\033[0m %s\n' "$1"; }
  stop() { printf '\033[38;2;255;123;114mx\033[0m %s\n' "$1" >&2; exit 1; }

  [ "$(uname)" = Darwin ] || stop "Eave is a Mac app."
  major="$(sw_vers -productVersion | cut -d. -f1)"
  [ "$major" -ge 26 ] || stop "Eave needs macOS 26 or later. This Mac has $(sw_vers -productVersion)."
  mkdir -p "$folder"
  [ -w "$folder" ] || stop "This account can't write to $folder. Try: curl -fsSL https://raw.githubusercontent.com/nathanhambleton1/eave/main/install.sh | EAVE_FOLDER=~/Applications bash"

  work="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$work'" EXIT

  say "Downloading Eave"
  curl -fsSL --retry 2 "$from/Eave.zip" -o "$work/Eave.zip" || stop "The download didn't work. Check the connection and try again."
  curl -fsSL --retry 2 "$from/Eave.zip.sha256" -o "$work/Eave.zip.sha256" || stop "The download didn't work. Check the connection and try again."
  (cd "$work" && shasum -a 256 -c Eave.zip.sha256 >/dev/null 2>&1) || stop "The download is damaged. Nothing was changed; try again."
  ditto -x -k "$work/Eave.zip" "$work/app"
  codesign --verify --strict "$work/app/Eave.app" 2>/dev/null || stop "The app didn't pass its signature check. Nothing was changed."

  if [ -d "$folder/Eave.app" ]; then
    say "Replacing the version that's there. Your clipboard history and shelf stay."
    osascript -e 'if application id "com.hambleton.eave" is running then tell application id "com.hambleton.eave" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Eave >/dev/null || break; sleep 0.2; done
    rm -rf "$folder/Eave.app"
  fi
  ditto "$work/app/Eave.app" "$folder/Eave.app"

  if [ "${EAVE_OPEN:-yes}" = no ]; then
    say "Installed in $folder."
  else
    open "$folder/Eave.app"
    say "Done. Move the mouse to the notch, at the top of the screen."
  fi
}

# Everything is in a function so that half a download never runs.
main
