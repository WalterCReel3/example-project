// coppers — entry point.
//
// Fullscreen is the default because that is the presentation, not an oversight:
// a handheld has no window manager. --windowed is the "emulator" mode for a dev
// box, which is an added option rather than a changed default.

#include <SDL.h>

#include <cstdio>
#include <cstdlib>
#include <string>

#include <wreel/app/cli.hpp>
#include <wreel/app/guard.hpp>
#include <wreel/app/log.hpp>

#include "demo.hpp"

namespace
{

const char* const program = "coppers";

void usage()
{
    std::printf(
        "usage: coppers [options]\n"
        "\n"
        "  --windowed                run in a window instead of fullscreen\n"
        "  --layer-height <n>        plot at n scanlines and scale up;\n"
        "                            0 or omitted means match the display\n"
        "  --fps <n>                 frame cap, 0 for uncapped\n"
        "  --seconds <n>             exit after n seconds; 0 runs until quit\n"
        "  --no-hud                  hide the timing overlay\n"
        "  --cpu-scroller            start on the hand-written blitter\n"
        "  --screenshot <path.bmp>   render a few frames, save, exit\n"
        "  --frames <n>              frames to render before a screenshot\n"
        "  -h, --help                this text\n"
        "\n"
        "keys: A palette, Y hud, Esc/Q quit\n");
}

} // namespace

int main(int argc, char** argv)
{
    coppers::Options options;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];

        if (arg == "--windowed") {
            options.fullscreen = false;
        } else if (arg == "--no-hud") {
            options.hud = false;
        } else if (arg == "--cpu-scroller") {
            options.cpu_scroller = true;
        } else if (arg == "--layer-height" && i + 1 < argc) {
            if (!app::parse_int(program, "--layer-height", argv[++i],
                                options.layer_height)) {
                return 2;
            }
        } else if (arg == "--fps" && i + 1 < argc) {
            if (!app::parse_int(program, "--fps", argv[++i],
                                options.target_fps)) {
                return 2;
            }
        } else if (arg == "--seconds" && i + 1 < argc) {
            if (!app::parse_seconds(program, argv[++i], options.seconds)) {
                return 2;
            }
        } else if (arg == "--frames" && i + 1 < argc) {
            if (!app::parse_int(program, "--frames", argv[++i],
                                options.screenshot_frames)) {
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

    // A screenshot run must not also take over the display: it is meant to be
    // usable over SSH, and on a dev box it should not steal focus.
    if (!options.screenshot.empty()) {
        options.fullscreen = false;
    }

    // Before SDL_Init: pref_path needs no video subsystem, and a failure during
    // construction should already have somewhere to be logged.
    const app::LogSession log(program);

    return app::run_guarded(program, [&] {
        coppers::Demo demo(options);
        if (options.screenshot.empty()) {
            demo.run();
            return true;
        }
        return demo.render_to_file(options.screenshot,
                                   options.screenshot_frames);
    });
}
