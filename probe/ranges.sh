#!/usr/bin/env bash
# ranges.sh <mcpp> <directory> <toolchain>...: a library packed by each toolchain and used by each of them.
# A pair either runs, or is refused with a range as the reason; any other end breaks the rule of the ranges.
set -u
mcpp=$1; root=$2; shift 2
mkdir -p "$root/lib/src" "$root/pkg" && cd "$root" || exit 2
cat > lib/mcpp.toml <<'T'
[package]
name    = "mathkit"
version = "0.1.0"

[targets.mathkit]
kind = "lib"
T
cat > lib/src/mathkit.cppm <<'T'
export module mathkit;
import std;
export namespace mk {
struct shape { virtual ~shape() = default; virtual double area() const = 0; };
std::string joined(const std::vector<std::string>& words);
std::map<std::string, int> counted(const std::vector<std::string>& words);
std::unique_ptr<shape> square(double side);
void refuse(const std::string& why);
}
T
cat > lib/src/impl.cpp <<'T'
module mathkit;
import std;
namespace mk {
namespace { struct square_ : shape { double s; explicit square_(double v) : s(v) {} double area() const override { return s * s; } }; }
std::string joined(const std::vector<std::string>& words) { std::string out; for (auto const& w : words) out += (out.empty() ? "" : " ") + w; return std::format("<{}>", out); }
std::map<std::string, int> counted(const std::vector<std::string>& words) { std::map<std::string, int> out; for (auto const& w : words) ++out[w]; return out; }
std::unique_ptr<shape> square(double side) { return std::make_unique<square_>(side); }
void refuse(const std::string& why) { throw std::invalid_argument(why); }
}
T
broken=0
for p in "$@"; do
  name=${p//[@:]/-}
  ( cd lib && "$mcpp" pack mathkit --toolchain "$p" --pkg-format dir -o "$root/pkg/$name" ) > "$root/pack-$name.log" 2>&1 \
    || { echo "pack   $p FAILED"; tail -5 "$root/pack-$name.log" | sed 's/^/       /'; broken=1; continue; }
  echo "pack   $p: $(grep -h '^requires' "$root/pkg/$name/mcpp.toml" | tr '\n' ' ')"
  for c in "$@"; do
    app="$root/app-$name-by-${c//[@:]/-}"; mkdir -p "$app/src"
    printf '[package]\nname    = "app"\nversion = "0.1.0"\n\n[dependencies]\nmathkit = { path = "../pkg/%s" }\n' "$name" > "$app/mcpp.toml"
    cat > "$app/src/main.cpp" <<'T'
import std;
import mathkit;
int main() {
    const std::vector<std::string> words{"a", "b", "a"};
    std::string caught;
    try { mk::refuse("refused"); } catch (const std::invalid_argument& e) { caught = e.what(); }
    const bool ok = mk::joined(words) == "<a b a>" && mk::counted(words).at("a") == 2 && mk::square(3)->area() == 9 && caught == "refused";
    std::puts(ok ? "RANGES-OK" : "RANGES-WRONG");
    return ok ? 0 : 1;
}
T
    ( cd "$app" && "$mcpp" run --toolchain "$c" ) > "$app.log" 2>&1; r=$?
    if grep -q RANGES-OK "$app.log"; then echo "  used by $c: runs"
    elif [ $r -ne 0 ] && grep -qE "requires|needs [a-z+]+ [>=]|has no .* for|no leg|no prebuilt artifact matches" "$app.log"; then
      echo "  used by $c: refused: $(grep -aE "requires|needs [a-z+]+ [>=]|has no .* for|no leg|no prebuilt artifact matches" "$app.log" | head -1 | cut -c1-170)"
    else echo "  used by $c: BROKEN (exit $r)"; grep -aE "error|undefined|LNK" "$app.log" | head -6 | cut -c1-200 | sed 's/^/       /'; broken=1; fi
  done
done
[ $broken = 0 ] && echo "every pair is as its ranges say" || echo "a pair broke the ranges"
exit $broken
