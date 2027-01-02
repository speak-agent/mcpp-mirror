#!/usr/bin/env bash
# clean.sh <directory>: the scenarios of the manual, one after another, each told by one line.
set -u
root=$1; mkdir -p "$root" && cd "$root" || exit 2
case "${RUNNER_ARCH:-$(uname -m)}" in X64 | x86_64 | amd64) arch=x86_64 ;; *) arch=aarch64 ;; esac
image=$arch-openkal
case "$(uname -s)" in Linux) machine=$arch-linux-gnu ;; Darwin) machine=$arch-macos ;; *) machine=$arch-windows-msvc ;; esac
bad=0
# scenario <name> <what its output must have> <command...>
scenario() {
  local name=$1 want=$2; shift 2
  local s=$SECONDS log="$root/${name// /-}.log"
  if "$@" > "$log" 2>&1 && tr -d '\r' < "$log" | grep -qE -- "$want"; then
    echo "- ok   $name ($((SECONDS - s)) s)"
  else
    echo "- FAIL $name ($((SECONDS - s)) s)"; echo '```'; tail -${LINES_KEPT:-25} "$log" | sed 's/\x1b\[[0-9;]*m//g'; echo '```'; bad=1
  fi
}
in_dir() { ( cd "$1" && shift && "$@" ); }

scenario 'a new project runs' 'Hello' bash -c 'mcpp new hello && cd hello && mcpp run'
scenario 'its tests run' 'test result ok|0 failed|no test' in_dir hello mcpp test
scenario 'the same project as an image' 'Hello' in_dir hello mcpp run --target "$image"
scenario 'packed, and run by okrun' 'Hello' bash -c "cd hello && mcpp pack --target openkal --pkg-format okb -o '$root/hello.okb' && xlings install okrun -y && okrun '$root/hello.okb'"

# A start of which nothing is kept: no home of the user, and a cache beneath a file.
: > nothing
bare=(env -u HOME -u USERPROFILE -u LOCALAPPDATA -u XDG_CACHE_HOME "OKRUN_CACHE=$root/nothing/cache")
scenario 'the packed one starts where nothing is kept' 'Hello' "${bare[@]}" "$(command -v okrun)" "$root/hello.okb"
scenario 'and so does mcpp' '^mcpp 202[67]' "${bare[@]}" "XLINGS_HOME=$(cd ~/.xlings && { pwd -W 2> /dev/null || pwd; })" mcpp --version

# 2026.12.29.1: a product has a path; the levels; the cache's limit; the sheets of topics.
exe=; case "$(uname -s)" in MINGW* | MSYS*) exe=.exe ;; esac
one() { local f; f=$(ls target/*-*/"$1"/bin/hello$exe 2>/dev/null | grep -v openkal); echo "products: $(printf '%s\n' "$f" | grep -c .)"; "$f"; }
scenario 'the product of a build has a path' '^products: 1$' in_dir hello one dev
scenario 'and that of a release beside it' '^products: 1$' in_dir hello bash -c "$(declare -f one); exe=$exe; mcpp build --release && one release"
scenario 'a build that fails changes no product' '^kept$' in_dir hello bash -c "$(declare -f one); exe=$exe; cp src/main.cpp ../main.keep; echo '#error no' >> src/main.cpp; ! mcpp build > /dev/null 2>&1 && one dev && echo kept; cp ../main.keep src/main.cpp"
scenario 'a profile that is none is refused' 'relase' in_dir hello bash -c '! mcpp build --profile relase'
scenario 'the level strict takes the lock' 'Finished' in_dir hello mcpp build --reproducibility strict
scenario 'the last builds are kept alone' 'Removed|Nothing' in_dir hello mcpp clean --keep-latest
scenario 'and stand' '^products: 1$' in_dir hello one dev
scenario 'what the cache holds' 'max_size +((=|:) +)?50' mcpp cache stats
scenario 'a sheet of a topic' 'target/' mcpp --agent-skill-doc project
scenario 'a sheet of a command' 'mcpp build' mcpp --agent-skill-doc build
if [ -n "${LAYOUT:-}" ]; then
  mkdir -p laid/src && cp hello/src/main.cpp laid/src/ && printf '[package]\nname    = "laid"\nversion = "0.1.0"\n\n[build-dependencies]\nmcpp.plugins = { version = "0.33.0", features = ["layout-cargo"] }\n' > laid/mcpp.toml
  scenario 'the layout of Cargo, by a plugin' '^laid$' in_dir laid bash -c "mcpp build && [ -f target/debug/laid$exe ] && ./target/debug/laid$exe && echo laid"
  scenario 'and of xmake' '^laid$' in_dir laid bash -c "sed -i.bak 's/layout-cargo/layout-xmake/' mcpp.toml && mcpp build --release && mcpp build && ls build/*/*/release/laid$exe build/*/*/debug/laid$exe && [ ! -e target/debug/laid$exe ] && echo laid"
  scenario 'mcpp clean takes both away' '^gone$' in_dir laid bash -c 'mcpp clean && [ ! -e build ] && echo gone'
