// marchingcubes — eight metaballs in three dimensions, their surface extracted
// on the CPU every frame by marching cubes, with a tracker module playing.
//
// mc.cc turns the balls into triangles, shaders.cc colours them, and this file
// is the window, the camera, the music and the command line. The triangles go
// to the GPU through gfx::gles2::TriangleStream: GLES 2 has no geometry or
// compute stage to generate them there.
//
// Fullscreen is the default, as for the other demos: taking over the display is
// the presentation. --windowed is the dev-box mode, and a --screenshot run is
// always windowed so it does not take over a display someone is using.

#include <SDL.h>
#include <SDL_ttf.h>

#include <wreel/audio/device.hpp>
#include <wreel/audio/music.hpp>
#include <wreel/gfx/gles2/context.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/gles2/sprite_renderer.hpp>
#include <wreel/gfx/gles2/texture.hpp>
#include <wreel/gfx/gles2/triangle_stream.hpp>
#include <wreel/gfx/system.hpp>
#include <wreel/rig/assets.hpp>
#include <wreel/rig/input.hpp>
#include <wreel/rig/timing.hpp>
#include <wreel/util/logging.hpp>
#include <wreel/util/number.hpp>

#include <glm/gtc/matrix_transform.hpp>
#include <glm/mat4x4.hpp>
#include <glm/vec3.hpp>
#include <glm/vec4.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <exception>
#include <memory>
#include <string>
#include <vector>

#include "mc.hpp"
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

// Cubes along each side of the sampling grid. The cost of a frame is dominated
// by the cube march and so grows with the cube of this; the figure in the
// README says what 32 costs.
const int default_cells = 32;

struct Options {
    bool fullscreen = true;
    bool mute = false;
    int target_fps = 60;
    int variant = 0;
    int cells = default_cells;
    double seconds = 0.0; // 0 runs until quit
    std::string screenshot;
};

void usage()
{
    std::printf(
        "usage: marchingcubes [options]\n"
        "\n"
        "  --windowed                run in a window instead of fullscreen\n"
        "  --variant <1-%d>           start on this shader\n"
        "  --cells <n>               grid cubes per side, 8 to 128; default "
        "%d\n"
        "  --mute                    open no audio device and play nothing\n"
        "  --fps <n>                 frame cap, 0 for uncapped\n"
        "  --seconds <n>             exit after n seconds; 0 runs until quit\n"
        "  --screenshot <path.bmp>   run for --seconds (a couple of frames if\n"
        "                            omitted), save the last frame, exit\n"
        "  -h, --help                this text\n"
        "\n"
        "keys: 1-%d select a shader, Space cycles, Esc quits\n",
        marchingcubes::variant_count, default_cells,
        marchingcubes::variant_count);
}

std::string log_path()
{
    const std::string pref = rig::pref_path("marchingcubes");
    if (pref.empty()) {
        return std::string();
    }
    return pref + "marchingcubes.log";
}

