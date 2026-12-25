#!/bin/bash
# Tests of the backup engine on a made-up library. Run: bash tests/test_backup.sh
set -u
cd "$(dirname "$0")/.." || exit 1
ENGINE="$PWD/plugin/fcp-backup/backup.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/fcp-backup-test.XXXXXX") || exit 1
trap 'rm -rf "${T:?}"' EXIT
SQL="${FCP_BACKUP_SQLITE:-sqlite3}"
export HOME="$T/home" FCP_BACKUP_MIN_FREE_GB=0 FCP_BACKUP_PGREP="$T/pgrep"
[ "$(uname)" = Darwin ] || export FCP_BACKUP_LOCALE=C.UTF-8
DEST="$T/My Drive's fólder"
LIB="$HOME/Movies/Test Library.fcpbundle"; EVENT="$LIB/Esemény 1"; OUT="$DEST/FCP Backup/Test Library"
mkdir -p "$DEST" "$HOME/Downloads" "$T/restore" "$EVENT/Original Media" "$EVENT/Render Files" \
  "$EVENT/Transcoded Media/High Quality Media" "$EVENT/Transcoded Media/Proxy Media"
printf '#!/bin/bash\n[ -e "%s/fcp-is-running" ]\n' "$T" > "$T/pgrep"; chmod +x "$T/pgrep"

fails=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: expected '$2', got '$3'"; fails=$((fails + 1)); fi; }
run() { /bin/bash "$ENGINE" "$@" 2>/dev/null; }
sql() { python3 - "$1" "$2" <<'PY'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=wal")
c.execute("create table if not exists t(x)"); c.execute("insert into t values(?)", (sys.argv[2],)); c.commit()
PY
}
count() { find "$1" -type f -name "$2" 2>/dev/null | wc -l | tr -d ' '; }

sql "$LIB/CurrentVersion.flexolibrary" one; sql "$EVENT/CurrentVersion.fcpevent" event
echo video > "$EVENT/Original Media/clip a.mov"
echo song > "$EVENT/Original Media/Crickets.mp3"
echo linked > "$HOME/Downloads/sound.wav"; ln -s "$HOME/Downloads/sound.wav" "$EVENT/Original Media/sound.wav"
ln -s /missing.mov "$EVENT/Original Media/missing.mov"
echo render > "$EVENT/Render Files/r.mov"
echo opt > "$EVENT/Transcoded Media/High Quality Media/Crickets.mov"
echo opt > "$EVENT/Transcoded Media/High Quality Media/clip a.mov"
echo proxy > "$EVENT/Transcoded Media/Proxy Media/clip a.mov"

touch "$T/fcp-is-running"
check "first backup reports a save" SAVED "$(run backup "$DEST")"
check "files still being written are postponed" 0 "$(count "$OUT/Media" '*')"
python3 - "$LIB/CurrentVersion.flexolibrary" "$T/ready" <<'PY' &
import sqlite3, sys, time
c = sqlite3.connect(sys.argv[1], isolation_level=None)
c.execute("insert into t values('two')"); open(sys.argv[2], "w").close(); time.sleep(5)
PY
while [ ! -e "$T/ready" ]; do sleep 0.2; done
sleep 1
check "backup of an open database" SAVED "$(run backup "$DEST")"
wait
mv "$T/fcp-is-running" "$T/fcp-quit"
run backup "$DEST" >/dev/null; check "exit code after quitting" 0 $?
check "media copied, no renders, proxies or optimized video" 4 "$(count "$OUT/Media" '*')"
check "linked file copied in full" linked "$(cat "$OUT/Media/Esemény 1/Original Media/sound.wav")"
check "optimized audio copied" 1 "$(count "$OUT/Media/Esemény 1/Transcoded Media" 'Crickets.mov')"
check "nothing saved when nothing changed" "" "$(run backup "$DEST")"
check "missing original logged" 1 "$(grep -c 'original is missing.*missing.mov' "$HOME/Library/Logs/fcp-backup.log" | sed 's/[1-9][0-9]*/1/')"

for d in $(seq 10 29); do for h in 08 20; do touch "$OUT/Projects/2020-01-$d $h.00.00.tar.gz"; done; done
sql "$LIB/CurrentVersion.flexolibrary" three; sleep 1
run backup "$DEST" >/dev/null
check "old versions thinned out" 26 "$(count "$OUT/Projects" '*.tar.gz')"

NEWEST=$(find "$OUT/Projects" -name '*.tar.gz' | sort | tail -n 1)
RESTORED=$(run restore "$NEWEST" "$T/restore" | sed 's/^RESTORED://')
check "restored database" "$(printf 'one\ntwo\nthree')" "$(python3 -c 'import sqlite3,sys
for r in sqlite3.connect(sys.argv[1]).execute("select x from t"): print(r[0])' "$RESTORED/CurrentVersion.flexolibrary")"
check "restored media" video "$(cat "$RESTORED/Esemény 1/Original Media/clip a.mov")"
run restore "$NEWEST" "$T/restore" >/dev/null; check "existing library is not overwritten" 1 $?
mkdir "$T/r2"; FCP_BACKUP_MIN_FREE_GB=99999999 run restore "$NEWEST" "$T/r2" >/dev/null
check "restore refuses when space is low" 3 $?
check "nothing left behind" "" "$(ls -A "$T/r2")"

echo more > "$EVENT/Original Media/new.mov"
FCP_BACKUP_MIN_FREE_GB=99999999 run backup "$DEST" >/dev/null; check "low space reported" 3 $?
run backup "$DEST" >/dev/null; check "skipped media copied later" 1 "$(count "$OUT/Media" new.mov)"
run backup "$T/nowhere" >/dev/null; check "missing destination reported" 4 $?

OLD="$T/old"; mkdir -p "$OLD/FCP mentés/Test Library/Projektek" "$OLD/FCP mentés/Test Library/Media"
echo "$LIB" > "$OLD/FCP mentés/Test Library/forras.txt"
run backup "$OLD" >/dev/null
check "pre-1.0 folder layout is continued" 1 "$(count "$OLD/FCP mentés/Test Library/Projektek" '*.tar.gz')"
check "no parallel folder is created" no "$([ -e "$OLD/FCP Backup" ] && echo yes || echo no)"
check "snapshot tool available" ok "$("$SQL" "$RESTORED/CurrentVersion.flexolibrary" 'PRAGMA quick_check;')"

echo; if [ $fails = 0 ]; then echo "All tests passed"; else echo "$fails failed"; exit 1; fi
