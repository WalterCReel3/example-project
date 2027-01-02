// metaballs — a full-screen fragment shader over a handful of moving balls,
// with a tracker module playing.
//
// Everything on screen is one quad and one program; the shaders are in
// shaders.cc. This file is the window, the ball paths, the music and the
// command line.
//
// Fullscreen is the default, as for the other demos: taking over the display is
// the presentation. --windowed is the dev-box mode, and a --screenshot run is
// always windowed so it does not take over a display someone is using.

#include <SDL.h>
#include <SDL_ttf.h>

#include <wreel/audio/device.hpp>
#include <wreel/audio/music.hpp>
#include <wreel/gfx/gles2/context.hpp>
#include <wreel/gfx/gles2/mesh_buffer.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/gles2/sprite_renderer.hpp>
#include <wreel/gfx/gles2/texture.hpp>
#include <wreel/gfx/system.hpp>
#include <wreel/gfx/types.hpp>
#include <wreel/rig/assets.hpp>
#include <wreel/rig/input.hpp>
#include <wreel/rig/timing.hpp>
#include <wreel/util/logging.hpp>
#include <wreel/util/number.hpp>

#include <glm/vec4.hpp>

#include <array>
#include <cmath>
#include <cstdio>
#include <exception>
#include <memory>
#include <string>
#include <vector>

#include "shaders.hpp"

namespace
{

// The module's licence is copyleft with artist attribution required
// (data/PROVENANCE.md), so the credit is shown for as long as the module plays:
// on screen, in the window title and once in the log.
const char* const music_file = "emerald-droplets.xm";
const char* const music_credit =
    "music: emerald droplets by malmen (copyleft, attribution required)";

const float music_volume = 0.6f;

// One tracker row lasts speed * 2.5 / bpm seconds. This module's header says
// speed 4 and 161 BPM, and its pattern data contains no Fxx effect that
// changes either, so a row is a constant 62.1 ms. Eight of them is the pulse
// period: chosen by eye rather than detected, and audio::Music offers seconds
// and nothing finer, so this stays in step with the song only as long as the
// mixer's clock does.
const double row_seconds = 4.0 * 2.5 / 161.0;
const double pulse_rows = 8.0;

struct Options {
    bool fullscreen = true;
    bool mute = false;
    int target_fps = 60;
    int variant = 0;
    double seconds = 0.0; // 0 runs until quit
    std::string screenshot;
};

void usage()
{
    std::printf(
        "usage: metaballs [options]\n"
        "\n"
        "  --windowed                run in a window instead of fullscreen\n"
        "  --variant <1-%d>           start on this shader\n"
        "  --mute                    open no audio device and play nothing\n"
        "  --fps <n>                 frame cap, 0 for uncapped\n"
        "  --seconds <n>             exit after n seconds; 0 runs until quit\n"
        "  --screenshot <path.bmp>   run for --seconds (a couple of frames if\n"
        "                            omitted), save the last frame, exit\n"
        "  -h, --help                this text\n"
        "\n"
        "keys: 1-%d select a shader, Space cycles, Esc quits\n",
        metaballs::variant_count, metaballs::variant_count);
}

std::string log_path()
{
    const std::string pref = rig::pref_path("metaballs");
    if (pref.empty()) {
        return std::string();
    }
    return pref + "metaballs.log";
}

// Each ball moves on a Lissajous figure: its own frequency on each axis, so the
// paths cross at different angles rather than orbiting in lock-step.
struct Path {
    float x_rate;
    float y_rate;
    float phase;
    float radius;
};

const std::array<Path, metaballs::ball_count> paths = {{
    {0.31f, 0.53f, 0.0f, 0.70f},
    {0.43f, 0.29f, 0.9f, 0.60f},
    {0.52f, 0.61f, 1.8f, 0.65f},
    {0.67f, 0.41f, 2.7f, 0.53f},
    {0.37f, 0.71f, 3.6f, 0.62f},
    {0.58f, 0.34f, 4.5f, 0.56f},
    {0.73f, 0.47f, 5.4f, 0.51f},
    {0.47f, 0.62f, 6.2f, 0.48f},
}};

class Demo
{
public:
    explicit Demo(const Options& options)
        : _options(options)
        , _variant(options.variant)
        , _clock(options.target_fps)
        , _exit(false)
        , _system()
        , _context()
    {
        _context.reset(new gfx::gles2::Context(
            "metaballs", 1280, 720,
            _options.fullscreen && _options.screenshot.empty()));

        // One program per variant, built up front: switching is then a
        // use(), and a shader that does not compile fails at launch rather
        // than the first time its key is pressed.
        for (int i = 0; i < metaballs::variant_count; ++i) {
            _programs.emplace_back(metaballs::variant_name(i),
                                   metaballs::vertex_source(),
                                   metaballs::fragment_source(i));
        }

        gfx::Mesh quad;
        quad.vertices = {{-1.0f, -1.0f, 0.0f},
                         {1.0f, -1.0f, 0.0f},
                         {1.0f, 1.0f, 0.0f},
                         {-1.0f, 1.0f, 0.0f}};
        quad.colors.assign(quad.vertices.size(), glm::vec3(1.0f));
        quad.indexes = {0, 1, 2, 0, 2, 3};
        _quad.reset(new gfx::gles2::MeshBuffer(quad));

        load_labels();
        start_music();
        set_title();

        util::log_info(
            "metaballs: %s / %s, input %s", _context->version().c_str(),
            _context->renderer_name().c_str(), _pad.description().c_str());
    }

