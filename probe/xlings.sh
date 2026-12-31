#!/usr/bin/env bash
# xlings.sh <release> <directory>: a home of the release before, updated to <release>, and what the release states.
set -u
release=$1; root=$2; mkdir -p "$root" && cd "$root" || exit 2
bad=0
# scenario <name> <exit code> <what its output must have> <command...>
scenario() {
  local name=$1 code=$2 want=$3; shift 3
  local s=$SECONDS log="$root/${name//[ \/]/-}.log" rc
  "$@" > "$log" 2>&1; rc=$?
  if [ "$rc" = "$code" ] && tr -d '\r' < "$log" | grep -qE -- "$want"; then
    echo "- ok   $name ($((SECONDS - s)) s)"
  else
    echo "- FAIL $name (exit code $rc, asked $code; $((SECONDS - s)) s)"; echo '```'; tail -30 "$log" | sed 's/\x1b\[[0-9;]*m//g'; echo '```'; bad=1
  fi
}
in_dir() { ( cd "$1" && shift && "$@" ); }
project() { mkdir -p "$1" && printf '[dependencies]\nfd = "10.4.2"\njq = "1.8.1"\n' > "$1/xlings.toml"; }

echo "- from $(xlings --version | head -1)"
# meson is a script that python runs: the clients from 2026.12.29.2 to 2027.1.1.1 left python without its commands.
[ "${RUNNER_OS:-Linux}" != Linux ] || bash -c 'cd / && xlings install meson -g -y' > meson.log 2>&1
scenario 'self update' 0 "^xlings $release" bash -c 'xlings self update && xlings --version'
scenario 'the update is the last one' 0 'up to date|latest|newest' xlings self update --check

if [ "${RUNNER_OS:-Linux}" = Linux ]; then
  scenario 'the home is repaired' 0 'status +.*OK' bash -c 'cd / && xlings self doctor --fix'
  scenario 'python has its commands' 0 '^Python 3' "$HOME/.xlings/subos/current/bin/python3" --version
  scenario 'and meson its own' 0 '^1\.' "$HOME/.xlings/subos/current/bin/meson" --version
  scenario 'another script of python' 0 '.' bash -c 'cd / && xlings install git-filter-repo -g -y'
  scenario 'leaves them all' 0 '^Python 3' bash -c 'cd ~/.xlings/subos/current/bin && ./meson --version && ./git-filter-repo --version && ./pip3 --version && ./python3 --version'
fi

# One payload, every scope (#813).
project a; project b
scenario 'a project installs its tools' 0 '.' in_dir a xlings install -y
scenario 'its versions run in it' 0 '10\.4\.2' in_dir a fd --version
scenario 'a second project takes them from the store' 0 '.' in_dir b xlings install -y
scenario 'they run in the second' 0 '1\.8\.1' in_dir b jq --version
scenario 'install -g of a tool the project has' 0 '.' in_dir a xlings install -g jq@1.8.1 -y
scenario 'the shell runs it' 0 '1\.8\.1' jq --version
scenario 'install -g without a version is the newest' 0 '.' in_dir a xlings install -g fd -y
scenario 'the shell runs the newest' 0 '10\.5' fd --version
scenario 'and the project keeps its own' 0 '10\.4\.2' in_dir a fd --version
scenario 'the second project does too' 0 '10\.4\.2' in_dir b fd --version
mkdir -p broken && printf '[dependencies\n' > broken/xlings.toml
scenario 'install -g beside a declaration that cannot be read' 0 '.' in_dir broken xlings install -g bat -y
scenario 'the shell runs that one' 0 'bat 0' bat --version

# An index that is not refreshed says so (#814).
scenario 'update' 0 'index' xlings update
scenario 'update with no way to the sources' 1 'not refreshed|failed to sync' env https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 http_proxy=http://127.0.0.1:9 HTTP_PROXY=http://127.0.0.1:9 xlings update
scenario 'a package is found all the same' 0 'ripgrep' env https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 xlings info ripgrep
scenario 'update again' 0 'index' xlings update
scenario 'self doctor' 0 '.' xlings self doctor

# A start of which nothing is kept: no home of the user, and a cache beneath a file (design 2026-12-28, D257).
: > nothing
bare=(env -u HOME -u USERPROFILE -u LOCALAPPDATA -u XDG_CACHE_HOME "OKRUN_CACHE=$root/nothing/cache" "XLINGS_HOME=$(cd ~/.xlings && { pwd -W 2> /dev/null || pwd; })")
scenario 'xlings starts where nothing is kept' 0 "^xlings $release" "${bare[@]}" xlings --version
scenario 'and a command of its home does' 0 '1\.8\.1' "${bare[@]}" jq --version

