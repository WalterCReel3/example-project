#include <agnus/app/events.hpp>
#include <agnus/app/gles2/shader_demo.hpp>
#include <agnus/rig/assets.hpp>
#include <agnus/util/logging.hpp>

#include <algorithm>
#include <cmath>
#include <exception>

namespace app::gles2
{

namespace
{

// The module's licence is copyleft with artist attribution required
// (data/PROVENANCE.md), so the credit is shown for as long as it plays: on
// screen, in the window title and once in the log.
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

} // namespace

ShaderDemoBase::ShaderDemoBase(const Variants& variants, const Options& options)
    : _variants(variants)
    , _options(options)
    , _variant(options.variant)
    , _clock(options.target_fps)
    , _context(variants.program_name, 1280, 720,
               options.fullscreen && options.screenshot.empty())
    , _sprites(_context.width(), _context.height())
    , _font(nullptr, TTF_CloseFont)
{
    for (int i = 0; i < _variants.count; ++i) {
        _programs.emplace_back(_variants.name(i), _variants.vertex_source(),
                               _variants.fragment_source(i));
    }

    load_labels();
    start_music();
    set_title();
}

void ShaderDemoBase::log_started(const std::string& detail) const
{
    util::log_info("%s: %s / %s%s, input %s", _variants.program_name,
                   _context.version().c_str(), _context.renderer_name().c_str(),
                   detail.c_str(), _pad.description().c_str());
}

const gfx::gles2::Program& ShaderDemoBase::program() const
{
    return _programs[static_cast<std::size_t>(_variant)];
}

bool ShaderDemoBase::begin_frame()
{
    _clock.tick();

    pump_events(_pad, [this](const SDL_Event& event) {
        if (event.type == SDL_KEYDOWN && !event.key.repeat) {
            const int number = event.key.keysym.sym - SDLK_1;
            if (number >= 0 && number < _variants.count) {
                select(number);
            }
        }
    });

    if (_pad.pressed(rig::Button::A)) {
        select((_variant + 1) % _variants.count);
    }
    return !_pad.quit_requested() && !_pad.pressed(rig::Button::Start);
}

bool ShaderDemoBase::finished() const
{
    if (_options.seconds > 0.0) {
        return _clock.elapsed() >= _options.seconds;
    }
    // A screenshot of no particular moment: a couple of frames, because a
    // driver may present the first before anything is resident.
    return !_options.screenshot.empty() && _clock.frames() >= 2;
}

bool ShaderDemoBase::save_screenshot() const
{
    return _options.screenshot.empty() ||
           _context.save_screenshot(_options.screenshot);
}

void ShaderDemoBase::select(int variant)
{
    if (variant == _variant) {
        return;
    }
    _variant = variant;
    util::log_info("%s: shader %d, %s", _variants.program_name, _variant + 1,
                   _variants.name(_variant));
    set_title();
}

void ShaderDemoBase::set_title()
{
    std::string title =
        std::string(_variants.program_name) + ": " + _variants.name(_variant);
    if (_music) {
        title += std::string(" | ") + music_credit;
    }
    SDL_SetWindowTitle(_context.window(), title.c_str());
}

void ShaderDemoBase::load_labels()
{
    const std::string font_path = rig::asset_path("Speedy.fon");
    _font.reset(TTF_OpenFontIndex(font_path.c_str(), 10, 0));
    if (!_font) {
        // The credit is still in the window title and the log.
        util::log_warning("%s: no on-screen text: could not load %s: %s",
                          _variants.program_name, font_path.c_str(),
                          TTF_GetError());
        return;
    }

    for (int i = 0; i < _variants.count; ++i) {
        _labels.push_back(render_text(_variants.name(i)));
    }
    _credit = render_text(music_credit);
}

std::unique_ptr<gfx::gles2::Texture>
ShaderDemoBase::render_text(const char* text) const
{
    const SDL_Color white = {255, 255, 255, 255};
    SDL_Surface* surface = TTF_RenderUTF8_Blended(_font.get(), text, white);
    if (!surface) {
        util::log_warning("%s: could not render '%s': %s",
                          _variants.program_name, text, TTF_GetError());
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

void ShaderDemoBase::start_music()
{
    if (_options.mute) {
        util::log_info("%s: muted, so no audio device is opened",
                       _variants.program_name);
        return;
    }

    _device = std::make_unique<audio::Device>();
    if (!_device->available()) {
        util::log_warning("%s: no audio device, running in silence",
                          _variants.program_name);
        return;
    }

    try {
        _music = std::make_unique<audio::Music>(
            rig::asset_path(std::string(music_file)));
        audio::Music::set_volume(music_volume);
        _music->play();
        util::log_info("%s: %s", _variants.program_name, music_credit);
    } catch (const std::exception& e) {
        util::log_warning("%s: no music: %s", _variants.program_name, e.what());
    }
}

float ShaderDemoBase::pulse() const
{
    double position = _music ? _music->position() : -1.0;
    if (position < 0.0) {
        position = _clock.elapsed();
    }
    const double period = pulse_rows * row_seconds;
    const double phase = std::fmod(position, period) / period;
    return static_cast<float>(std::exp(-5.0 * phase));
}

void ShaderDemoBase::draw_text()
{
    // Whole-number scale of a bitmap face, so it stays crisp and legible from a
    // 720p window up to a 4K panel.
    const int scale = std::max(1, _context.height() / 360);
    const int margin = 8 * scale;

    const auto draw = [&](const gfx::gles2::Texture* texture, int x, int y) {
        if (texture) {
            _sprites.draw(*texture, x, y, texture->width() * scale,
                          texture->height() * scale);
        }
    };

    if (!_labels.empty()) {
        draw(_labels[static_cast<std::size_t>(_variant)].get(), margin, margin);
    }
    if (_music && _credit) {
        draw(_credit.get(), margin,
             _context.height() - margin - _credit->height() * scale);
    }
}

} // namespace app::gles2
