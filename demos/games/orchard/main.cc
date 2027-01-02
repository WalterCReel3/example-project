// orchard — entry point.
//
// Fullscreen by default, like the other demos and for the same reason: a
// handheld has no window manager, and taking over the panel is the presentation
// rather than an oversight. --windowed is the dev-box mode.

#include <cstdio>
#include <string>

#include <SDL.h>

#include <wreel/app/cli.hpp>
#include <wreel/app/guard.hpp>
#include <wreel/app/log.hpp>
#include <wreel/util/logging.hpp>

#include "demo.hpp"

namespace
{

const char* const program = "orchard";

void usage()
{
    std::printf(
        "usage: orchard [options]\n"
        "\n"
        "  --windowed                run in a window instead of fullscreen\n"
        "  --size <w> <h>            window size (default 640 480)\n"
        "  --fps <n>                 frame cap, 0 for uncapped\n"
        "  --seconds <n>             exit after n seconds; 0 runs until quit\n"
        "  --software                force the software driver\n"
        "  --mute                    silence every cue\n"
        "  --verbose                 log every key as it arrives\n"
        "  --screenshot <path.bmp>   render a few frames, save, exit\n"
        "  --frames <n>              frames to render before a screenshot\n"
        "  -h, --help                this text\n"
        "\n"
        "keys: Left/Right walk, A jumps, Start or Esc quits\n");
}

} // namespace

int main(int argc, char** argv)
{
    orchard::Options options;
    bool verbose = false;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];

        if (arg == "--windowed") {
            options.fullscreen = false;
        } else if (arg == "--software") {
            options.software = true;
        } else if (arg == "--mute") {
            options.mute = true;
        } else if (arg == "--verbose") {
            verbose = true;
        } else if (arg == "--size" && i + 2 < argc) {
            if (!app::parse_int(program, "--size", argv[++i], options.width) ||
                !app::parse_int(program, "--size", argv[++i], options.height)) {
                return 2;
            }
        } else if (arg == "--fps" && i + 1 < argc) {
            if (!app::parse_int(program, "--fps", argv[++i],
                                options.target_fps)) {
                return 2;
            }
        } else if (arg == "--frames" && i + 1 < argc) {
            if (!app::parse_int(program, "--frames", argv[++i],
                                options.screenshot_frames)) {
                return 2;
            }
        } else if (arg == "--seconds" && i + 1 < argc) {
            if (!app::parse_seconds(program, argv[++i], options.seconds)) {
                return 2;
            }
        } else if (arg == "--screenshot" && i + 1 < argc) {
            options.screenshot = argv[++i];
        } else if (arg == "--help" || arg == "-h") {
            usage();
            return 0;
        } else {
            app::report_unrecognised(program, arg.c_str());
            usage();
            return 2;
        }
    }

    // A screenshot run must not take over the display: it is meant to be usable
    // over SSH, and on a dev box it should not steal focus.
    if (!options.screenshot.empty()) {
        options.fullscreen = false;
    }

    const app::LogSession log(program,
                              verbose ? util::LogDebug : util::LogInfo);

    // A log pulled off an SD card has to say which build wrote it, and which
    // SDL2 the loader actually found beside it.
    SDL_version compiled;
    SDL_version linked;
    SDL_VERSION(&compiled);
    SDL_GetVersion(&linked);
    util::log_info("orchard %s [target %s], compiler %s, SDL %d.%d.%d "
                   "compiled, %d.%d.%d linked",
                   WREEL_VERSION, WREEL_TARGET_ID, __VERSION__, compiled.major,
                   compiled.minor, compiled.patch, linked.major, linked.minor,
                   linked.patch);

    return app::run_guarded(
        program,
        [&] {
            orchard::Demo demo(options);
            if (options.screenshot.empty()) {
                demo.run();
                return true;
            }
            return demo.render_to_file(options.screenshot,
                                       options.screenshot_frames);
        },
        app::Echo::LogAndPrint);
}