# The list is of one scope (#819, D261); a project keeps a command the shell had first (D264), and a home forgets a
# payload with it (D262).
scenario 'the shell lists what it has' 0 'bat' bash -c 'cd / && xlings list'
scenario 'and not the version of a project' 0 '^only its own$' bash -c 'cd / && if xlings list | grep -q "10\.4\.2"; then xlings list; else echo "only its own"; fi'
scenario 'they are counted' 0 'more in other SubOSes and projects' bash -c 'cd / && xlings list'
scenario 'all of them are asked for' 0 '10\.4\.2' bash -c 'cd / && xlings list --all'
mkdir -p d && printf '[dependencies]\nripgrep = "15.2.0"\n' > d/xlings.toml
scenario 'one version of the shell and a project' 0 '.' bash -c 'cd / && xlings install ripgrep@15.2.0 -g -y && cd "$1" && xlings install -y' _ "$root/d"
scenario 'the shell removes it' 0 '.' bash -c 'cd / && xlings remove ripgrep -g -y'
scenario 'the project runs it' 0 '15\.2\.0' in_dir d rg --version
scenario 'the project removes it' 0 'removed' in_dir d xlings remove ripgrep -y
scenario 'no broken payload is reported' 0 '^none broken$' bash -c 'cd / && if xlings self doctor | grep -i "ripgrep"; then exit 1; else echo "none broken"; fi'

# A drive's root is a name, and a start does not need to write the home (design 2026-12-28).
case "${RUNNER_OS:-Linux}" in
  Windows)
    [ "${RUNNER_ARCH:-X64}" = ARM64 ] || for from in /d/ /c/; do   # mingw-w64 is x86_64's
      at=${from//\//}
      scenario "a command at another version, from drive $at" 0 'gcc' bash -c "cd $from && xlings install mingw-w64@13.0.0 -g -y > /tmp/i282 2>&1; rc=\$?; cat /tmp/i282; ! grep -q 'not in effect' /tmp/i282 && [ \$rc = 0 ] && gcc --version"
      scenario "and removed from drive $at" 0 '.' bash -c "cd $from && xlings remove mingw-w64 -y"
    done ;;
  Linux)
    # The program a shim starts is the caller's process, where the home can be written and where it is only read.
    printf '#!/bin/sh\nexec python3 -c "import os, sys; print(\\"same process\\", os.getpid() == int(sys.argv[1]), \\"same group\\", os.getpgrp() == int(sys.argv[2]))" $$ "$(cut -d" " -f5 /proc/$$/stat)"\n' > same.sh; chmod +x same.sh
    scenario 'a python of the shell' 0 '.' xlings install python -g -y
    scenario 'a start is the process of its caller' 0 'same process True same group True' ./same.sh
    scenario 'a start leaves nothing in the home' 0 '^none$' bash -c '[ -e "$HOME/.xlings/data/runtimedir/exec" ] && ls "$HOME/.xlings/data/runtimedir/exec" | grep . || echo none'
    scenario 'nor does it need to write there' 0 'same process True same group True' \
      sudo unshare -m bash -c "mount -o bind '$HOME/.xlings' '$HOME/.xlings' && mount -o remount,bind,ro '$HOME/.xlings' && exec sudo -u '$(id -un)' env HOME='$HOME' PATH='$PATH' '$root/same.sh'" ;;
esac

# A package is its namespace and its name (#816): one called as a package of the official index is, beside it.
recipe() {   # <index> <name> <command>
  mkdir -p "$1/pkgs/${2:0:1}"; echo 'xim_indexrepos = {}' > "$1/xim-indexrepos.lua"
  cat > "$1/pkgs/${2:0:1}/acme-$2.lua" <<LUA
package = { spec = '1', namespace = 'acme', name = '$2', description = 'a package of another index', type = 'package',
    archs = { 'x86_64', 'aarch64' }, programs = { '$3' },
    xpm = { linux = { ['3.0.0'] = {} }, macosx = { ['3.0.0'] = {} }, windows = { ['3.0.0'] = {} } } }
import('xim.libxpkg.pkginfo')
import('xim.libxpkg.xvm')
function install()
    local bin = path.join(pkginfo.install_dir(), 'bin')
    os.tryrm(pkginfo.install_dir())
    os.mkdir(bin)
    if os.host() == 'windows' then io.writefile(path.join(bin, '$3.cmd'), '@echo acme $2 3.0.0\r\n')
    else io.writefile(path.join(bin, '$3'), '#!/bin/sh\necho acme $2 3.0.0\n') os.exec('chmod +x "' .. path.join(bin, '$3') .. '"') end
    return true
end
function config() xvm.add('$3', { bindir = path.join(pkginfo.install_dir(), 'bin') }) return true end
function uninstall() xvm.remove('$3') return true end
LUA
}
recipe "$root/acme" jq jq; recipe "$root/acme" gone gone; recipe "$root/acme" suite tool
place=$root/acme; command -v cygpath > /dev/null && place=$(cygpath -m "$place")
mkdir -p c && printf '[dependencies]\njq = "1.8.1"\n"acme:jq" = "3.0.0"\n"acme:gone" = "3.0.0"\n"acme:suite" = "3.0.0"\n\n[[index]]\nname = "acme"\nurl = "%s"\n' "$place" > c/xlings.toml
scenario 'an index of the project' 0 'index' in_dir c xlings update
scenario 'both packages of one name are installed' 0 '.' in_dir c xlings install -y
scenario 'both are listed' 0 'acme:jq' in_dir c xlings list
scenario 'the official one serves the command' 0 '1\.8\.1' in_dir c jq --version
scenario 'the other one is chosen' 0 '.' in_dir c xlings use jq acme:3.0.0
[ "${RUNNER_OS:-Linux}" = Windows ] || scenario 'and runs' 0 'acme jq 3\.0\.0' in_dir c jq --version
scenario 'remove of the bare name is the official one' 0 'xim:jq@1\.8\.1 (removed|detached)' in_dir c xlings remove jq -y
scenario 'then of the one that is left' 0 'acme:jq@3\.0\.0 removed' in_dir c xlings remove jq -y
scenario 'the shell keeps its own' 0 '1\.8\.1' jq --version
scenario 'a package by its command' 0 'acme:suite@3\.0\.0 removed' in_dir c xlings remove tool -y
rm "$root/acme/pkgs/g/acme-gone.lua"
scenario 'the index without a recipe it had' 0 'index' in_dir c xlings update
scenario 'its package is removed all the same' 0 'gone@3\.0\.0 removed' in_dir c xlings remove acme:gone -y

