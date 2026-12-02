#!/bin/sh
# test/run.sh -- everything about the kit that a Mac can check.
#
#   test/run.sh [example ...]      default: the template's plugin and every example
#
# For each plugin:
#   1. its own main.c is built for the Mac and run against models of the
#      console, the card, the pads and the PSRAM (test/host/host.c), with a
#      script of inputs; what it showed, played, sent and wrote is checked
#   2. the lists it sent the console are played to the SDK's real Z80
#      kernel in headless MAME (tools/mame-replay.sh), and MAME's picture
#      must be the model's, pixel for pixel
# and for the card examples, on FAT16, FAT32 and exFAT images made by
# hdiutil, macOS's own fsck and a mount afterwards.
#
# Output in $TMPDIR/parrotcart-test (pictures: */screen.png).
# NO_MAME=1 skips step 2. Step 2 needs mame, sjasmplus and the ColecoVision
# BIOS, coleco.zip (MAME's name for it), which the kit doesn't have. Put
# coleco.zip in a folder of your own and name that folder in MAME_ROMPATH:
#   MAME_ROMPATH=$HOME/mame/roms test/run.sh
# or put it where MAME already looks: the rompath in its mame.ini, or with
# no mame.ini, a roms folder in the folder you run this from. Without it,
# step 2 is skipped and the script says why.
# What this can't check is the cart itself: USB, the real card, the PSRAM
# chip, timing on the bus. docs/testing.md has the console test plan.
set -e
kit=$(cd "$(dirname "$0")/.." && pwd)
out=${TMPDIR:-/tmp}/parrotcart-test
mkdir -p "$out"
status=0
have_mame=1
[ -n "$NO_MAME" ] && have_mame=0
command -v mame >/dev/null 2>&1 && command -v sjasmplus >/dev/null 2>&1 || have_mame=0
[ $have_mame = 1 ] || echo "(no MAME step: NO_MAME is set, or mame or sjasmplus isn't installed)"
# is the BIOS where MAME looks? (asked headless, as tools/mame-replay.sh runs MAME)
if [ $have_mame = 1 ] && ! SDL_VIDEODRIVER=dummy mame -verifyroms coleco ${MAME_ROMPATH:+-rompath "$MAME_ROMPATH"} \
        -video none -videodriver dummy -window -nomaximize -sound none \
        -nothrottle -skip_gameinfo -seconds_to_run 10 >/dev/null 2>&1; then
    have_mame=0
    echo "(no MAME step: MAME can't find the ColecoVision BIOS, coleco.zip, which isn't in the kit."
    echo " Put it in a folder and run MAME_ROMPATH=/path/to/that/folder test/run.sh, or put it in"
    echo " MAME's own rompath. docs/testing.md has more.)"
fi

