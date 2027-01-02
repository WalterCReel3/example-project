#pragma once

#include <initializer_list>
#include <optional>
#include <string>

namespace app::gles2
{

// The command line every shader demo shares.
struct Options {
    bool fullscreen = true;
    bool mute = false;
    int target_fps = 60;
    int variant = 0;      // zero-based; --variant is one-based
    double seconds = 0.0; // 0 runs until quit
    std::string screenshot;
};

// What a demo says about itself: its name and its table of shader variants.
struct Variants {
    const char* program_name;
    int count;
    const char* (*name)(int variant);
    const std::string& (*vertex_source)();
    const std::string& (*fragment_source)(int variant);
};

// A further option whose value is an integer in [lo, hi], stored in *value.
struct IntOption {
    const char* name;
    int lo;
    int hi;
    int* value;
};

// Parses --windowed, --mute, --variant, --fps, --seconds, --screenshot and
// -h/--help, plus `extra`, into `options`. Messages and exit statuses are the
// ones app/cli.hpp documents; `usage` is printed for --help (status 0) and for
// an unrecognised argument (status 2).
//
// Returns the status to exit with, or nothing when the run should go ahead.
std::optional<int> parse_options(const Variants& variants, void (*usage)(),
                                 int argc, char** argv, Options& options,
                                 std::initializer_list<IntOption> extra = {});

} // namespace app::gles2
