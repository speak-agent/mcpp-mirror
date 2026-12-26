import std;
import mcpplibs.os.error;
import mcpplibs.os.fs;
import mcpplibs.os.platform;
namespace fs = std::filesystem;
std::int64_t seconds_of(std::uint64_t ns) { return static_cast<std::int64_t>(ns / 1000000000ull); }
std::expected<void, std::string> renew_before(const fs::path& target, const fs::path& root) {
    // Made under a temporary name and exchanged with the root, so that its own time is now. A rename over a
    // directory's link is refused on Windows (measured: `permission denied` on every build after the first), so a
    // present root is exchanged, atomically where the volume can; the previous root is then removed.
    auto staged = root.parent_path() / ".";
    staged += root.filename();
    staged += std::format(".{:08x}", std::random_device{}());
    const auto began = std::chrono::duration_cast<std::chrono::seconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    if (auto made = mcpplibs::os::fs::create_link(target, staged, true); !made)
        return std::unexpected(made.error().message());
    // Where a volume exchanges two names by renames, a root another program renews is absent in between, and present
    // again when it is to be placed: it is looked for anew (measured on Windows: three legs of one build, and four
    // builds at once, one of which met the others at each of eight attempts without a pause).
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds{2};
    auto pause = std::chrono::milliseconds{1};
    std::error_code ec;
    std::expected<void, std::string> out;
    for (;;) {
        const bool present = fs::symlink_status(root, ec).type() != fs::file_type::not_found;
        const auto placed = present ? mcpplibs::os::fs::exchange(staged, root) : mcpplibs::os::fs::place(staged, root);
        if (placed) break;
        // Another program's root of now is what this one was to make.
        if (const auto there = mcpplibs::os::fs::stamp_of(root, false); there && seconds_of(there->modified_ns) >= began) break;
        if (std::chrono::steady_clock::now() + pause > deadline) {
            out = std::unexpected(placed.error().message());
            break;
        }
        std::this_thread::sleep_for(pause);
        pause = std::min(pause * 2, std::chrono::milliseconds{50});
    }
    fs::remove(staged, ec);
    return out;
}

std::expected<void, std::string> renew(const fs::path& target, const fs::path& root) {
    // Made under a temporary name and renamed over the root, so that its own time is now (xlings, store roots §2).
    // Windows refuses a rename over a directory's link (measured: `permission denied` on every build after the
    // first): there the root is moved aside under a name of this program's own, and the link put in its place.
    auto staged = root.parent_path() / ".";
    staged += root.filename();
    staged += std::format(".{:08x}", std::random_device{}());
    auto aside = staged;
    aside += ".before";
    const auto began = std::chrono::duration_cast<std::chrono::seconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    if (auto made = mcpplibs::os::fs::create_link(target, staged, true); !made)
        return std::unexpected(made.error().message());
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds{2};
    auto pause = std::chrono::milliseconds{1};
    std::error_code ec;
    std::expected<void, std::string> out;
    for (;;) {
        auto placed = mcpplibs::os::fs::rename(staged, root);
        if (!placed) {
            fs::rename(root, aside, ec);
            placed = mcpplibs::os::fs::place(staged, root);
            if (!placed) fs::rename(aside, root, ec);
            fs::remove(aside, ec);
        }
        if (placed) break;
        // Another program's root of now is what this one was to make.
        if (const auto there = mcpplibs::os::fs::stamp_of(root, false); there && seconds_of(there->modified_ns) >= began) break;
        if (std::chrono::steady_clock::now() + pause > deadline) {
            out = std::unexpected(placed.error().message());
            break;
        }
        std::this_thread::sleep_for(pause);
        pause = std::min(pause * 2, std::chrono::milliseconds{50});
    }
    fs::remove(staged, ec);
    return out;
}


template <class F> int round(std::string_view what, F renews, int threads, int turns) {
    const auto home = fs::current_path() / std::format("home-{:08x}", std::random_device{}());
    fs::create_directories(home / "xpkgs/xim-x-llvm/23.1.3");
    fs::create_directories(home / "roots/mcpp");
    const auto root = home / "roots/mcpp/xim-x-llvm@23.1.3";
    std::atomic<int> refused{0};
    std::mutex m; std::string why;
    const auto began = std::chrono::steady_clock::now();
    {
        std::vector<std::jthread> builds;
        for (int i = 0; i < threads; ++i) builds.emplace_back([&] {
            for (int t = 0; t < turns; ++t)
                if (auto r = renews("../../xpkgs/xim-x-llvm/23.1.3", root); !r) { ++refused; std::lock_guard g(m); why = r.error(); }
        });
    }
    const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - began).count();
    std::string names;
    int left = 0;
    for (auto const& e : fs::directory_iterator(home / "roots/mcpp")) if (e.path() != root) { ++left; if (left < 4) names += " " + e.path().filename().string(); }
    std::println("- {}: {} x {} renewals, {} refused{}, {} left beside{}, root reaches its payload: {}, {} ms", what, threads, turns, refused.load(),
                 why.empty() ? "" : " (" + why + ")", left, names, fs::is_directory(root), ms);
    std::error_code ec; fs::remove_all(home, ec);
    return refused + left + (fs::is_directory(root) ? 0 : 0);
}
int main() {
    round("before", renew_before, 8, 40);
    int bad = 0;
    bad += round("one", renew, 1, 200);
    for (int i = 0; i < 5; ++i) bad += round("now", renew, 8, 40);
    bad += round("now, many", renew, 24, 40);
    std::println("bad {}", bad);
    return bad ? 1 : 0;
}
