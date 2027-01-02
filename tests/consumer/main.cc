// Links one symbol from each of util, gfx and loaders (and posix, through
// loaders) out of the installed package, and checks that each does its job.

#include <wreel/gfx/animation.hpp>
#include <wreel/loaders/sparrow.hpp>
#include <wreel/util/logging.hpp>

#include <cstdio>
#include <exception>

int main()
{
    util::log_set_level(util::LogInfo);
    util::log_info("wreel consumer: %d", 1);

    if (gfx::loop_from_string("pingpong") != gfx::Loop::PingPong) {
        std::fputs("gfx::loop_from_string\n", stderr);
        return 1;
    }

    try {
        loaders::load_sparrow("no/such/atlas.xml");
    } catch (const std::exception&) {
        return 0;
    }
    std::fputs("loaders::load_sparrow did not throw\n", stderr);
    return 1;
}
