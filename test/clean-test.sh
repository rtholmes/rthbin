#!/usr/bin/env bash
# https://github.com/rtholmes/rthbin
# version 2026-12-03
#
# Test for clean. It is not allowed to stop or open anything here: stand-ins
# for pgrep, pkill, osascript, open, and sleep go first on the PATH. They work
# on a made-up list of running processes and note each call, so the checks are
# about what clean would have stopped and opened, and in what order. Because
# sleep is one of them, the waits take no time.
#
# Usage: test/clean-test.sh
#
# Each check prints ok or FAIL, with what was expected under a FAIL. The script
# exits non-zero when any check fails.

set -u

bin="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Where the made-up Plex is installed, when a scenario installs it.
app="$work/Applications/Plex Media Server.app"

# The stand-ins keep their state here: procs lists the running processes as
# name, tab, command line; log lists the calls made; and the other files, when
# present, change how the made-up Plex behaves.
#   quit-takes        holds how many sleeps Plex takes to quit once asked
#   ignores-quit      Plex ignores being asked to quit
#   osascript-denied  macOS refuses to let osascript ask
#   unkillable        Plex survives being stopped by force
export STATE="$work/state"

mkdir "$work/bin"

# Removes the made-up Plex server and its helpers from the running processes.
cat >"$work/bin/_plex_exits" <<'EOF'
#!/bin/sh
grep -vF "Plex Media Server.app/" "$STATE/procs" >"$STATE/procs.new"
mv "$STATE/procs.new" "$STATE/procs"
EOF

# Plex has been asked to quit: it goes now, or after the sleeps in quit-takes.
cat >"$work/bin/_plex_quits" <<'EOF'
#!/bin/sh
if [ -e "$STATE/quit-takes" ]; then
	cp "$STATE/quit-takes" "$STATE/quitting"
else
	_plex_exits
fi
EOF

cat >"$work/bin/pgrep" <<'EOF'
#!/bin/sh
case "$1" in
-x) awk -F'\t' -v name="$2" '$1 == name { found = 1 } END { exit !found }' "$STATE/procs" ;;
-f) cut -f2 "$STATE/procs" | grep -qF -- "$2" ;;
esac
EOF

cat >"$work/bin/pkill" <<'EOF'
#!/bin/sh
echo "pkill $*" >>"$STATE/log"
case "$1 $2" in
"-9 -x")
	awk -F'\t' -v name="$3" '$1 == name { found = 1 } END { exit !found }' "$STATE/procs" || exit 1
	awk -F'\t' -v name="$3" '$1 != name' "$STATE/procs" >"$STATE/procs.new"
	mv "$STATE/procs.new" "$STATE/procs"
	;;
"-TERM -x") [ -e "$STATE/ignores-quit" ] || _plex_quits ;;
"-9 -f") [ -e "$STATE/unkillable" ] || _plex_exits ;;
esac
EOF

cat >"$work/bin/osascript" <<'EOF'
#!/bin/sh
echo "osascript $*" >>"$STATE/log"
[ ! -e "$STATE/osascript-denied" ] || exit 1
[ -e "$STATE/ignores-quit" ] || _plex_quits
EOF

# Notes whether Plex was opened while the old one was still running, which is
# the mistake that leaves it not running at all.
cat >"$work/bin/open" <<'EOF'
#!/bin/sh
if grep -qF "Plex Media Server.app/" "$STATE/procs"; then
	echo "open $* (too soon)" >>"$STATE/log"
else
	echo "open $*" >>"$STATE/log"
fi
printf 'Plex Media Server\t%s/Contents/MacOS/Plex Media Server\n' "$2" >>"$STATE/procs"
EOF

cat >"$work/bin/sleep" <<'EOF'
#!/bin/sh
echo "sleep $*" >>"$STATE/log"
[ -e "$STATE/quitting" ] || exit 0
left=$(($(cat "$STATE/quitting") - 1))
if [ "$left" -le 0 ]; then
	rm "$STATE/quitting"
	_plex_exits
else
	echo "$left" >"$STATE/quitting"
fi
EOF