// Where the work of a frame goes, kept so a run can say what extraction costs.
struct Timings {
    double extract_total = 0.0;
    double extract_worst = 0.0;
    double upload_total = 0.0;
    double triangle_total = 0.0;
    long frames = 0;
};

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
        , _mesher(options.cells, marchingcubes::arena_half_extent,
                  marchingcubes::surface_iso)
    {
        _context.reset(new gfx::gles2::Context(
            "marchingcubes", 1280, 720,
            _options.fullscreen && _options.screenshot.empty()));

        // One program per variant, built up front: switching is then a
        // use(), and a shader that does not compile fails at launch rather
        // than the first time its key is pressed.
        for (int i = 0; i < marchingcubes::variant_count; ++i) {
            _programs.emplace_back(marchingcubes::variant_name(i),
                                   marchingcubes::vertex_source(),
                                   marchingcubes::fragment_source(i));
        }
        _stream.reset(new gfx::gles2::TriangleStream());

        load_labels();
        start_music();
        set_title();

        util::log_info("marchingcubes: %s / %s, %d^3 grid, input %s",
                       _context->version().c_str(),
                       _context->renderer_name().c_str(), _options.cells,
                       _pad.description().c_str());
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
                report_timings();
                return true;
            }

            draw_frame();

            if (finished()) {
                report_timings();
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
                if (number >= 0 && number < marchingcubes::variant_count) {
                    select(number);
                }
            }
        }

        if (_pad.quit_requested() || _pad.pressed(rig::Button::Start)) {
            _exit = true;
        }
        if (_pad.pressed(rig::Button::A)) {
            select((_variant + 1) % marchingcubes::variant_count);
        }
    }

    void select(int variant)
    {
        if (variant == _variant) {
            return;
        }
        _variant = variant;
        util::log_info("marchingcubes: shader %d, %s", _variant + 1,
                       marchingcubes::variant_name(_variant));
        set_title();
    }

    void set_title()
    {
        std::string title = std::string("marchingcubes: ") +
                            marchingcubes::variant_name(_variant);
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
            util::log_warning("marchingcubes: no on-screen text: could not "
                              "load %s: %s",
                              font_path.c_str(), TTF_GetError());
            return;
        }

        for (int i = 0; i < marchingcubes::variant_count; ++i) {
            _labels.push_back(render_text(marchingcubes::variant_name(i)));
        }
        _credit = render_text(music_credit);
    }

    std::unique_ptr<gfx::gles2::Texture> render_text(const char* text) const
    {
        const SDL_Color white = {255, 255, 255, 255};
        SDL_Surface* surface = TTF_RenderUTF8_Blended(_font, text, white);
        if (!surface) {
            util::log_warning("marchingcubes: could not render '%s': %s", text,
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
            util::log_info(
                "marchingcubes: muted, so no audio device is opened");
            return;
        }

        _device.reset(new audio::Device());
        if (!_device->available()) {
            util::log_warning(
                "marchingcubes: no audio device, running in silence");
            return;
        }

        try {
            _music.reset(
                new audio::Music(rig::asset_path(std::string(music_file))));
            audio::Music::set_volume(music_volume);
            _music->play();
            util::log_info("marchingcubes: %s", music_credit);
        } catch (const std::exception& e) {
            util::log_warning("marchingcubes: no music: %s", e.what());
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

    static double
    milliseconds_since(const std::chrono::steady_clock::time_point& start)
    {
        return std::chrono::duration<double, std::milli>(
                   std::chrono::steady_clock::now() - start)
            .count();
    }

    void draw_frame()
    {
        const float time = static_cast<float>(_clock.elapsed());
        const float beat = pulse();
        const float aspect = static_cast<float>(_context->width()) /
                             static_cast<float>(_context->height());

        const auto balls = marchingcubes::balls_at(time, beat);

        const auto extract_start = std::chrono::steady_clock::now();
        const marchingcubes::Surface& surface =
            _mesher.build(balls.data(), balls.size());
        const double extract = milliseconds_since(extract_start);

        const auto upload_start = std::chrono::steady_clock::now();
        _stream->upload(surface.positions.data(), surface.normals.data(),
                        surface.positions.size());
        const double upload = milliseconds_since(upload_start);

        _timings.extract_total += extract;
        _timings.extract_worst = std::max(_timings.extract_worst, extract);
        _timings.upload_total += upload;
        _timings.triangle_total +=
            static_cast<double>(surface.triangle_count());
        ++_timings.frames;

        // A slow orbit with the camera rising and falling a little, always
        // looking at the middle of the blobs.
        const float angle = 0.25f * time;
        const float elevation = 0.30f + 0.22f * std::sin(0.17f * time);
        const float distance = 4.6f;
        const glm::vec3 eye =
            distance * glm::vec3(std::cos(elevation) * std::sin(angle),
                                 std::sin(elevation),
                                 std::cos(elevation) * std::cos(angle));
        const glm::mat4 view =
            glm::lookAt(eye, glm::vec3(0.0f), glm::vec3(0.0f, 1.0f, 0.0f));
        const glm::mat4 projection =
            glm::perspective(glm::radians(45.0f), aspect, 0.5f, 20.0f);

        const glm::vec3 background = marchingcubes::background(_variant);
        _context->clear(background.r, background.g, background.b);

        const gfx::gles2::Program& program =
            _programs[static_cast<std::size_t>(_variant)];
        program.use();
        program.set_uniform("u_mvp", projection * view);
        program.set_uniform("u_eye", glm::vec4(eye, 1.0f));
        program.set_uniform("u_params", glm::vec4(time, beat, 0.0f, 0.0f));
        _stream->draw(program, "a_position", "a_normal");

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

    void report_timings() const
    {
        if (_timings.frames == 0) {
            return;
        }
        const double frames = static_cast<double>(_timings.frames);
        util::log_info("marchingcubes: %ld frames, %d^3 grid, %.0f triangles "
                       "a frame; extraction %.2f ms mean, %.2f ms worst; "
                       "upload %.2f ms mean",
                       _timings.frames, _options.cells,
                       _timings.triangle_total / frames,
                       _timings.extract_total / frames, _timings.extract_worst,
                       _timings.upload_total / frames);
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
    marchingcubes::Mesher _mesher;
    Timings _timings;
    std::vector<gfx::gles2::Program> _programs;
    std::unique_ptr<gfx::gles2::TriangleStream> _stream;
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
        std::printf("marchingcubes: %s expects an integer, got '%s'\n", option,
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
            if (variant < 1 || variant > marchingcubes::variant_count) {
                std::printf("marchingcubes: --variant is 1 to %d, got %d\n",
                            marchingcubes::variant_count, variant);
                return 2;
            }
            options.variant = variant - 1;
        } else if (arg == "--cells" && i + 1 < argc) {
            if (!parse_int(argv[++i], options.cells, "--cells")) {
                return 2;
            }
            if (options.cells < 8 || options.cells > 128) {
                std::printf("marchingcubes: --cells is 8 to 128, got %d\n",
                            options.cells);
                return 2;
            }
        } else if (arg == "--fps" && i + 1 < argc) {
            if (!parse_int(argv[++i], options.target_fps, "--fps")) {
                return 2;
            }
        } else if (arg == "--seconds" && i + 1 < argc) {
            if (!util::from_string(argv[++i], options.seconds)) {
                std::printf(
                    "marchingcubes: --seconds expects a number, got '%s'\n",
                    argv[i]);
                return 2;
            }
        } else if (arg == "--screenshot" && i + 1 < argc) {
            options.screenshot = argv[++i];
        } else if (arg == "--help" || arg == "-h") {
            usage();
            return 0;
        } else {
            std::printf("marchingcubes: unrecognised argument '%s'\n",
                        arg.c_str());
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
        util::log_error("marchingcubes: %s", e.what());
        status = 1;
    }

    util::log_close_file();
    return status;
}
