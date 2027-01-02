// Links one symbol from each of util, gfx, loaders, audio and app out of the
// installed package, and checks that each does its job. audio and app are
// there for what they link privately: SDL2_mixer for audio, and for app
// loaders_image, SDL2_image and rig, which only resolve when a symbol reaches
// them.

#include <wreel/app/cli.hpp>
#include <wreel/app/sheet.hpp>
#include <wreel/audio/sound.hpp>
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

    // Without an open device a Sound is silent, and the Mix_ calls that decide
    // so are in SDL2_mixer.
    audio::Sound sound("no/such/effect.wav");
    if (sound.play() != -1) {
        std::fputs("audio::Sound::play\n", stderr);
        return 1;
    }

    int number = 0;
    if (!app::parse_int("consumer", "--n", "42", number) || number != 42) {
        std::fputs("app::parse_int\n", stderr);
        return 1;
    }

    try {
        app::load_sheet("no/such/sheet.png");
        std::fputs("app::load_sheet did not throw\n", stderr);
        return 1;
    } catch (const std::exception&) {
    }

    try {
        loaders::load_sparrow("no/such/atlas.xml");
    } catch (const std::exception&) {
        return 0;
    }
    std::fputs("loaders::load_sparrow did not throw\n", stderr);
    return 1;
}
