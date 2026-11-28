#!/bin/bash
# Reel Reader: turns an Instagram reel (link or saved video file) into
# words and pictures Claude can read: a transcript of the sound, the caption,
# the words shown on screen, 8 still frames and one storyboard picture.
# Free tools only: yt-dlp, ffmpeg, whisper.cpp, tesseract (all from Homebrew).
#
#   reel https://www.instagram.com/reel/XXXX/     make a reel folder from a link
#   reel ~/Downloads/video.mp4                    same, from a saved video file
#   reel --install                                one-time setup (run from this file)
#   reel --check                                  say what is installed

set -u

APP_DIR="$HOME/.reel-reader"
MODEL_NAME="${REEL_MODEL:-ggml-base.en.bin}"
MODEL="$APP_DIR/$MODEL_NAME"
MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$MODEL_NAME"
FRAMES=8

say()  { printf '%s\n' "$*"; }
fail() { printf '\nProblem: %s\n' "$*" >&2; exit 1; }

find_whisper() {
  for c in whisper-cli whisper-cpp; do
    if command -v "$c" >/dev/null 2>&1; then echo "$c"; return 0; fi
  done
  return 1
}

# Where to save: Google Drive (so Claude can read it) if you have Drive on
# this Mac, otherwise the Desktop.
output_root() {
  if [ -n "${REEL_OUT:-}" ]; then echo "$REEL_OUT"; return; fi
  for d in "$HOME"/Library/CloudStorage/GoogleDrive-*/"My Drive"; do
    if [ -d "$d" ]; then echo "$d/Reels"; return; fi
  done
  echo "$HOME/Desktop/Reels"
}

check_tools() {
  local missing=""
  command -v yt-dlp  >/dev/null 2>&1 || missing="$missing yt-dlp"
  command -v ffmpeg  >/dev/null 2>&1 || missing="$missing ffmpeg"
  command -v ffprobe >/dev/null 2>&1 || missing="$missing ffmpeg"
  find_whisper       >/dev/null 2>&1 || missing="$missing whisper-cpp"
  if [ -n "$missing" ]; then
    fail "missing:$missing. Run this, then try again:
    brew install yt-dlp ffmpeg whisper-cpp tesseract"
  fi
  [ -f "$MODEL" ] || fail "the speech model is missing. Run:  reel --install"
}

do_install() {
  command -v brew >/dev/null 2>&1 || fail "Homebrew isn't installed yet. See step 3 of the setup guide."
  local bindir; bindir="$(brew --prefix)/bin"
  mkdir -p "$APP_DIR"
  [ "$0" -ef "$APP_DIR/reel.sh" ] || cp "$0" "$APP_DIR/reel.sh"
  chmod +x "$APP_DIR/reel.sh"
  ln -sf "$APP_DIR/reel.sh" "$bindir/reel" || fail "couldn't add the 'reel' command to $bindir"
  if [ ! -f "$MODEL" ]; then
    say "Downloading the free speech model (about 150 MB, one time only)..."
    curl -L --fail --progress-bar -o "$MODEL.part" "$MODEL_URL" || fail "the model download didn't work. Check your internet and run  reel --install  again."
    mv "$MODEL.part" "$MODEL"
  fi
  say ""
  say "Done. The 'reel' command is ready."
  say "Reels will be saved in: $(output_root)"
}

do_check() {
  for t in yt-dlp ffmpeg; do
    if command -v "$t" >/dev/null 2>&1; then say "OK       $t"; else say "MISSING  $t"; fi
  done
  if w=$(find_whisper); then say "OK       $w"; else say "MISSING  whisper-cpp"; fi
  if [ -f "$MODEL" ]; then say "OK       speech model"; else say "MISSING  speech model (run: reel --install)"; fi
  say "Saves to: $(output_root)"
}

download_reel() {   # $1 = link, $2 = folder
  local url="$1" dir="$2"
  local common=(--no-warnings --no-playlist -f "bv*+ba/b" --merge-output-format mp4
                -o "$dir/video.%(ext)s"
                --print-to-file "%(description)s" "$dir/.caption"
                --print-to-file "%(uploader)s (@%(channel)s)" "$dir/.who")
  say "Downloading the reel..."
  if yt-dlp -q "${common[@]}" "$url" 2>"$dir/.err"; then return 0; fi
  say "Instagram wants a sign-in. Trying with your Chrome sign-in..."
  say "(If your Mac asks for your password to let this read Chrome, type it and click Allow.)"
  rm -f "$dir/.caption" "$dir/.who"
  local browser="${REEL_BROWSER:-chrome}"
  if yt-dlp -q "${common[@]}" --cookies-from-browser "$browser" "$url" 2>>"$dir/.err"; then return 0; fi
  return 1
}

