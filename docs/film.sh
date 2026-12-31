#!/bin/bash
# Films the README's pictures again, from the real app over a made-up desktop. Takes about three minutes.
#   docs/film.sh                 all of them
#   docs/film.sh tour stills     only these: tour, reach, search, shelf, music, stills
# Needs img2webp and cwebp (brew install webp). The windows it films stay behind everything else.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="$HOME/Library/Caches/com.hambleton.eave.build"
SCENES=("$@"); [ $# -gt 0 ] || SCENES=(tour reach search shelf music stills)
swift build -c release --scratch-path "$OUT/swift"

# Each scene is a process of its own; they'd fight over the stage, so one at a time, encoding as they finish.
for scene in "${SCENES[@]}"; do
  rm -rf "$OUT/film/$scene"
  "$OUT/swift/release/Eave" --showcase "$OUT/film" "$scene"
  (
    cd "$OUT/film/$scene"
    if [ "$scene" = stills ]; then
      for picture in *.png; do cwebp -quiet -q 90 -alpha_q 100 -m 6 "$picture" -o "$OLDPWD/docs/${picture%.png}.webp"; done
    else
      # frames.txt has a name and a duration on each line.
      # shellcheck disable=SC2046
      img2webp -loop 0 -lossy -q "${QUALITY:-95}" -m 4 $(awk '{print "-d", $2, $1 ".png"}' frames.txt) -o "$OLDPWD/docs/$scene.webp" >/dev/null
    fi
  ) &
done
wait
ls -lh docs/*.webp
