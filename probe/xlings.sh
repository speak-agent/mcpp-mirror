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
scenario 'self update' 0 "$release" bash -c 'xlings self update && xlings --version'
scenario 'the update is the last one' 0 'up to date|latest|newest' xlings self update --check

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

# Back to a native release and forward again: every program keeps its name, and the home stays this one.
if [ "${RUNNER_OS:-Linux}" != Windows ]; then
  scenario 'an older native release' 0 '^xlings 2026\.12\.5\.2' bash -c 'xlings install xlings@2026.12.5.2 --use -y && xlings --version'
  scenario 'the shell programs run under it' 0 '1\.8\.1' jq --version
  scenario 'and it acts on this home' 0 "XLINGS_HOME +$HOME/\.xlings\$" xlings config
  scenario 'forward again' 0 "^xlings $release" bash -c "xlings use xlings $release && xlings --version"
  scenario 'the project keeps its tools' 0 '10\.4\.2' in_dir a fd --version
fi
exit $bad
