#!/bin/bash
# FCP Backup engine. Called by init.lua, but also usable from the Terminal:
#
#   bash backup.sh backup  <destination folder> [library.fcpbundle ...]
#   bash backup.sh restore <backup.tar.gz> <target folder>
#   bash backup.sh version
#
# Source libraries are only ever read, never modified.
# Exit codes: 0 ok, 1 error (see log), 2 usage, 3 not enough disk space, 4 destination unavailable

VERSION="1.1.0"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL="${FCP_BACKUP_LOCALE:-en_US.UTF-8}"
set -u

KEEP_RECENT="${FCP_BACKUP_KEEP_RECENT:-12}"   # newest versions that are always kept
KEEP_DAYS="${FCP_BACKUP_KEEP_DAYS:-14}"       # plus the last version of this many earlier days
MIN_FREE_GB="${FCP_BACKUP_MIN_FREE_GB:-10}"   # never fill the Mac's disk beyond this

STATE="$HOME/Library/Application Support/FCP Backup"
LOG="$HOME/Library/Logs/fcp-backup.log"
PGREP="${FCP_BACKUP_PGREP:-pgrep}"            # replaceable in tests
SQLITE="${FCP_BACKUP_SQLITE:-sqlite3}"

SAVED=0
LOW_SPACE=0

log() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*" >> "$LOG"; }

fcp_running() { "$PGREP" -f '/Final Cut Pro[^/]*\.app/Contents/MacOS/' >/dev/null; }

if [ "$(uname)" = Darwin ]; then
  file_size()  { stat -L -f %z "$1" 2>/dev/null; }
  file_ctime() { stat -L -f %c "$1" 2>/dev/null; }
else
  file_size()  { stat -L -c %s "$1" 2>/dev/null; }
  file_ctime() { stat -L -c %Z "$1" 2>/dev/null; }
fi

free_kb() { df -Pk "$1" | awk 'NR==2 {print $4}'; }

has_space() {   # has_space <folder> <KB needed>
  [ $(( $(free_kb "$1") - $2 )) -ge $(( MIN_FREE_GB * 1024 * 1024 )) ]
}

# True if nothing relevant in the library changed since the stamp file was made.
unchanged_since() {
  [ -e "$2" ] && [ -z "$(find "$1" \( -name 'Render Files' -o -name 'Proxy Media' \) -prune \
    -o -newer "$2" ! -name '*-shm' -print 2>/dev/null | head -n 1)" ]
}

# Copies a file unless the destination already has one of the same size.
# Returns 0 ok, 1 error, 2 still being written (retried in the next round)
copy_media() {
  local src="$1" dst="$2" size have
  size=$(file_size "$src") || { log "  ERROR: cannot read $src"; return 1; }
  have=$(file_size "$dst" || echo -1)
  [ "$size" = "$have" ] && return 0
  if fcp_running && [ $(( $(date +%s) - $(file_ctime "$src") )) -lt 60 ]; then return 2; fi
  if ! has_space "$HOME" $(( size / 1024 )); then
    LOW_SPACE=1; log "  LOW DISK SPACE, skipped: $src"; return 1
  fi
  if ! { mkdir -p "$(dirname "$dst")" && cp "$src" "$dst"; } 2>>"$LOG" || [ "$(file_size "$dst")" != "$size" ]; then
    rm -f "${dst:?}"; log "  ERROR: could not copy $src"; return 1
  fi
  log "  media: $(basename "$src")"
}

# True if an optimized file belongs to an audio clip (Crickets.mov <- Crickets.mp3).
# Optimized video and proxies are not backed up: Final Cut Pro can recreate them.
optimized_audio() {
  local event="${1%/Transcoded Media/*}" base ext
  base=$(basename "$1"); base="${base%.*}"
  for ext in mp3 m4a aac wav aif aiff caf flac MP3 M4A AAC WAV AIF AIFF CAF FLAC; do
    [ -e "$event/Original Media/$base.$ext" ] && return 0
  done
  return 1
}

# Consistent copy of a database, even while Final Cut Pro has it open.
snapshot_db() {
  local src="$1" dst="$2" suffix
  if "$SQLITE" -readonly -cmd '.timeout 5000' "$src" ".backup '${dst//\'/\'\'}'" >/dev/null 2>>"$LOG" &&
     [ "$("$SQLITE" "$dst" 'PRAGMA quick_check;' 2>/dev/null)" = ok ]; then return 0; fi
  rm -f "${dst:?}"
  fcp_running && return 1
  for suffix in '' -wal -journal; do   # a plain copy is safe when the library is closed
    if [ -e "$src$suffix" ]; then cp "$src$suffix" "$dst$suffix" 2>>"$LOG" || return 1; fi
  done
}

