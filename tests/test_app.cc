// app:: — the demo harness.
//
// The printed messages are part of every demo's command-line contract, so the
// parsers are checked for their exact text as well as their result. The frame
// and render helpers are arithmetic and a loop over a stand-in context, so
// nothing here opens a window.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include <wreel/app/cli.hpp>
#include <wreel/app/frame_stats.hpp>
#include <wreel/app/guard.hpp>
#include <wreel/app/log.hpp>
#include <wreel/app/render.hpp>

#include <cstdio>
#include <cstdlib>
#include <stdexcept>
#include <string>

#include <unistd.h>

#include "temp_path.hpp"

namespace
{

// What `fn` writes to stdout, which is where the demos report a bad argument.
template<class Fn>
std::string captured(Fn&& fn)
{
    // Not tmpfile(): it creates in /tmp, which a sandboxed run cannot write.
    std::string name = test::temp_path("app-test-stdout-XXXXXX");
    const int sink = mkstemp(&name[0]);
    REQUIRE(sink >= 0);
    unlink(name.c_str());

    std::fflush(stdout);
    const int saved = dup(STDOUT_FILENO);
    dup2(sink, STDOUT_FILENO);

    fn();

    std::fflush(stdout);
    dup2(saved, STDOUT_FILENO);
    close(saved);

    std::string text;
    char buffer[256];
    lseek(sink, 0, SEEK_SET);
    for (ssize_t n; (n = read(sink, buffer, sizeof buffer)) > 0;) {
        text.append(buffer, static_cast<std::size_t>(n));
    }
    close(sink);
    return text;
}

} // namespace

TEST_CASE("parse_int accepts an integer and rejects anything else by name")
{
    int value = 7;
    bool ok = false;

    CHECK(captured([&] {
              ok = app::parse_int("demo", "--fps", "30", value);
          }).empty());
    CHECK(ok);
    CHECK(value == 30);

    const std::string text =
        captured([&] { ok = app::parse_int("demo", "--fps", "fast", value); });
    CHECK_FALSE(ok);
    CHECK(text == "demo: --fps expects an integer, got 'fast'\n");
}

TEST_CASE(
    "parse_int_in checks the closed range and leaves out alone on failure")
{
    int value = 5;
    bool ok = false;

    captured(
        [&] { ok = app::parse_int_in("demo", "--cells", "8", 8, 128, value); });
    CHECK(ok);
    CHECK(value == 8);

    captured([&] {
        ok = app::parse_int_in("demo", "--cells", "128", 8, 128, value);
    });
    CHECK(ok);
    CHECK(value == 128);

    std::string text = captured([&] {
        ok = app::parse_int_in("demo", "--cells", "129", 8, 128, value);
    });
    CHECK_FALSE(ok);
    CHECK(value == 128);
    CHECK(text == "demo: --cells is 8 to 128, got 129\n");

    text = captured(
        [&] { ok = app::parse_int_in("demo", "--variant", "x", 1, 3, value); });
    CHECK_FALSE(ok);
    CHECK(text == "demo: --variant expects an integer, got 'x'\n");
}

TEST_CASE("parse_seconds and report_unrecognised print the shared wording")
{
    double seconds = 0.0;
    bool ok = false;

    captured([&] { ok = app::parse_seconds("demo", "2.5", seconds); });
    CHECK(ok);
    CHECK(seconds == doctest::Approx(2.5));

    std::string text =
        captured([&] { ok = app::parse_seconds("demo", "soon", seconds); });
    CHECK_FALSE(ok);
    CHECK(text == "demo: --seconds expects a number, got 'soon'\n");

    text = captured([] { app::report_unrecognised("demo", "--bogus"); });
    CHECK(text == "demo: unrecognised argument '--bogus'\n");
}

