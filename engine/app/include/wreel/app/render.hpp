#pragma once

#include <string>

#include <wreel/gfx/renderer/context.hpp>
#include <wreel/util/logging.hpp>

namespace app
{

// The driver a --software flag asks gfx::renderer for.
inline gfx::renderer::Driver driver_for(bool software)
{
    return software ? gfx::renderer::Driver::Software
                    : gfx::renderer::Driver::PreferAccelerated;
}

// Renders `frames` frames and writes the last to `path` — a --screenshot run.
// frame(i) steps and draws frame i and must not present. Logs
// "<program>: could not write <path>" and returns false if the save fails,
// otherwise "<program>: wrote <path> after <n> frames".
//
// Pass the demo's own fixed delta inside frame(), not a clock, so the same
// binary writes the same pixels every time. The save is before present(): SDL
// does not guarantee the back buffer survives the swap, so reading after
// presenting can return undefined pixels.
//
// Context is a template parameter so the loop is testable without a window; it
// needs save_screenshot(path) and present().
template<class Context, class Frame>
bool render_frames(const char* program, Context& context,
                   const std::string& path, int frames, Frame&& frame)
{
    for (int i = 0; i < frames; ++i) {
        frame(i);

        if (i + 1 == frames && !context.save_screenshot(path)) {
            util::log_error("%s: could not write %s", program, path.c_str());
            return false;
        }
        context.present();
    }

    util::log_info("%s: wrote %s after %d frames", program, path.c_str(),
                   frames);
    return true;
}

} // namespace app
