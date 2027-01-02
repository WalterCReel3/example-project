#pragma once

#include <SDL_ttf.h>

#include <wreel/app/gles2/options.hpp>
#include <wreel/audio/device.hpp>
#include <wreel/audio/music.hpp>
#include <wreel/gfx/gles2/context.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/gles2/sprite_renderer.hpp>
#include <wreel/gfx/gles2/texture.hpp>
#include <wreel/gfx/system.hpp>
#include <wreel/rig/input.hpp>
#include <wreel/rig/timing.hpp>

#include <memory>
#include <string>
#include <vector>

namespace app::gles2
{

// A full-screen shader demo with a tracker module playing: the window, one
// compiled program per variant, the variant label and music credit on screen,
// the module, the pulse that follows it, and the event and frame loop.
// ShaderDemo<Derived> supplies the loop and calls back into the demo:
//
//     class Demo : public app::gles2::ShaderDemo<Demo>
//     {
//     public:
//         explicit Demo(const app::gles2::Options& options)
//             : ShaderDemo(variants, options)
//         {
//             // create this demo's GL objects, then
//             log_started();
//         }
//         void draw_frame(); // required; ends with draw_text()
//         void finish();     // optional; once, just before the run ends
//     };
//
// The module's licence is copyleft with artist attribution required
// (data/PROVENANCE.md), so the credit is shown for as long as it plays: on
// screen, in the window title and once in the log. A screenshot run is always
// windowed so it does not take over a display someone is using.
class ShaderDemoBase
{
public:
    ShaderDemoBase(const ShaderDemoBase&) = delete;
    ShaderDemoBase& operator=(const ShaderDemoBase&) = delete;

protected:
    // Opens the window, builds one program per variant up front (so a shader
    // that does not compile fails at launch rather than the first time its key
    // is pressed), loads the labels and starts the music.
    ShaderDemoBase(const Variants& variants, const Options& options);
    ~ShaderDemoBase();

    // Logs the GL version and renderer and the input description, with
    // `detail` (for instance ", 32^3 grid") after the renderer. The last line
    // of a demo's constructor.
    void log_started(const std::string& detail = std::string()) const;

    gfx::gles2::Context& context() { return _context; }
    const rig::FrameClock& clock() const { return _clock; }
    int variant() const { return _variant; }

    // The program for the variant on screen.
    const gfx::gles2::Program& program() const;

    // 1 on a row boundary of the module, decaying to 0 before the next. Follows
    // the frame clock when there is no music, so a muted run still breathes.
    float pulse() const;

    // The variant label and, while the music plays, its credit.
    void draw_text();

    // The pieces ShaderDemo<>::run() strings together.
    void restart_clock() { _clock.reset(); }
    bool begin_frame(); // ticks, polls; false once the user has quit
    bool finished() const;
    void present() { _context.present(); }
    bool save_screenshot() const; // true when none was asked for

private:
    void select(int variant);
    void set_title();
    void load_labels();
    std::unique_ptr<gfx::gles2::Texture> render_text(const char* text) const;
    void start_music();

    Variants _variants;
    Options _options;
    int _variant;
    rig::FrameClock _clock;
    bool _exit = false;
    rig::Pad _pad;

    // First, so it is destroyed last: SDL_Quit must not run before the window,
    // the GL objects or the font are gone.
    gfx::System _system;

    // The context outlives every GL object below it, and the derived demo's.
    gfx::gles2::Context _context;
    gfx::gles2::SpriteRenderer _sprites;
    std::vector<gfx::gles2::Program> _programs;
    TTF_Font* _font = nullptr;
    std::vector<std::unique_ptr<gfx::gles2::Texture>> _labels;
    std::unique_ptr<gfx::gles2::Texture> _credit;

    std::unique_ptr<audio::Device> _device;
    std::unique_ptr<audio::Music> _music;
};

template<class Derived>
class ShaderDemo : public ShaderDemoBase
{
public:
    // Returns false if a requested screenshot could not be written.
    bool run()
    {
        // Discards the time spent compiling shaders and opening the audio
        // device, which would otherwise arrive as the first frame's delta.
        restart_clock();

        for (;;) {
            if (!begin_frame()) {
                self().finish();
                return true;
            }

            self().draw_frame();

            if (finished()) {
                self().finish();
                return save_screenshot();
            }
            present();
        }
    }

protected:
    using ShaderDemoBase::ShaderDemoBase;

    void finish() {}

private:
    Derived& self() { return static_cast<Derived&>(*this); }
};

} // namespace app::gles2