# run NAME DIR -- with PC_* in the environment; then the log must match each
# remaining argument (a grep -E pattern). (sh keeps a function's PC_*=...
# after it returns: they are cleared, so one run's script isn't the next's.)
run() {
    run_one "$@"
    unset PC_SCRIPT PC_END PC_CARD PC_OPEN PC_ID PC_NO_PSRAM PC_NO_LAUNCH PC_NEED0 PC_NEED1 PC_NEED2 PC_NEED3
}
run_one() {
    name=$1; dir=$2; shift 2
    o=$out/$name
    rm -rf "$o"; mkdir -p "$o"
    printf '%s\n' "$name"
    [ -d "$dir" ] || { echo "  (not here: $dir)"; return 0; }
    if ! "$kit/test/host/build.sh" "$dir" "$o/run" 2>"$o/build.log"; then
        echo "  the Mac build FAILED:"; sed 's/^/    /' "$o/build.log" | head -20; status=1
        unset PC_SCRIPT PC_OPEN PC_CARD PC_NO_PSRAM PC_END PC_NEED0 PC_NEED1 PC_NEED2 PC_NEED3; return 0
    fi
    if grep -v '^ld: warning' "$o/build.log" | grep -q 'warning:'; then echo "  FAIL: warnings:"; grep 'warning:' "$o/build.log" | sed 's/^/    /' | head; status=1; fi
    PC_OUT=$o "$o/run" || status=1
    # (sh keeps a function's VAR=value prefixes set after it: not into the next run)
    unset PC_SCRIPT PC_OPEN PC_CARD PC_NO_PSRAM PC_END PC_NEED0 PC_NEED1 PC_NEED2 PC_NEED3
    for want in "$@"; do
        grep -Eq -- "$want" "$o/log.txt" || { echo "  FAIL: nothing in $o/log.txt matches: $want"; status=1; }
    done
    python3 -I "$kit/tools/png256.py" check "$o/screen.png" >/dev/null || { echo "  FAIL: screen.png isn't a 256x192 screenshot"; status=1; }
    if [ $have_mame = 1 ]; then
        if "$kit/tools/mame-replay.sh" "$o/lists.bin" "$o" 120 >"$o/mame.log" 2>&1 &&
           python3 -I "$kit/tools/png256.py" same "$o/screen.png" "$o/mame-256x192.png" >>"$o/mame.log" 2>&1; then
            echo "  MAME: the real kernel shows the same picture ($(grep -o '[0-9]* of [0-9]* lists run' "$o/mame.log"))"
            if grep -q 'longer than their TV frame' "$o/mame.log" && ! grep -q 'replay: 0 lists took longer' "$o/mame.log"; then
                echo "  FAIL in MAME: $(grep 'longer than' "$o/mame.log")"; status=1
            fi
        else
            echo "  FAIL in MAME:"; tail -3 "$o/mame.log" | sed 's/^/    /'; status=1
        fi
    fi
}

wanted() { [ -z "$ONLY" ] && return 0; case " $ONLY " in *" $1 "*) return 0 ;; esac; return 1; }
ONLY="$*"

# a card image: FILESYSTEM:LAYOUT:NAME -> $out/card-NAME.cdr, from a small
# tree, with more folders if asked (card SPEC /FOLDER ...)
card() {
    fsname=${1%%:*}; rest=${1#*:}; layout=${rest%%:*}; cname=${rest#*:}
    shift
    tree=$out/tree
    rm -rf "$tree" "$out/card-$cname.cdr"
    mkdir -p "$tree/NOTES" "$tree/PLUGINS"
    for d in "$@"; do mkdir -p "$tree$d"; done
    printf 'Hello from the card.\nThis is the first file.\n' > "$tree/A first file.txt"
    i=1; : > "$tree/NOTES/Long story.txt"
    while [ $i -le 60 ]; do echo "Line $i of a story long enough to scroll, and to wrap around the screen's 30 columns." >> "$tree/NOTES/Long story.txt"; i=$((i + 1)); done
    hdiutil create -quiet -srcfolder "$tree" -fs "$fsname" -layout "$layout" -size 64m -format UDTO -o "$out/card-$cname"
}

# a card image from a folder TREE as it is: FAT32 in an MBR, 64 MB, as the
# kit's tools/mkcard.sh makes one (tree_card TREE IMAGE.cdr)
tree_card() {
    rm -f "$2"
    hdiutil create -quiet -srcfolder "$1" -volname PARROTCART -fs "MS-DOS FAT32" -layout MBRSPUD -size 64m -format UDTO -o "${2%.cdr}"
}

# hdiutil detach, again with -force if the disk is busy (Spotlight, or
# another test's attach at the same moment)
detach() { hdiutil detach -quiet "$1" 2>/dev/null || { sleep 1; hdiutil detach -quiet -force "$1"; }; }

# macOS's opinion of an image the plugin wrote to: fsck, then the save
# file's bytes: 512 of them, starting with MAGIC, a run count at byte 8
# (card_check NAME FS RUNS [/PATH/OF.SAV MAGIC]: /SDCARD.SAV and PCSAVE1)
card_check() {
    cname=$1; fs=$2; runs=$3; save=${4:-/SDCARD.SAV}; magic=${5:-PCSAVE1}
    img=$out/card-$cname.cdr
    dev=$(hdiutil attach -nomount -readonly "$img" | awk '$1 ~ /s[0-9]+$/ {d = $1} END {print d}')
    whole=${dev%s*}
    case $fs in ExFAT) fsck_exfat -n "$dev" >"$out/fsck-$cname.log" 2>&1 || { echo "  FAIL: fsck_exfat"; status=1; } ;;
                *) fsck_msdos -n "$dev" >"$out/fsck-$cname.log" 2>&1 || { echo "  FAIL: fsck_msdos"; status=1; } ;; esac
    detach "$whole"
    mnt=$out/mnt-$cname
    mkdir -p "$mnt"
    hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mnt" "$img"
    got=$(python3 -I -c 'import struct,sys; d=open(sys.argv[1],"rb").read(); print(len(d), d[:len(sys.argv[2])].decode(), struct.unpack_from("<I", d, 8)[0])' "$mnt$save" "$magic" 2>&1) || true
    detach "$mnt"
    if [ "$got" = "512 $magic $runs" ]; then echo "  macOS: fsck clean, $save is 512 bytes, run $runs"
    else echo "  FAIL: $save on the Mac: $got (wanted run $runs)"; status=1; fi
}