make_reel() {
  local src="$1"
  check_tools
  local whisper; whisper=$(find_whisper)
  local stamp; stamp=$(date +%Y-%m-%d_%H%M%S)
  local name dir video
  if [ -f "$src" ]; then
    name=$(basename "$src"); name="${name%.*}"
  else
    name=$(printf '%s' "$src" | sed -E 's#.*/(reel|reels|p|tv)/([A-Za-z0-9_-]+).*#\2#')
    case "$name" in http*|*/*) name="reel" ;; esac
  fi
  dir="$(output_root)/${stamp}_${name}"
  mkdir -p "$dir/frames" || fail "couldn't make the folder $dir"

  if [ -f "$src" ]; then
    ext="${src##*.}"; video="$dir/video.$ext"
    cp "$src" "$video" || fail "couldn't copy $src"
  else
    if ! download_reel "$src" "$dir"; then
      say ""
      say "Couldn't download that link. What Instagram said:"
      tail -3 "$dir/.err" >&2
      rm -rf "$dir"
      fail "save the reel to your Mac instead (screen record it), then run:  reel  and drag the video file into Terminal."
    fi
    # yt-dlp writes NA when Instagram didn't give a caption or name
    [ "$(cat "$dir/.caption" 2>/dev/null)" = "NA" ] && rm -f "$dir/.caption"
    if [ -f "$dir/.who" ]; then
      sed -i.bak 's/ (@NA)//' "$dir/.who" && rm -f "$dir/.who.bak"
      [ "$(cat "$dir/.who")" = "NA" ] && rm -f "$dir/.who"
    fi
    video=$(ls "$dir"/video.* 2>/dev/null | head -1)
    [ -n "$video" ] || fail "the download finished but no video file showed up."
  fi

  # Length of the video in seconds
  local dur; dur=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$video" 2>/dev/null)
  case "$dur" in ''|N/A) dur=0 ;; esac

  # --- Still frames, spread evenly through the reel ---
  say "Saving $FRAMES still frames..."
  local n=$FRAMES i t
  if awk -v d="$dur" 'BEGIN{exit !(d>0 && d<8)}'; then n=$(awk -v d="$dur" 'BEGIN{n=int(d); if(n<2)n=2; print n}'); fi
  for i in $(seq 1 "$n"); do
    t=$(awk -v d="$dur" -v i="$i" -v n="$n" 'BEGIN{t=(i-0.5)*d/n; if (t>d-0.5) t=d-0.5; if (t<0) t=0; printf "%.2f", t}')
    ffmpeg -v error -y -ss "$t" -i "$video" -frames:v 1 -vf "scale=720:-2" -q:v 3 \
      "$dir/frames/frame-$(printf %02d "$i")_at-${t%.*}s.jpg" </dev/null
  done
  # One picture with all frames side by side (easiest to send)
  local cols=4; [ "$n" -lt 4 ] && cols=$n
  local rows=$(( (n + cols - 1) / cols ))
  ffmpeg -v error -y -pattern_type glob -i "$dir/frames/frame-*.jpg" \
    -vf "scale=360:-2,tile=${cols}x${rows}:padding=6:color=white" -frames:v 1 -q:v 3 \
    "$dir/storyboard.jpg" </dev/null || say "(Couldn't make the storyboard picture; the single frames are still there.)"

  # --- Transcript of the sound ---
  say "Listening to the sound (this can take a minute)..."
  local has_audio; has_audio=$(ffprobe -v error -select_streams a -show_entries stream=index -of csv=p=0 "$video" 2>/dev/null)
  if [ -z "$has_audio" ]; then
    echo "(This video has no sound.)" > "$dir/transcript.txt"
  else
    ffmpeg -v error -y -i "$video" -vn -ar 16000 -ac 1 -c:a pcm_s16le "$dir/.audio.wav" </dev/null
    "$whisper" -m "$MODEL" -f "$dir/.audio.wav" -np -otxt -of "$dir/.plain" > "$dir/.timed.txt" 2>"$dir/.whisper-err"
    if [ -s "$dir/.timed.txt" ]; then
      sed -E 's/^\[([0-9:]+)\.[0-9]+ --> [0-9:.]+\][[:space:]]*/[\1] /' "$dir/.timed.txt" > "$dir/transcript.txt"
    else
      echo "(No speech found. It may be music only.)" > "$dir/transcript.txt"
    fi
  fi

  # --- Words shown on screen (needs tesseract; skipped if it isn't installed) ---
  if command -v tesseract >/dev/null 2>&1; then
    say "Reading the words on screen..."
    : > "$dir/onscreen-text.txt"
    for f in "$dir"/frames/frame-*.jpg; do
      # read each frame a few ways: dark-on-light, light-on-dark, block and scattered text
      ffmpeg -v error -y -i "$f" -vf "format=gray,scale=iw*2:-1" "$dir/.ocr.png" </dev/null
      ffmpeg -v error -y -i "$f" -vf "format=gray,negate,scale=iw*2:-1" "$dir/.ocr-neg.png" </dev/null
      { tesseract "$dir/.ocr.png" - --psm 3 2>/dev/null
        tesseract "$dir/.ocr.png" - --psm 11 2>/dev/null
        tesseract "$dir/.ocr-neg.png" - --psm 11 2>/dev/null
      } | tr -s ' ' | sed -E 's/^ +| +$//g' | grep -E '[A-Za-z]{3,}' >> "$dir/onscreen-text.txt"
    done
    rm -f "$dir/.ocr.png" "$dir/.ocr-neg.png"
    # keep each line once, in the order it first appeared
    awk '!seen[$0]++' "$dir/onscreen-text.txt" > "$dir/.ocr" && mv "$dir/.ocr" "$dir/onscreen-text.txt"
    [ -s "$dir/onscreen-text.txt" ] || echo "(No words found on screen.)" > "$dir/onscreen-text.txt"
  fi

  # --- Caption + one summary file for Claude ---
  {
    echo "REEL FOR CLAUDE"
    echo "Source: $src"
    [ -s "$dir/.who" ] && echo "Posted by: $(head -1 "$dir/.who")"
    awk -v d="$dur" 'BEGIN{ if (d>0) printf "Length: %d seconds\n", d+0.5 }'
    echo
    echo "CAPTION"
    if [ -s "$dir/.caption" ]; then cat "$dir/.caption"; else echo "(none, or it came from a saved file)"; fi
    echo
    echo "WHAT IS SAID (time stamps are minutes:seconds)"
    cat "$dir/transcript.txt"
    echo
    if [ -f "$dir/onscreen-text.txt" ]; then
      echo "WORDS ON SCREEN (read from the frames, may have typos)"
      cat "$dir/onscreen-text.txt"
      echo
    fi
    echo "PICTURES"
    echo "storyboard.jpg shows $n frames in order, left to right, top to bottom."
    echo "Single frames are in the frames folder, named by the second they come from."
  } > "$dir/FOR-CLAUDE.txt"
  [ -s "$dir/.caption" ] && cp "$dir/.caption" "$dir/caption.txt"
  rm -f "$dir"/.caption "$dir"/.who "$dir"/.err "$dir"/.audio.wav "$dir"/.plain.txt "$dir"/.timed.txt "$dir"/.whisper-err

  say ""
  say "Done. Saved to:"
  say "  $dir"
  case "$dir" in
    *GoogleDrive*) say "It's in your Google Drive, so just tell Claude: check my latest reel." ;;
    *) say "Send Claude FOR-CLAUDE.txt and storyboard.jpg from that folder." ;;
  esac
  [ "$(uname)" = "Darwin" ] && open "$dir" 2>/dev/null
  return 0
}

case "${1:-}" in
  --install) do_install ;;
  --check)   do_check ;;
  ""|-h|--help)
    say "Paste a reel link after the word reel, like this:"
    say "  reel https://www.instagram.com/reel/XXXX/"
    say "Or type  reel  and a space, then drag a video file into this window." ;;
  *) make_reel "$1" ;;
esac
