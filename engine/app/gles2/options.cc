#include <algorithm>

#include <wreel/app/cli.hpp>
#include <wreel/app/gles2/options.hpp>

namespace app::gles2
{

namespace
{

const IntOption* find_extra(std::initializer_list<IntOption> extra,
                            const std::string& arg)
{
    return std::find_if(extra.begin(), extra.end(),
                        [&](const IntOption& o) { return arg == o.name; });
}

} // namespace

std::optional<int> parse_options(const Variants& variants, void (*usage)(),
                                 int argc, char** argv, Options& options,
                                 std::initializer_list<IntOption> extra)
{
    const char* const program = variants.program;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        const bool has_value = i + 1 < argc;

        if (arg == "--windowed") {
            options.fullscreen = false;
        } else if (arg == "--mute") {
            options.mute = true;
        } else if (arg == "--variant" && has_value) {
            int variant = 0;
            if (!parse_int_in(program, "--variant", argv[++i], 1,
                              variants.count, variant)) {
                return 2;
            }
            options.variant = variant - 1;
        } else if (arg == "--fps" && has_value) {
            if (!parse_int(program, "--fps", argv[++i], options.target_fps)) {
                return 2;
            }
        } else if (arg == "--seconds" && has_value) {
            if (!parse_seconds(program, argv[++i], options.seconds)) {
                return 2;
            }
        } else if (arg == "--screenshot" && has_value) {
            options.screenshot = argv[++i];
        } else if (arg == "--help" || arg == "-h") {
            usage();
            return 0;
        } else if (const auto found = find_extra(extra, arg);
                   found != extra.end() && has_value) {
            if (!parse_int_in(program, found->name, argv[++i], found->lo,
                              found->hi, *found->value)) {
                return 2;
            }
        } else {
            report_unrecognised(program, arg.c_str());
            usage();
            return 2;
        }
    }
    return std::nullopt;
}

} // namespace app::gles2
