// sprites — entry point.
//
// Fullscreen by default, like coppers and for the same reason: a handheld has
// no window manager, and taking over the panel is the presentation rather than
// an oversight. --windowed is the dev-box mode.

#include <cstdio>
#include <string>

#include <agnus/app/cli.hpp>
#include <agnus/app/guard.hpp>
#include <agnus/app/log.hpp>

#include "demo.hpp"

namespace
{

const char* const program = "sprites";

void usage()
{
    std::printf(
        "usage: sprites [options]\n"
        "\n"
        "  --windowed                run in a window instead of fullscreen\n"
        "  --size <w> <h>            window size (default 640 480)\n"
        "  --fps <n>                 frame cap, 0 for uncapped\n"
        "  --seconds <n>             exit after n seconds; 0 runs until quit\n"
        "  --software                force the software driver\n"
        "  --tilemap                 draw data/sunnyland.tmx behind the\n"
        "                            sprites, and report the fill rate\n"
        "  --no-scroll               hold the tilemap camera still\n"
        "  --tile-scale <n>          draw tiles at n x size\n"
        "  --screenshot <path.bmp>   render a few frames, save, exit\n"
        "  --frames <n>              frames to render before a screenshot\n"
        "  -h, --help                this text\n"
        "\n"
        "keys: Left/Right or A change the large sprite's animation,\n"
        "      Start or Esc quit\n");
}

} // namespace

int main(int argc, char** argv)
{
    sprites::Options options;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];

        if (arg == "--windowed") {
            options.fullscreen = false;
        } else if (arg == "--software") {
            options.software = true;
        } else if (arg == "--tilemap") {
            options.tilemap = true;
        } else if (arg == "--no-scroll") {
            options.scroll = false;
        } else if (arg == "--tile-scale" && i + 1 < argc) {
            if (!app::parse_int(program, "--tile-scale", argv[++i],
                                options.tile_scale)) {
                return 2;
            }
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

    const app::LogSession log(program);

    return app::run_guarded(
        program,
        [&] {
            sprites::Demo demo(options);
            if (options.screenshot.empty()) {
                demo.run();
                return true;
            }
            return demo.render_to_file(options.screenshot,
                                       options.screenshot_frames);
        },
        app::Echo::LogAndPrint);
}
