import std;
import openkal.plugin;
import acme.filter;
int main(int argc, char** argv) {
    const std::filesystem::path file = argv[1];
    const int rounds = std::atoi(argv[2]);
    const bool confined = argc > 3;
    int failed = 0;
    const auto from = std::chrono::steady_clock::now();
    for (int i = 0; i < rounds; ++i) {
        try {
            const auto filter = openkal::plugin::open<acme::Filter>(file, confined ? openkal::plugin::confined : openkal::plugin::apart);
            if (filter->add(i, 1) != i + 1) throw std::runtime_error("a wrong answer");
        } catch (const std::exception& error) {
            ++failed;
            std::println("round {}: {}", i, error.what());
        }
    }
    const std::chrono::duration<double> took = std::chrono::steady_clock::now() - from;
    std::println("{}: {} of {} failed, {:.1f} s", confined ? "confined" : "apart", failed, rounds, took.count());
}