# ---- the plugin in src/ (tools/new-plugin.py rewrites this part) ----
# Here, the screens it shows without its ROMs: no card, and a card with an
# empty /DKONGJR, on FAT32 and exFAT. The game itself can't run on this
# model, which allows a list one TV frame (its lists run back to back, a
# little longer than a frame): test/jr/check.sh tries the game against MAME.
if wanted donkey-kong-jr; then
    PC_END=3000 PC_SCRIPT="1000:key=1 1200:key= 1500:joy=up+fire 1800:joy=" \
        run donkey-kong-jr "$kit/src" 'note "DKJR: the set isn.t all there"' 'back to the menu' 'psg 80 00 9F A0 00 BF C0 00 DF FF'
    # the card images need macOS's hdiutil
    if command -v hdiutil >/dev/null 2>&1; then
        for spec in "MS-DOS FAT32:MBRSPUD:fat32" "ExFAT:GPTSPUD:exfat"; do
            card "$spec" /DKONGJR
            cname=${spec##*:}
            PC_CARD=$out/card-$cname.cdr PC_END=3000 \
                run "donkey-kong-jr-$cname" "$kit/src" 'note "DKJR: the set isn.t all there"' 'back to the menu'
        done
    else
        echo "  (no hdiutil: the card images are left out)"
    fi
fi
# The set the menu found (firmware 1.11, PC_NEED0) when it isn't Donkey
# Kong Jr.'s: the screen says which files are missing, and the menu is
# told it was the wrong one (cvsd_need_bad), so it asks for another next time
if wanted donkey-kong-jr-wrong && command -v hdiutil >/dev/null 2>&1; then
    rm -rf "$out/tree-wrong"; mkdir -p "$out/tree-wrong/MAME"
    python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "w").writestr("readme.txt", "not a ROM")' "$out/tree-wrong/MAME/dkongjr.zip"
    tree_card "$out/tree-wrong" "$out/card-wrong.cdr"
    PC_CARD=$out/card-wrong.cdr PC_NEED0=/MAME/dkongjr.zip PC_END=3000 \
        run donkey-kong-jr-wrong "$kit/src" 'note "DKJR: the set isn.t all there"' 'cvsd_need_bad\(0\): /MAME/dkongjr.zip'