TEST_CASE("log_path ends in <program>.log and a LogSession writes there")
{
    // SDL_GetPrefPath honours XDG_DATA_HOME, so the directory it creates lands
    // in the scratch area and not in the user's home.
    setenv("XDG_DATA_HOME", test::temp_path("app-test-data").c_str(), 1);

    const std::string path = app::log_path("app-test");
    REQUIRE_FALSE(path.empty());
    const std::string tail = "app-test.log";
    REQUIRE(path.size() > tail.size());
    CHECK(path.compare(path.size() - tail.size(), tail.size(), tail) == 0);

    {
        const app::LogSession session("app-test");
        CHECK(session.path() == path);
        util::log_info("app-test: line one");
    }

    // Closed with the session, so further logging no longer reaches the file.
    util::log_info("app-test: after close");
    std::FILE* const file = std::fopen(path.c_str(), "r");
    REQUIRE(file != nullptr);
    char buffer[512] = {};
    const std::size_t n = std::fread(buffer, 1, sizeof buffer - 1, file);
    std::fclose(file);
    const std::string contents(buffer, n);
    CHECK(contents.find("app-test: line one") != std::string::npos);
    CHECK(contents.find("after close") == std::string::npos);
}

TEST_CASE("run_guarded maps the body's result and an exception to a status")
{
    CHECK(app::run_guarded("demo", [] { return true; }) == 0);
    CHECK(app::run_guarded("demo", [] { return false; }) == 1);

    int status = -1;
    const std::string text = captured([&] {
        status = app::run_guarded(
            "demo", []() -> bool { throw std::runtime_error("no window"); },
            app::Echo::LogAndPrint);
    });
    CHECK(status == 1);
    CHECK(text == "demo: no window\n");

    const std::string quiet = captured([&] {
        status = app::run_guarded(
            "demo", []() -> bool { throw std::runtime_error("no window"); });
    });
    CHECK(status == 1);
    CHECK(quiet.empty());
}

TEST_CASE("mean_frame_ms divides by intervals, not frames")
{
    rig::FrameTiming timing;
    CHECK(app::mean_frame_ms(timing) == doctest::Approx(0.0));

    timing.advance(10.0);
    CHECK(app::mean_frame_ms(timing) == doctest::Approx(0.0));

    timing.advance(10.020);
    timing.advance(10.040);
    // Three frames, two 20 ms intervals.
    CHECK(app::mean_frame_ms(timing) == doctest::Approx(20.0));
    CHECK(app::fps_from_ms(20.0) == doctest::Approx(50.0));
    CHECK(app::fps_from_ms(0.0) == doctest::Approx(0.0));
}

TEST_CASE("TileStats tracks total, min and max")
{
    app::TileStats tiles;
    CHECK(tiles.min == -1);

    tiles.add(40);
    tiles.add(10);
    tiles.add(25);
    CHECK(tiles.total == 75);
    CHECK(tiles.min == 10);
    CHECK(tiles.max == 40);

    // A frame that drew nothing is a minimum of zero, not "unset".
    tiles.add(0);
    CHECK(tiles.min == 0);
}

TEST_CASE("render_frames saves the last frame before presenting it")
{
    struct Fake {
        int presents = 0;
        int saves = 0;
        int presents_at_save = -1;
        bool save_ok = true;
        bool save_screenshot(const std::string&)
        {
            ++saves;
            presents_at_save = presents;
            return save_ok;
        }
        void present() { ++presents; }
    };

    Fake context;
    int drawn = 0;
    CHECK(app::render_frames("demo", context, "out.bmp", 3,
                             [&](int i) { CHECK(i == drawn++); }));
    CHECK(drawn == 3);
    CHECK(context.saves == 1);
    CHECK(context.presents_at_save == 2);
    CHECK(context.presents == 3);

    Fake failing;
    failing.save_ok = false;
    CHECK_FALSE(app::render_frames("demo", failing, "out.bmp", 2, [](int) {}));
    CHECK(failing.presents == 1);
}

TEST_CASE("driver_for maps --software to the forced driver")
{
    CHECK(app::driver_for(true) == gfx::renderer::Driver::Software);
    CHECK(app::driver_for(false) == gfx::renderer::Driver::PreferAccelerated);
}