chmod +x "$work/bin"/*
export PATH="$work/bin:$PATH"

failures=0

# Starts a scenario named $1: nothing is running, and Plex is not installed.
scenario() {
	rm -rf "$STATE" "$work/Applications"
	mkdir "$STATE"
	: >"$STATE/procs"
	: >"$STATE/log"
	echo "== $1"
}

# Adds a running process named $1 with the command line $2.
start() {
	printf '%s\t%s\n' "$1" "${2:-/usr/libexec/$1}" >>"$STATE/procs"
}

# Installs the made-up Plex, and starts it and its two helpers.
install_plex() {
	mkdir -p "$app"
}
start_plex() {
	start "Plex Media Server" "$app/Contents/MacOS/Plex Media Server"
	start "Plex Script Host" "Plex Plug-in [com.plexapp.system] $app/Contents/Resources/Plug-ins/Framework.bundle"
	start "Plex Tuner Service" "$app/Contents/MacOS/Plex Tuner Service $app/Contents/Resources/Tuner"
}

# Runs clean with the arguments given, leaving its output in $out, its error
# output in $err, its exit status in $status, the calls it made in $log, and
# the processes left running in $procs.
run() {
	out="$(CLEAN_PLEX_APP="$app" "$bin/clean" "$@" 2>"$work/err")"
	status=$?
	err="$(cat "$work/err")"
	log="$(cat "$STATE/log")"
	procs="$(cat "$STATE/procs")"
}

# Checks that $1 has a line matching the extended regular expression $2.
has() {
	if printf '%s\n' "$1" | grep -qE -- "$2"; then
		echo "ok   $3"
	else
		echo "FAIL $3: no line matches $2"
		printf '%s\n' "$1" | sed 's/^/       /'
		failures=$((failures + 1))
	fi
}

# Checks that $1 has no line matching $2.
lacks() {
	if printf '%s\n' "$1" | grep -qE -- "$2"; then
		echo "FAIL $3: a line matches $2"
		printf '%s\n' "$1" | sed 's/^/       /'
		failures=$((failures + 1))
	else
		echo "ok   $3"
	fi
}

# Checks that $1 is exactly $2.
same() {
	if [ "$1" = "$2" ]; then
		echo "ok   $3"
	else
		echo "FAIL $3"
		echo "     expected:"
		printf '%s\n' "$2" | sed 's/^/       /'
		echo "     got:"
		printf '%s\n' "$1" | sed 's/^/       /'
		failures=$((failures + 1))
	fi
}

# Checks that the exit status $1 is $2.
exits() {
	if [ "$1" -eq "$2" ]; then
		echo "ok   $3"
	else
		echo "FAIL $3: exit status was $1, not $2"
		failures=$((failures + 1))
	fi
}

scenario "nothing to stop, and no Plex"
run
same "$out" $'Microsoft AutoUpdate is not running\nmediaanalysisd is not running\ncorespotlightd is not running\nspotlightknowledged.updater is not running\nDone.' "each process is reported as not running"
same "$log" "" "nothing is stopped or opened"
exits "$status" 0 "and clean exits 0"

scenario "the slow processes are running"
start WallpaperAerialsExtension
start WallpaperVideoExtension
start "Microsoft AutoUpdate"
start mediaanalysisd
start corespotlightd
start spotlightknowledged.updater
start Finder
run
has "$out" '^Stopped Microsoft AutoUpdate$' "Microsoft AutoUpdate is stopped"
has "$out" '^Stopped mediaanalysisd$' "mediaanalysisd is stopped"
has "$out" '^Stopped corespotlightd$' "corespotlightd is stopped"
has "$out" '^Stopped spotlightknowledged\.updater$' "spotlightknowledged.updater is stopped"
same "$log" $'pkill -9 -x Microsoft AutoUpdate\npkill -9 -x mediaanalysisd\npkill -9 -x corespotlightd\npkill -9 -x spotlightknowledged.updater' "each by force, by its exact name"
lacks "$out" 'Wallpaper' "the wallpaper extensions are not mentioned"
same "$procs" $'WallpaperAerialsExtension\t/usr/libexec/WallpaperAerialsExtension\nWallpaperVideoExtension\t/usr/libexec/WallpaperVideoExtension\nFinder\t/usr/libexec/Finder' "and are left running, like everything else"
exits "$status" 0 "clean exits 0"

scenario "with -w, the wallpaper extensions are stopped too"
start WallpaperAerialsExtension
start WallpaperVideoExtension
start "Microsoft AutoUpdate"
start mediaanalysisd
start corespotlightd
start spotlightknowledged.updater
start Finder
run -w
has "$out" '^Stopped WallpaperAerialsExtension$' "the wallpaper extension is stopped"
has "$out" '^Stopped WallpaperVideoExtension$' "so is the one older versions of macOS have"
same "$log" $'pkill -9 -x Microsoft AutoUpdate\npkill -9 -x mediaanalysisd\npkill -9 -x corespotlightd\npkill -9 -x spotlightknowledged.updater\npkill -9 -x WallpaperAerialsExtension\npkill -9 -x WallpaperVideoExtension' "after the usual four"
same "$procs" $'Finder\t/usr/libexec/Finder' "and nothing else is touched"
exits "$status" 0 "clean exits 0"

scenario "with -w, only some of them are running, as on a current macOS"
start WallpaperAerialsExtension
start corespotlightd
run --wallpaper
same "$out" $'Microsoft AutoUpdate is not running\nmediaanalysisd is not running\nStopped corespotlightd\nspotlightknowledged.updater is not running\nStopped WallpaperAerialsExtension\nWallpaperVideoExtension is not running\nDone.' "the ones running are stopped and the rest reported"
same "$log" $'pkill -9 -x corespotlightd\npkill -9 -x WallpaperAerialsExtension' "and only the ones running are signalled"

scenario "Plex is running, and quits when asked"
install_plex
start_plex
start Plex "/Applications/Plex.app/Contents/MacOS/Plex"
start Plexamp "/Applications/Plexamp.app/Contents/MacOS/Plexamp"
run
has "$out" '^Asking Plex Media Server to quit$' "Plex is asked to quit"
has "$log" '^osascript -e quit app "Plex Media Server"$' "the way its own menu does"
lacks "$log" '^pkill -(9 -f|TERM)' "no signal is sent"
has "$log" "^open -a $app\$" "it is opened again, after the old one has gone"
same "$(printf '%s\n' "$log" | grep -c '^open ')" "1" "and only once"
has "$procs" '^Plex	/Applications/Plex.app' "the Plex player is left alone"
has "$procs" '^Plexamp	' "so is Plexamp"
has "$out" '^Done\.$' "clean says it is done"
exits "$status" 0 "and exits 0"

scenario "Plex takes three seconds to quit"
install_plex
start_plex
echo 3 >"$STATE/quit-takes"
run
same "$(printf '%s\n' "$log" | grep -c '^sleep 1$')" "3" "clean waits the three seconds"
lacks "$log" '^pkill -9 -f' "without resorting to force"
has "$log" "^open -a $app\$" "and opens it only once it has gone"

scenario "Plex ignores being asked to quit"
install_plex
start_plex
start Plex "/Applications/Plex.app/Contents/MacOS/Plex"
touch "$STATE/ignores-quit"
run
same "$(printf '%s\n' "$log" | grep -c '^sleep 1$')" "10" "clean waits ten seconds"
has "$out" '^Plex Media Server is still running after 10 seconds, so stopping it by force$' "says it is resorting to force"
has "$log" "^pkill -9 -f $app/\$" "and stops whatever runs from inside the app"
has "$log" "^open -a $app\$" "then opens it, once that has gone"
has "$procs" '^Plex	/Applications/Plex.app' "the Plex player is still left alone"
exits "$status" 0 "clean exits 0"

scenario "macOS refuses to let clean ask Plex to quit"
install_plex
start_plex
touch "$STATE/osascript-denied"
run
has "$log" '^pkill -TERM -x Plex Media Server$' "a TERM signal is sent instead"
lacks "$log" '^pkill -9 -f' "and that is enough, without force"
has "$log" "^open -a $app\$" "Plex is opened again"
exits "$status" 0 "clean exits 0"

scenario "Plex is installed but not running"
install_plex
run
lacks "$log" '^(osascript|pkill)' "there is nothing to quit or stop"
lacks "$out" 'Asking' "and clean does not say otherwise"
has "$log" "^open -a $app\$" "Plex is opened"
exits "$status" 0 "clean exits 0"

scenario "only a helper is left over from a Plex that crashed"
install_plex
start "Plex Tuner Service" "$app/Contents/MacOS/Plex Tuner Service $app/Contents/Resources/Tuner"
run
lacks "$log" '^osascript' "there is no Plex to ask"
has "$log" "^pkill -9 -f $app/\$" "the helper is stopped by force"
has "$log" "^open -a $app\$" "and Plex is opened once it has gone"

scenario "Plex cannot be stopped at all"
install_plex
start_plex
touch "$STATE/ignores-quit" "$STATE/unkillable"
run
has "$err" '^Could not stop Plex Media Server, so it was not reopened$' "clean says so"
lacks "$log" '^open ' "and does not open a second one"
lacks "$out" '^Done\.$' "it does not claim to be done"
exits "$status" 1 "and exits 1"

scenario "help, and a mistaken argument"
run -h
exits "$status" 0 "clean -h exits 0"
has "$out" '^Usage:$' "and prints the usage"
same "$log" "" "without stopping anything"
run --everything
exits "$status" 2 "an argument clean does not know exits 2"
has "$err" '^usage: clean \[-w\] \[-h\]$' "with a one-line usage"
same "$log" "" "and stops nothing"

echo
if [ "$failures" -eq 0 ]; then
	echo "All checks passed."
	exit 0
fi
echo "$failures check(s) failed."
exit 1
