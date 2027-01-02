#pragma once

#include <SDL_ttf.h>

#include <agnus/app/gles2/options.hpp>
#include <agnus/audio/device.hpp>
#include <agnus/audio/music.hpp>
#include <agnus/gfx/gles2/context.hpp>
#include <agnus/gfx/gles2/program.hpp>
#include <agnus/gfx/gles2/sprite_renderer.hpp>
#include <agnus/gfx/gles2/texture.hpp>
#include <agnus/gfx/system.hpp>
#include <agnus/rig/input.hpp>
#include <agnus/rig/timing.hpp>

#include <memory>
#include <string>
#include <vector>

namespace app::gles2
{

// A full-screen shader demo with a tracker module playing: the window, one
// compiled program per variant, the variant label and music credit on screen,
// the module, the pulse that follows it, and the event and frame loop.
// ShaderDemo<Derived> supplies the loop and calls back into the demo:
// Derived::draw_frame() is required and ends with draw_text();
// Derived::finish() is optional and runs once, just before the run ends. A
// demo's own GL objects are created in its constructor, which ends with
// log_started().
class ShaderDemoBase
{
protected:
    // Opens the window, builds one program per variant up front (so a shader
    // that does not compile fails at launch rather than the first time its key
    // is pressed), loads the labels and starts the music. A screenshot run is
    // always windowed so it does not take over a display someone is using.
    ShaderDemoBase(const Variants& variants, const Options& options);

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

    // Before everything that holds an SDL resource, so it is destroyed after
    // them: SDL_Quit must not run before the pad, the window, the GL objects or
    // the font are gone.
    gfx::System _system;
    rig::Pad _pad;

    // The context outlives every GL object below it, and the derived demo's.
    gfx::gles2::Context _context;
    gfx::gles2::SpriteRenderer _sprites;
    std::vector<gfx::gles2::Program> _programs;
    std::unique_ptr<TTF_Font, void (*)(TTF_Font*)> _font;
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