    ~Demo()
    {
        if (_font) {
            TTF_CloseFont(_font);
        }
    }

    Demo(const Demo&) = delete;
    Demo& operator=(const Demo&) = delete;

    // Returns false if a requested screenshot could not be written.
    bool run()
    {
        // Discards the time spent compiling shaders and opening the audio
        // device, which would otherwise arrive as the first frame's delta.
        _clock.reset();

        for (;;) {
            _clock.tick();
            handle_events();
            if (_exit) {
                return true;
            }

            draw_frame();

            if (finished()) {
                return _options.screenshot.empty() ||
                       _context->save_screenshot(_options.screenshot);
            }
            _context->present();
        }
    }

private:
    bool finished() const
    {
        if (_options.seconds > 0.0) {
            return _clock.elapsed() >= _options.seconds;
        }
        // A screenshot of no particular moment: a couple of frames, because a
        // driver may present the first before anything is resident.
        return !_options.screenshot.empty() && _clock.frames() >= 2;
    }

    void handle_events()
    {
        _pad.begin_frame();

        SDL_Event event;
        while (SDL_PollEvent(&event)) {
            _pad.handle_event(event);
            if (event.type == SDL_KEYDOWN && !event.key.repeat) {
                const int number = event.key.keysym.sym - SDLK_1;
                if (number >= 0 && number < metaballs::variant_count) {
                    select(number);
                }
            }
        }

        if (_pad.quit_requested() || _pad.pressed(rig::Button::Start)) {
            _exit = true;
        }
        if (_pad.pressed(rig::Button::A)) {
            select((_variant + 1) % metaballs::variant_count);
        }
    }

    void select(int variant)
    {
        if (variant == _variant) {
            return;
        }
        _variant = variant;
        util::log_info("metaballs: shader %d, %s", _variant + 1,
                       metaballs::variant_name(_variant));
        set_title();
    }

    void set_title()
    {
        std::string title =
            std::string("metaballs: ") + metaballs::variant_name(_variant);
        if (_music) {
            title += std::string(" | ") + music_credit;
        }
        SDL_SetWindowTitle(_context->window(), title.c_str());
    }

    void load_labels()
    {
        _sprites.reset(new gfx::gles2::SpriteRenderer(_context->width(),
                                                      _context->height()));

        const std::string font_path = rig::asset_path("Speedy.fon");
        _font = TTF_OpenFontIndex(font_path.c_str(), 10, 0);
        if (!_font) {
            // The credit is still in the window title and the log.
            util::log_warning("metaballs: no on-screen text: could not load "
                              "%s: %s",
                              font_path.c_str(), TTF_GetError());
            return;
        }

        for (int i = 0; i < metaballs::variant_count; ++i) {
            _labels.push_back(render_text(metaballs::variant_name(i)));
        }
        _credit = render_text(music_credit);
    }

    std::unique_ptr<gfx::gles2::Texture> render_text(const char* text) const
    {
        const SDL_Color white = {255, 255, 255, 255};
        SDL_Surface* surface = TTF_RenderUTF8_Blended(_font, text, white);
        if (!surface) {
            util::log_warning("metaballs: could not render '%s': %s", text,
                              TTF_GetError());
            return nullptr;
        }
        try {
            auto texture = std::make_unique<gfx::gles2::Texture>(surface);
            SDL_FreeSurface(surface);
            return texture;
        } catch (...) {
            SDL_FreeSurface(surface);
            throw;
        }
    }

    void start_music()
    {
        if (_options.mute) {
            util::log_info("metaballs: muted, so no audio device is opened");
            return;
        }

        _device.reset(new audio::Device());
        if (!_device->available()) {
            util::log_warning("metaballs: no audio device, running in silence");
            return;
        }

        try {
            _music.reset(
                new audio::Music(rig::asset_path(std::string(music_file))));
            audio::Music::set_volume(music_volume);
            _music->play();
            util::log_info("metaballs: %s", music_credit);
        } catch (const std::exception& e) {
            util::log_warning("metaballs: no music: %s", e.what());
        }
    }

    // 1 on a row boundary, decaying to 0 before the next. Falls back to the
    // frame clock when there is no music or the mixer cannot report a position,
    // so a muted run still breathes.
    float pulse() const
    {
        double position = _music ? _music->position() : -1.0;
        if (position < 0.0) {
            position = _clock.elapsed();
        }
        const double period = pulse_rows * row_seconds;
        const double phase = std::fmod(position, period) / period;
        return static_cast<float>(std::exp(-5.0 * phase));
    }