# Keeps the newest versions and the last version of earlier days.
prune_old() {
  local dir="$1"
  find "$dir" -maxdepth 1 -name '*.tar.gz' | sed 's#.*/##' | sort -r | {
    local n=0 days=0 last="" f day
    while IFS= read -r f; do
      n=$((n + 1)); day="${f:0:10}"
      [ $n -le "$KEEP_RECENT" ] && continue
      if [ "$day" != "$last" ]; then
        last="$day"; days=$((days + 1)); [ $days -le "$KEEP_DAYS" ] && continue
      fi
      rm -f "${dir:?}/${f:?}"
    done
  }
}

backup_library() {
  local dest="$1" lib="$2" name root out projects source key stamp stage hash d f rel archive rc bad=0
  name=$(basename "$lib" .fcpbundle)
  key=$(printf '%s|%s' "$dest" "$lib" | cksum | cut -d' ' -f1)
  stamp="$STATE/$key.stamp"
  unchanged_since "$lib" "$stamp" && return 0

  root="$dest/FCP Backup"
  [ -d "$dest/FCP mentés" ] && root="$dest/FCP mentés"   # layout of the pre-1.0 version
  out="$root/$name"; source=source.txt; projects=Projects
  [ -e "$out/forras.txt" ] && source=forras.txt
  if [ -e "$out/$source" ] && [ "$(cat "$out/$source")" != "$lib" ]; then out="$out ($key)"; source=source.txt; fi
  [ -d "$out/Projektek" ] && projects=Projektek
  { mkdir -p "$out/$projects" "$out/Media" && printf '%s\n' "$lib" > "$out/$source"; } 2>>"$LOG" ||
    { log "ERROR: cannot write to $out"; return 1; }
  touch "$stamp.new"

  # 1. Project data: snapshot, then a dated archive if anything really changed
  stage=$(mktemp -d "$STATE/stage.XXXXXX") || return 1
  tar -cf - --exclude '*/Original Media/*' --exclude '*/Render Files/*' --exclude '*/Transcoded Media/*' \
      --exclude '*/Analysis Files/*' --exclude '*/__Temp/*' --exclude '*.flexolibrary*' --exclude '*.fcpevent*' \
      -C "$(dirname "$lib")" "$(basename "$lib")" 2>>"$LOG" | tar -xf - -C "$stage" 2>>"$LOG"
  while IFS= read -r -d '' f; do
    rel="${f#"$lib"/}"
    mkdir -p "$(dirname "$stage/$name.fcpbundle/$rel")"
    snapshot_db "$f" "$stage/$name.fcpbundle/$rel" ||
      { log "ERROR: no consistent snapshot of $name / $rel"; rm -rf "${stage:?}"; return 1; }
  done < <(find "$lib" \( -name 'Original Media' -o -name 'Render Files' -o -name 'Transcoded Media' \
             -o -name 'Analysis Files' -o -name '__Temp' \) -prune -o -type f \
             \( -name '*.flexolibrary' -o -name '*.fcpevent' \) -print0)
  hash=$(cd "$stage" && find . -type f -exec shasum {} + | sort | shasum)
  if [ "$hash" != "$(cat "$STATE/$key.hash" 2>/dev/null)" ]; then
    archive="$out/$projects/$(date '+%Y-%m-%d %H.%M.%S').tar.gz"
    if tar -czf "$STATE/archive.tmp" -C "$stage" "$name.fcpbundle" 2>>"$LOG" &&
       cp "$STATE/archive.tmp" "$archive" 2>>"$LOG" &&
       [ "$(file_size "$archive")" = "$(file_size "$STATE/archive.tmp")" ]; then
      printf '%s\n' "$hash" > "$STATE/$key.hash"
      log "Saved: $name"; SAVED=1
      prune_old "$out/$projects"
    else
      log "ERROR: could not create the archive of $name"; rm -f "${archive:?}"; bad=1
    fi
    rm -f "${STATE:?}/archive.tmp"
  fi
  rm -rf "${stage:?}"

  # 2. Media: new files only. Files linked from elsewhere (e.g. Downloads) are copied in full.
  for d in "$lib"/*/"Original Media" "$lib"/*/"Analysis Files" "$lib"/*/"Transcoded Media/High Quality Media"; do
    [ -d "$d" ] || continue
    while IFS= read -r -d '' f; do
      case "$f" in */"High Quality Media"/*) optimized_audio "$f" || continue ;; esac
      copy_media "$f" "$out/Media/${f#"$lib"/}"; rc=$?
      if [ $rc = 1 ] || [ $bad = 0 ]; then bad=$rc; fi
    done < <(find -L "$d" -type f ! -name .DS_Store -print0)
    while IFS= read -r -d '' f; do
      log "  WARNING: original is missing (deleted or disconnected): ${f#"$lib"/}"
    done < <(find -L "$d" -type l -print0)
  done

  [ $bad = 1 ] && return 1
  [ $bad = 0 ] && mv "$stamp.new" "$stamp"
  return 0
}

already_running() {
  local pid
  pid=$(cat "$STATE/lock" 2>/dev/null) || return 1
  ps -p "$pid" -o command= 2>/dev/null | grep -q 'backup\.sh'
}

cmd_backup() {   # libraries in ~/Movies plus the ones given
  [ $# -ge 1 ] || usage
  local dest="${1%/}" lib failed=0; shift
  already_running && return 0
  echo $$ > "$STATE/lock"; trap 'rm -f "${STATE:?}/lock"' EXIT
  rm -rf "${STATE:?}"/stage.*   # left over from an interrupted run
  ls "$dest" >/dev/null 2>&1 || { log "ERROR: destination is not available: $dest"; return 4; }
  while IFS= read -r lib; do
    [ -d "$lib" ] || continue
    backup_library "$dest" "$lib" || failed=1
  done < <({ find "$HOME/Movies" -maxdepth 3 -name 'Final Cut Backups*' -prune \
               -o -name '*.fcpbundle' -prune -print 2>/dev/null
             for lib in "$@"; do printf '%s\n' "${lib%/}"; done; } | sort -u)
  [ $SAVED = 1 ] && echo SAVED
  [ $LOW_SPACE = 1 ] && return 3
  return $failed
}

cmd_restore() {
  [ -f "${1:-}" ] && [ -d "${2:-}" ] || usage
  local archive="$1" target="${2%/}" media inner lib work bytes
  media="$(dirname "$(dirname "$archive")")/Media"
  inner=$(tar -tzf "$archive" 2>>"$LOG" | sed -n '1s#/.*##p')
  case "$inner" in *.fcpbundle) ;; *) echo "Not an FCP Backup archive: $archive" >&2; return 1 ;; esac
  lib="$target/${inner%.fcpbundle} (restored $(basename "$archive" .tar.gz)).fcpbundle"
  [ -e "$lib" ] && { echo "Already exists: $lib" >&2; return 1; }

  bytes=$({ file_size "$archive"
            find "$media" -type f -print0 2>/dev/null | while IFS= read -r -d '' f; do file_size "$f"; done
          } | awk '{s += $1} END {printf "%.0f", s}')
  if ! has_space "$target" $(( bytes / 1024 )); then
    echo "Not enough disk space: $(( bytes / 1000000000 + 1 )) GB needed, plus $MIN_FREE_GB GB kept free" >&2
    log "Restore stopped, not enough disk space: $archive"; return 3
  fi

  work=$(mktemp -d "$target/.fcp-backup-restore.XXXXXX") || return 1
  if tar -xzf "$archive" -C "$work" 2>>"$LOG" &&
     { [ ! -d "$media" ] || cp -R "$media/." "$work/$inner/" 2>>"$LOG"; } &&
     mv "$work/$inner" "$lib"; then
    rmdir "$work"; log "Restored: $lib"; echo "RESTORED:$lib"
  else
    rm -rf "${work:?}"; log "ERROR: restore failed: $archive"
    echo "Restore failed, see $LOG" >&2; return 1
  fi
}

usage() { sed -n '2,7p' "$0" >&2; exit 2; }

mkdir -p "$STATE" "$(dirname "$LOG")" || exit 1
[ "$(file_size "$LOG" || echo 0)" -gt 2000000 ] && mv "$LOG" "$LOG.old"

command="${1:-}"; [ $# -gt 0 ] && shift
case "$command" in
  backup)  cmd_backup "$@" ;;
  restore) cmd_restore "$@" ;;
  version) echo "$VERSION" ;;
  *)       usage ;;
esac