fi
# With DKONGJR_ZIP=dkongjr.zip (the user's own set): the set where the menu
# found it, in a folder of the user's own. The game's lists are a little
# longer than this model's frame (they run back to back), which it fails,
# so only the loading is checked here: the game's own note after its
# first second (test/jr/check.sh tries the game against MAME).
if wanted donkey-kong-jr-need; then
  if [ -z "${DKONGJR_ZIP:-}" ]; then echo "donkey-kong-jr-need: no DKONGJR_ZIP, left out"; else
    rm -rf "$out/tree-need"; mkdir -p "$out/tree-need/MAME/roms"
    cp "$DKONGJR_ZIP" "$out/tree-need/MAME/roms/dkongjr.zip"
    tree_card "$out/tree-need" "$out/card-need.cdr"
    o=$out/donkey-kong-jr-need
    rm -rf "$o"; mkdir -p "$o"
    echo donkey-kong-jr-need
    if ! "$kit/test/host/build.sh" "$kit/src" "$o/run" 2>"$o/build.log"; then
        echo "  the Mac build FAILED:"; sed 's/^/    /' "$o/build.log" | head -20; status=1
    else
        PC_OUT=$o PC_CARD=$out/card-need.cdr PC_NEED0=/MAME/roms/dkongjr.zip PC_END=2000 "$o/run" >"$o/run.log" 2>&1 || true
        if grep -Eq 'note "DKJR [0-9]+/s' "$o/log.txt" && ! grep -q 'cvsd_need_bad' "$o/log.txt"; then
            echo "  the set from /MAME/roms/dkongjr.zip: the game runs, $(grep -Eo 'note "DKJR [^"]*"' "$o/log.txt" | tail -1)"
        else
            echo "  FAIL: the game didn't start (nothing in $o/log.txt matches: note \"DKJR [0-9]+/s)"; status=1
        fi
    fi
  fi
fi
# With DKONGJR_ZIP: the settings page (keypad 3, lib/dips). The plugin is
# built with DIPS_NO_CREATE (src/jrdips.c): it writes only into a
# dkongjr.dip that's there, as firmware 1.14's menu makes it, 16 zero
# bytes. (a) That file, read as MAME's defaults: lives set from 3 to 5 on
# the page, closed with 3; the file has them, fsck is clean, the board
# started again, and a game shows 4 lives waiting (the icons at the top
# right). (b) The same card again with the page left shut: 5 lives from the
# start. (c) A card with no file, the page never opened: none made, and 3
# lives. (e) A card with no file, lives set to 5: the page says the change
# isn't saved, the game starts again with them, and no file is made. (f)
# In a game, the page opened and closed with nothing changed, once with 3
# and once with fire (a jump): the page stays up while fire is held and
# closes when it's let go, so the game never sees it, and the two runs'
# lists are the same bytes. A third run presses fire just after the page
# has closed: Jr. jumps, so a jump would show. The
# game's lists are a little longer than this model's frame (they run back
# to back), which it fails: those failures are allowed, no others. The run
# that changes the file is played to the real kernel in MAME too.
jr_dips() {     # NAME CARD END SCRIPT: the run, then its own checks
    o=$out/$1
    rm -rf "$o"; mkdir -p "$o"
    echo "$1"
    PC_OUT=$o PC_CARD=$2 PC_NEED0=/ARCADE/dkongjr.zip PC_END=$3 PC_SCRIPT=$4 "$out/dkongjr-dips-run" >"$o/run.log" 2>&1 || true
    if ! grep -Eq 'note "DKJR [0-9]+/s' "$o/log.txt"; then echo "  FAIL: the game didn't run (no note \"DKJR N/s\")"; status=1; fi
    if grep FAIL "$o/log.txt" | grep -qv 'a list takes'; then
        echo "  FAIL: $(grep FAIL "$o/log.txt" | grep -v 'a list takes' | head -1)"; status=1
    fi
}
# the lit pixels in a box of a 256x192 screenshot (PNG X Y W H), or with a
# sixth argument the 8-pixel columns with any (a lives icon each)
lit() {
    python3 -I -c 'import struct, sys, zlib
d = open(sys.argv[1], "rb").read()
pos, idat = 8, b""
while pos < len(d):
    n, t = struct.unpack(">I4s", d[pos:pos + 8])
    if t == b"IHDR": w = struct.unpack(">I", d[pos + 8:pos + 12])[0]
    if t == b"IDAT": idat += d[pos + 8:pos + 8 + n]
    pos += 12 + n
raw = zlib.decompress(idat)                 # (host.c writes every line unfiltered)
x0, y0, ww, hh = map(int, sys.argv[2:6])
px = [(x, y) for y in range(y0, y0 + hh) for x in range(x0, x0 + ww) if raw[y * (w + 1) + 1 + x] > 1]
print(len({x // 8 for x, y in px}) if len(sys.argv) > 6 else len(px))' "$@"
}
lives() {       # NAME PNG WANT: the icons of the lives waiting, at the top right
    n=$(lit "$2" 216 56 40 8 cells) || n="?"
    if [ "$n" = "$3" ]; then echo "  $1: a game shows $n lives waiting"; else echo "  FAIL: $1: $n lives waiting, not $3"; status=1; fi
}
dip_bytes() {   # IMAGE: dkongjr.dip's bytes, or "none"
    mnt=$out/mnt-dkongjr; mkdir -p "$mnt"
    hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mnt" "$1"
    if [ -e "$mnt/ARCADE/dkongjr.dip" ]; then od -An -tx1 "$mnt/ARCADE/dkongjr.dip" | tr -d ' \n'; else echo none; fi
    detach "$mnt"
}
fsck_card() {   # IMAGE
    dev=$(hdiutil attach -nomount -readonly "$1" | awk '$1 ~ /s[0-9]+$/ {d = $1} END {print d}')
    if fsck_msdos -n "$dev" >"$1.fsck.log" 2>&1; then echo "  macOS: fsck clean"; else echo "  FAIL: fsck_msdos ($1.fsck.log)"; status=1; fi
    detach "${dev%s*}"
}
if wanted donkey-kong-jr-dips && command -v hdiutil >/dev/null 2>&1; then
  if [ -z "${DKONGJR_ZIP:-}" ]; then echo "donkey-kong-jr-dips: no DKONGJR_ZIP, left out"; else
    if ! "$kit/test/host/build.sh" "$kit/src" "$out/dkongjr-dips-run" 2>"$out/dkongjr-dips-build.log"; then
        echo "donkey-kong-jr-dips"; echo "  the Mac build FAILED:"; sed 's/^/    /' "$out/dkongjr-dips-build.log" | head -20; status=1
    else
        # (one line each: this model's script takes words apart by spaces only)
        open_page="2500:key=3 2600:key= 2900:snap=page 3000:joy=right 3100:joy= 3200:joy=right 3300:joy= 3500:snap=changed"
        open_page="$open_page 3600:key=3 3700:key= 5500:key=* 5650:key= 6500:key=1 6650:key= 21500:snap=lives"
        no_page="3500:key=* 3650:key= 4500:key=1 4650:key= 19500:snap=lives"
        rm -rf "$out/tree-dips"; mkdir -p "$out/tree-dips/ARCADE" "$out/tree-dips/PLUGINS"
        cp "$DKONGJR_ZIP" "$out/tree-dips/ARCADE/dkongjr.zip"
        tree_card "$out/tree-dips" "$out/card-nodips.cdr"
        cp "$out/card-nodips.cdr" "$out/card-notsaved.cdr"
        head -c 16 /dev/zero > "$out/tree-dips/ARCADE/dkongjr.dip"
        tree_card "$out/tree-dips" "$out/card-dips.cdr"
        # (a)
        jr_dips donkey-kong-jr-dips "$out/card-dips.cdr" 22000 "$open_page"
        o=$out/donkey-kong-jr-dips
        if grep -q 'settings not saved' "$o/log.txt"; then echo "  FAIL: the page's change wasn't saved"; status=1; fi
        dip=$(dip_bytes "$out/card-dips.cdr")
        case $dip in 444950530101820000000000000000*) echo "  macOS: /ARCADE/dkongjr.dip, the menu's, now has lives 5: $dip" ;;
        *) echo "  FAIL: /ARCADE/dkongjr.dip is $dip"; status=1 ;; esac
        fsck_card "$out/card-dips.cdr"
        if [ "$(lit "$o/changed.png" 0 152 256 8)" != 0 ]; then echo "  FAIL: the page says the change isn't saved"; status=1; fi
        lives donkey-kong-jr-dips "$o/lives.png" 4
        if [ $have_mame = 1 ]; then
            if "$kit/tools/mame-replay.sh" "$o/lists.bin" "$o" 120 >"$o/mame.log" 2>&1 &&
               python3 -I "$kit/tools/png256.py" same "$o/screen.png" "$o/mame-256x192.png" >>"$o/mame.log" 2>&1; then
                echo "  MAME: the real kernel shows the same picture ($(grep -o '[0-9]* of [0-9]* lists run' "$o/mame.log"))"
            else
                echo "  FAIL in MAME:"; tail -3 "$o/mame.log" | sed 's/^/    /'; status=1
            fi
        fi
        # (b)
        jr_dips donkey-kong-jr-dips-kept "$out/card-dips.cdr" 20000 "$no_page"
        lives donkey-kong-jr-dips-kept "$out/donkey-kong-jr-dips-kept/lives.png" 4
        # (c)
        jr_dips donkey-kong-jr-dips-none "$out/card-nodips.cdr" 20000 "$no_page"
        lives donkey-kong-jr-dips-none "$out/donkey-kong-jr-dips-none/lives.png" 2
        dip=$(dip_bytes "$out/card-nodips.cdr")
        if [ "$dip" = none ]; then echo "  macOS: no dkongjr.dip where the page was never opened"
        else echo "  FAIL: a card whose page was never opened has dkongjr.dip: $dip"; status=1; fi
        # (e)
        jr_dips donkey-kong-jr-dips-notsaved "$out/card-notsaved.cdr" 22000 "$open_page"
        o=$out/donkey-kong-jr-dips-notsaved
        if grep -q 'note "DKJR: settings not saved"' "$o/log.txt"; then echo "  the note: DKJR: settings not saved"
        else echo "  FAIL: no note that the change wasn't saved"; status=1; fi
        if [ "$(lit "$o/changed.png" 0 152 256 8)" -gt 0 ]; then echo "  the page: NOT SAVED: GET FIRMWARE 1.14 (row 19 lit)"
        else echo "  FAIL: the page doesn't say the change isn't saved"; status=1; fi
        lives donkey-kong-jr-dips-notsaved "$o/lives.png" 4
        dip=$(dip_bytes "$out/card-notsaved.cdr")
        if [ "$dip" = none ]; then echo "  macOS: no dkongjr.dip made (DIPS_NO_CREATE)"
        else echo "  FAIL: dkongjr.dip was made: $dip"; status=1; fi
        fsck_card "$out/card-notsaved.cdr"
        # (f) the page opened at 20000 in a game, closed with 3 or with fire
        # (pressed at 20300, let go at 20600)
        in_game="3500:key=* 3650:key= 4500:key=1 4650:key= 20000:key=3 20100:key= 20200:snap=page"
        after="20800:snap=after 21200:snap=later"
        jr_dips donkey-kong-jr-dips-close3 "$out/card-nodips.cdr" 22000 "$in_game 20300:key=3 20500:snap=closing 20600:key= $after"
        jr_dips donkey-kong-jr-dips-closefire "$out/card-nodips.cdr" 22000 "$in_game 20300:joy=fire 20500:snap=closing 20600:joy= $after"
        jr_dips donkey-kong-jr-dips-firejump "$out/card-nodips.cdr" 22000 "$in_game 20300:key=3 20600:key= 20650:joy=fire 20850:joy= $after"
        c3=$out/donkey-kong-jr-dips-close3 cf=$out/donkey-kong-jr-dips-closefire
        if cmp -s "$cf/page.png" "$cf/closing.png"; then echo "  the page stays up while fire is held"
        else echo "  FAIL: the page didn't stay up while fire was held"; status=1; fi
        if cmp -s "$c3/lists.bin" "$cf/lists.bin"; then echo "  closed with fire: the same lists as closed with 3 (no jump)"
        else echo "  FAIL: closing with fire gave other lists than closing with 3"; status=1; fi
        if cmp -s "$c3/later.png" "$out/donkey-kong-jr-dips-firejump/later.png"; then echo "  FAIL: fire just after the page closed made no jump"; status=1
        else echo "  fire just after the page closed: a jump (the picture differs)"; fi
        dip=$(dip_bytes "$out/card-nodips.cdr")
        if [ "$dip" = none ]; then echo "  macOS: still no dkongjr.dip (nothing changed)"
        else echo "  FAIL: dkongjr.dip was made: $dip"; status=1; fi
    fi
  fi
fi
if wanted donkey-kong-jr-usb; then
    PC_END=4000 PC_SCRIPT="2000:pad=south+l 2100:lstick=1500,-900 2200:rstick=-2048,2047 2400:pad=east+up 3800:snap=usb" \
        run donkey-kong-jr-usb "$kit/src" 'usb: the port is a host' 'back to the menu'
fi
# ---- the examples ----
# (left out with examples/: tools/new-plugin.py --examples keeps them)

[ $status = 0 ] && echo "all checks passed (pictures: $out/*/screen.png)"
exit $status