fi

# 2026.12.29.2: a version no index has asks the index again, whichever xlings answers; a reader that left; a sheet of a
# library whose program is installed.
mkdir -p none/src && cp hello/src/main.cpp none/src/ && printf '[package]\nname    = "none"\nversion = "0.1.0"\n\n[dependencies]\nmcpplibs.cmdline = "0.99.0"\n' > none/mcpp.toml
age_index() { find ~/.mcpp/indices -maxdepth 2 -name .mcpp-index-updated -exec touch -t 202601010000 {} +; }
scenario 'a version the index lacks asks it again' 'Refreshing +package index' in_dir none bash -c "$(declare -f age_index); age_index; ! mcpp build"
if [ -z "$exe" ]; then scenario 'a reader that left ends a command quietly' '^141 0$' bash -c 'mkfifo r && { true < r & p=$!; exec 3> r; wait $p; mcpp cache list >&3 2> err; echo "$? $(wc -c < err | tr -d " ")"; }'; fi
scenario 'the sheet of a library beside its program' '^package: mcpplibs.mtest' bash -c 'xlings install mtest -y && mcpp info mcpplibs.mtest --agent-skill-doc'

# 2026.12.31.1: one form for the answers of a command; a name that is no package; nothing to remove is no error.
scenario 'the toolchain in use is marked' '^▸ +(gcc|llvm|msvc) ' mcpp toolchain list
scenario 'a pipe has plain text' '^plain$' bash -c 'mcpp toolchain list | grep -q "$(printf "\\033")" || echo plain'
scenario 'a package that is none is refused' 'typo' in_dir hello bash -c '! mcpp build -p typo'
scenario 'the package by its own name' 'Finished' in_dir hello mcpp build -p hello
mkdir -p empty && printf '[package]\nname    = "empty"\nversion = "0.1.0"\n' > empty/mcpp.toml
scenario 'nothing stale is no error' '.' in_dir empty mcpp clean --stale
scenario 'the rows a script reads' '^MCPP_HOME += ' bash -c 'mcpp self env | sed "s/^ *//"'

mkdir -p tool/src && cat > tool/mcpp.toml <<'T'
[package]
name    = "tool"
version = "0.1.0"

[dependencies]
mcpplibs.os = "0.4.24"

[build-dependencies]
mcpplibs.os = "0.4.24"
T
cat > tool/build.mcpp <<'T'
import std;
import mcpp;
import mcpplibs.os;
int main() { mcpp::define(mcpplibs::os::host() == mcpplibs::os::platform::windows ? "ON_WINDOWS=1" : "ON_WINDOWS=0"); }
T
cat > tool/src/main.cpp <<'T'
import std;
import mcpplibs.os;
int main() { std::println("built on Windows: {}, here: {}", ON_WINDOWS == 1, mcpplibs::os::host() == mcpplibs::os::platform::windows); }
T
scenario 'a build program over mcpplibs.os' 'built on Windows: (true|false), here: (true|false)' in_dir tool mcpp run
scenario 'the same for an image' 'built on Windows: (true|false), here: (true|false)' in_dir tool mcpp run --target "$image"