    void draw_frame()
    {
        const float time = static_cast<float>(_clock.elapsed());
        const float beat = pulse();
        const float width = static_cast<float>(_context->width());
        const float height = static_cast<float>(_context->height());
        const float aspect = width / height;

        std::array<glm::vec4, metaballs::ball_count> balls;
        for (std::size_t i = 0; i < paths.size(); ++i) {
            const Path& path = paths[i];
            balls[i] = glm::vec4(
                0.55f * aspect * std::sin(path.x_rate * time + path.phase),
                0.50f * std::sin(path.y_rate * time + 1.7f * path.phase),
                path.radius * (1.0f + 0.1f * beat), 0.0f);
        }

        _context->clear(0.0f, 0.0f, 0.0f);

        const gfx::gles2::Program& program =
            _programs[static_cast<std::size_t>(_variant)];
        program.use();
        program.set_uniform("u_params",
                            glm::vec4(time, aspect, beat, 2.0f / height));
        program.set_uniform("u_balls", balls.data(), metaballs::ball_count);
        _quad->draw(program, "a_position", "a_color");

        draw_text();
    }

    void draw_text()
    {
        // Whole-number scale of a bitmap face, so it stays crisp and legible
        // from a 720p window up to a 4K panel.
        const int scale = std::max(1, _context->height() / 360);
        const int margin = 8 * scale;

        const auto draw = [&](const gfx::gles2::Texture* texture, int x,
                              int y) {
            if (texture) {
                _sprites->draw(*texture, x, y, texture->width() * scale,
                               texture->height() * scale);
            }
        };

        if (!_labels.empty()) {
            draw(_labels[static_cast<std::size_t>(_variant)].get(), margin,
                 margin);
        }
        if (_music && _credit) {
            draw(_credit.get(), margin,
                 _context->height() - margin - _credit->height() * scale);
        }
    }

    Options _options;
    int _variant;
    rig::FrameClock _clock;
    bool _exit;
    rig::Pad _pad;

    // First, so it is destroyed last: SDL_Quit must not run before the window,
    // the GL objects or the font are gone.
    gfx::System _system;

    // The context outlives every GL object below it; members are destroyed in
    // reverse declaration order, which is already that.
    std::unique_ptr<gfx::gles2::Context> _context;
    std::vector<gfx::gles2::Program> _programs;
    std::unique_ptr<gfx::gles2::MeshBuffer> _quad;
    std::unique_ptr<gfx::gles2::SpriteRenderer> _sprites;
    TTF_Font* _font = nullptr;
    std::vector<std::unique_ptr<gfx::gles2::Texture>> _labels;
    std::unique_ptr<gfx::gles2::Texture> _credit;

    std::unique_ptr<audio::Device> _device;
    std::unique_ptr<audio::Music> _music;
};

bool parse_int(const char* text, int& out, const char* option)
{
    if (!util::from_string(text, out)) {
        std::printf("metaballs: %s expects an integer, got '%s'\n", option,
                    text);
        return false;
    }
    return true;
}

} // namespace

int main(int argc, char** argv)
{
    Options options;

    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];

        if (arg == "--windowed") {
            options.fullscreen = false;
        } else if (arg == "--mute") {
            options.mute = true;
        } else if (arg == "--variant" && i + 1 < argc) {
            int variant = 0;
            if (!parse_int(argv[++i], variant, "--variant")) {
                return 2;
            }
            if (variant < 1 || variant > metaballs::variant_count) {
                std::printf("metaballs: --variant is 1 to %d, got %d\n",
                            metaballs::variant_count, variant);
                return 2;
            }
            options.variant = variant - 1;
        } else if (arg == "--fps" && i + 1 < argc) {
            if (!parse_int(argv[++i], options.target_fps, "--fps")) {
                return 2;
            }
        } else if (arg == "--seconds" && i + 1 < argc) {
            if (!util::from_string(argv[++i], options.seconds)) {
                std::printf("metaballs: --seconds expects a number, got '%s'\n",
                            argv[i]);
                return 2;
            }
        } else if (arg == "--screenshot" && i + 1 < argc) {
            options.screenshot = argv[++i];
        } else if (arg == "--help" || arg == "-h") {
            usage();
            return 0;
        } else {
            std::printf("metaballs: unrecognised argument '%s'\n", arg.c_str());
            usage();
            return 2;
        }
    }

    // Before SDL_Init: pref_path needs no video subsystem, and a failure during
    // construction should already have somewhere to be logged.
    const std::string path = log_path();
    if (!path.empty()) {
        util::log_open_file(path.c_str());
    }
    util::log_set_level(util::LogInfo);

    int status = 0;
    try {
        Demo demo(options);
        if (!demo.run()) {
            status = 1;
        }
    } catch (const std::exception& e) {
        util::log_error("metaballs: %s", e.what());
        status = 1;
    }

    util::log_close_file();
    return status;
}
