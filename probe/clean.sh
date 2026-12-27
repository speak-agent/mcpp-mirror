#!/usr/bin/env bash
# clean.sh <directory>: the scenarios of the manual, one after another, each told by one line.
set -u
root=$1; mkdir -p "$root" && cd "$root" || exit 2
case "${RUNNER_ARCH:-$(uname -m)}" in X64 | x86_64 | amd64) arch=x86_64 ;; *) arch=aarch64 ;; esac
image=$arch-openkal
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
scenario 'what xlings holds' 'mcpp' xlings list
exit $bad