# A library of C++: a package of images that a program of this system uses as it stands.
mkdir -p mathkit/src && cat > mathkit/mcpp.toml <<'T'
[package]
name        = "mathkit"
version     = "0.1.0"
description = "Words and squares"
license     = "MIT"

[targets.mathkit]
kind = "lib"
T
cat > mathkit/src/mathkit.cppm <<'T'
export module mathkit;
import std;
export namespace mk {
std::string joined(const std::vector<std::string>& words);
void refuse(const std::string& why);
}
T
cat > mathkit/src/impl.cpp <<'T'
module mathkit;
import std;
namespace mk {
std::string joined(const std::vector<std::string>& words) { std::string out; for (auto const& w : words) out += (out.empty() ? "" : " ") + w; return out; }
void refuse(const std::string& why) { throw std::invalid_argument(why); }
}
T
app() {   # app <directory> <package>
  mkdir -p "$1/src"
  printf '[package]\nname    = "app"\nversion = "0.1.0"\n\n[dependencies]\nmathkit = { path = "../%s" }\n' "$2" > "$1/mcpp.toml"
  cat > "$1/src/main.cpp" <<'T'
import std;
import mathkit;
int main() {
    std::string caught;
    try { mk::refuse("no"); } catch (const std::invalid_argument& e) { caught = e.what(); }
    std::println("{} {}", mk::joined({"a", "b"}), caught);
}
T
}
app native-app native-pkg; app image-app image-pkg
scenario 'a library packed for this system' 'Packed|packed' in_dir mathkit mcpp pack mathkit --pkg-format dir -o ../native-pkg
scenario 'and used' '^a b no$' in_dir native-app mcpp run
# Its modules through CPS (P3286): the list beside the units, and the component that names it.
scenario 'its modules are listed' '"logical-name": *"mathkit"' bash -c 'cat native-pkg/interface/mathkit.modules.json'
scenario 'and its .cps names the list' 'interface/mathkit.modules.json' bash -c 'cat $(find native-pkg/lib -name mathkit.cps)'
scenario 'the library as images' 'Packed|packed' in_dir mathkit mcpp pack mathkit --target openkal --pkg-format dir -o ../image-pkg
# The interface of those images is compiled by GCC or Clang: cl.exe, the default of Windows on ARM64, is told so.
native=()
case "$(uname -s)-${RUNNER_ARCH:-}" in MINGW*-ARM64 | MSYS*-ARM64)
  native=(--toolchain llvm@23.1.3)
  scenario 'cl.exe is told why it has no use for them' 'its interface is compiled by gcc or clang' in_dir image-app bash -c '! mcpp run' ;;
esac
scenario 'used by a program of this system' '^a b no$' in_dir image-app mcpp run ${native[@]+"${native[@]}"}
scenario 'and by an image' '^a b no$' in_dir image-app mcpp run --target "$image"

mkdir -p prebuilt/src && cat > prebuilt/mcpp.toml <<'T'
[package]
name    = "prebuilt"
version = "0.1.0"

[dependencies.compat]
sqlite3 = { version = "3.45.3", try-prebuilt = true }
T
cat > prebuilt/src/main.cpp <<'T'
#include <cstdio>
#include <sqlite3.h>
int main() { sqlite3* db = nullptr; sqlite3_open(":memory:", &db); std::printf("sqlite %s\n", sqlite3_libversion()); sqlite3_close(db); }
T
scenario 'a dependency taken prebuilt' 'Prebuilt .*sqlite3' in_dir prebuilt mcpp run
scenario 'and it runs' '^sqlite 3' in_dir prebuilt mcpp run
# OpenCV with its FFmpeg, and nothing of the two compiled. The libraries of the two ARM64 systems below are Clang's.
with=(); [ "$(uname -s)-$arch" = Linux-aarch64 ] && with=(--toolchain llvm@23.1.3)
case "$(uname -s)-${RUNNER_ARCH:-}" in MINGW*-ARM64 | MSYS*-ARM64) with=(--toolchain llvm@23.1.3) ;; esac
mkdir -p vision/src && cat > vision/mcpp.toml <<'T'
[package]
name    = "vision"
version = "0.1.0"

