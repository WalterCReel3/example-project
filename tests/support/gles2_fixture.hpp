#pragma once

#include <wreel/gfx/gles2/context.hpp>
#include <wreel/gfx/system.hpp>

#include <SDL.h>

#include <cstdio>
#include <exception>
#include <memory>
#include <string>

// A real GLES2 context for the tests that need one, or an honest "no".
//
// SDL's dummy video driver, which the harness sets for every test, has no GL at
// all, so this asks for the offscreen driver: it renders through EGL, which on
// a machine with Mesa is llvmpipe and needs no display. Where that is not
// available — a build without EGL, a target with no GLES — the fixture reports
// why and the cases return without asserting. A skip is not a pass, and the
// message says so, but a missing GPU stack is a fact about the machine and not
// a defect in the code under test.
struct Gles2Fixture {
    explicit Gles2Fixture(int width, int height)
    {
        SDL_setenv("SDL_VIDEODRIVER", "offscreen", 1);
        try {
            system.reset(new gfx::System());
            context.reset(
                new gfx::gles2::Context("test", width, height, false));
        } catch (const std::exception& e) {
            context.reset();
            skip_reason = e.what();
            std::fprintf(stderr,
                         "SKIPPED: no GLES2 context under the offscreen "
                         "driver: %s\n",
                         e.what());
        }
    }

    bool available() const { return static_cast<bool>(context); }

    // Declared in this order so the context is destroyed before SDL_Quit.
    std::unique_ptr<gfx::System> system;
    std::unique_ptr<gfx::gles2::Context> context;
    std::string skip_reason;
};