# What 2026.12.31.1 states (design 2026-12-31): how a hook is held is recorded, a program bound to its dependencies finds
# their files, further files of a recipe come by their digest, and a wrong text of a project is refused with its line.
hooks() { grep -rh '"start":"hook"' "$HOME/.xlings/logs/ops" | tail -1; }
scenario 'how a hook was held is recorded' 0 '"held":\[' hooks
echo "- hooks here: $(hooks | grep -oE '"(backend|boundary)":"[^"]*"|"held":\[[^]]*\]|"reason":"[^"]*"' | tr '\n' ' ' | cut -c1-300)"
if xlings info git-sizer | grep -qE "archs.*(aarch64|arm64)" || [ "${RUNNER_ARCH:-X64}" = X64 ]; then   # one machine's alone
scenario 'a program over git' 0 '.' bash -c 'cd / && xlings install git-sizer -g -y'
mkdir -p repo && ( cd repo && git init -q . && git -c user.name=a -c user.email=a@b.c commit -q --allow-empty -m one )
scenario 'finds it, and git its files' 0 'commits: 1|No problems' in_dir repo git-sizer
fi
[ "${RUNNER_OS:-Linux}" != Windows ] || scenario 'a recipe with further files' 0 '.' bash -c 'cd / && xlings install wix -g -y'
mkdir -p e && printf '[}' > e/xlings.toml
scenario 'a wrong text of a project' 1 'is not TOML' in_dir e xlings install -y
scenario 'mcpp by its name' 0 '^mcpp 20' bash -c 'cd / && xlings install mcpp -g -y && mcpp --version'

# What 2026.12.31.2 states: a hook has what was downloaded for it as its own, whatever its form, and it is held where an
# ordinary user has namespaces (the workflow gives them).
[ "${RUNNER_OS:-Linux}" != Linux ] || scenario 'hooks are held here' 0 '"backend":"openkal"' hooks
machine=${RUNNER_OS:-Linux}-${RUNNER_ARCH:-X64}
[ "$machine" = Windows-ARM64 ] || scenario 'a program that is one file' 0 '[0-9]+\.[0-9]+' bash -c 'cd / && xlings install arkade -g -y && arkade version'
case $machine in *-X64|macOS-*)   # what the course's project declares has no build for the others
  mkdir -p course
  scenario 'a course, from a repository' 0 '.' in_dir course xlings install d2x:d2mcpp -y
  scenario 'is where it was asked for' 0 'README' ls course/d2mcpp ;;
esac

# Back to a native release and forward again: every program keeps its name, and the home stays this one.
if [ "${RUNNER_OS:-Linux}" != Windows ]; then
  scenario 'an older native release' 0 '^xlings 2026\.12\.5\.2' bash -c 'xlings install xlings@2026.12.5.2 --use -y && xlings --version'
  scenario 'the shell programs run under it' 0 '1\.8\.1' jq --version
  scenario 'and it acts on this home' 0 "XLINGS_HOME +$HOME/\.xlings\$" xlings config
  scenario 'forward again' 0 "^xlings $release" bash -c "xlings use xlings $release && xlings --version"
  scenario 'the project keeps its tools' 0 '10\.4\.2' in_dir a fd --version
fi
exit $bad