[dependencies]
opencv.opencv = { version = "5.0.0.1", try-prebuilt = true }
T
cat > vision/src/main.cpp <<'T'
import std;
import opencv.cv;
int main() {
    cv::Mat m(8, 8, cv::CV_8UC1, cv::Scalar(3));
    std::println("opencv {} sum {}", cv::getVersionString(), cv::sum(m)[0]);
}
T
scenario 'OpenCV taken prebuilt' 'Prebuilt .*opencv' in_dir vision mcpp run ${with[@]+"${with[@]}"}
scenario 'and its FFmpeg' 'with 1 it needs|Prebuilt .*ffmpeg' cat "$root/OpenCV-taken-prebuilt.log"
scenario 'and it runs too' '^opencv 5.0.0 sum 192' in_dir vision mcpp run ${with[@]+"${with[@]}"}
# A program that takes its run-time from the machine, installed by xlings from the entry mcpp writes.
mkdir -p shared/src www && cat > shared/mcpp.toml <<'T'
[package]
namespace   = "trial"
name        = "shared-trial"
version     = "0.1.0"
description = "A program over the run-time the machine holds"
license     = "MIT"

[build]
cxx_runtime = "host-coupled"
T
cat > shared/src/main.cpp <<'T'
import std;
int main() {
    try { throw std::runtime_error("caught"); } catch (const std::exception& e) { std::println("shared-trial {}", e.what()); }
}
T
python=python3; command -v python3 > /dev/null 2>&1 && python3 -c '' 2>/dev/null || python=python
scenario 'packed without its run-time' 'Packed' in_dir shared mcpp pack --target openkal --mode system -o ../www/shared-trial-0.1.0.tar.gz
( cd www && exec "$python" -m http.server 8797 --bind 127.0.0.1 > ../http.log 2>&1 ) & server=$!
scenario 'its entry names run-time and runner' 'okrun@>=0\.10' bash -c "mcpp emit xpkg --package www/shared-trial-0.1.0.tar.gz --url http://127.0.0.1:8797 -o shared-trial.lua && cat shared-trial.lua"
scenario 'installed with both' 'libokrt' bash -c "export no_proxy=127.0.0.1; xlings config --add-xpkg shared-trial.lua && xlings install local:shared-trial -y"
scenario 'and started by its name' '^shared-trial caught$' shared-trial
kill "$server" 2>/dev/null
# 2027.1.2.1: the platform of a package, beside its version. One version of two platforms; the order an environment
# states; its lock; a package of openkal alone; and what mcpp builds where openkal is asked first.
scenario 'a package of this system' '^jq-' bash -c 'xlings install jq@1.8.2 --no-declare -y && jq --version'
scenario 'the same version of openkal beside it' '^jq-' bash -c 'xlings install jq@1.8.2 --platform openkal --no-declare -y && xlings use jq --platform openkal && jq --version'
scenario 'each is listed with its platform' 'openkal' bash -c 'xlings use jq; xlings list jq'
scenario 'and back to this system' '^42$' bash -c 'xlings use jq --platform host && jq -n "6*7"'
mkdir -p ordered && printf '[subos]\nplatforms = ["openkal", "host"]\n' > ordered/xlings.toml
scenario 'an order of platforms chooses' '^42$' in_dir ordered bash -c 'xlings install sqlite jq -y && jq -n "6*7"'
scenario 'its lock names openkal' 'platform = "openkal-' cat ordered/xlings.lock
scenario 'and holds' '^42$' in_dir ordered bash -c 'xlings install --locked && jq -n "6*7"'
scenario 'a package of openkal alone' '^alone$' bash -c 'xlings install busybox --no-declare -y && busybox echo alone'
mkdir -p ordered/app && cp -r hello/src hello/mcpp.toml ordered/xlings.toml ordered/app/
scenario 'mcpp builds images where openkal is first' 'Target .*openkal' in_dir ordered/app mcpp build
scenario 'and runs them' 'Hello' in_dir ordered/app mcpp run
scenario 'a stated target stands over it' 'Hello' in_dir ordered/app mcpp run --target "$machine"
scenario 'what xlings holds' 'mcpp' xlings list
exit $bad
