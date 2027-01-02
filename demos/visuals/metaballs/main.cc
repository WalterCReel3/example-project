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

#include <wreel/app/gles2/shader_demo.hpp>
#include <wreel/app/guard.hpp>
#include <wreel/app/log.hpp>
#include <wreel/gfx/gles2/mesh_buffer.hpp>
#include <wreel/gfx/types.hpp>

#include <glm/vec4.hpp>

#include <array>
#include <cmath>
#include <cstdio>
#include <memory>

#include "shaders.hpp"

namespace
{

const char* const program_name = "metaballs";

const app::gles2::Variants variants = {
    program_name,
    metaballs::variant_count,
    metaballs::variant_name,
    metaballs::vertex_source,
    metaballs::fragment_source,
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

class Demo : public app::gles2::ShaderDemo<Demo>
{
public:
    explicit Demo(const app::gles2::Options& options)
        : ShaderDemo(variants, options)
    {
        gfx::Mesh quad;
        quad.vertices = {{-1.0f, -1.0f, 0.0f},
                         {1.0f, -1.0f, 0.0f},
                         {1.0f, 1.0f, 0.0f},
                         {-1.0f, 1.0f, 0.0f}};
        quad.colors.assign(quad.vertices.size(), glm::vec3(1.0f));
        quad.indexes = {0, 1, 2, 0, 2, 3};
        _quad = std::make_unique<gfx::gles2::MeshBuffer>(quad);

        log_started();
    }

    void draw_frame()
    {
        const float time = static_cast<float>(clock().elapsed());
        const float beat = pulse();
        const float width = static_cast<float>(context().width());
        const float height = static_cast<float>(context().height());
        const float aspect = width / height;

        std::array<glm::vec4, metaballs::ball_count> balls;
        for (std::size_t i = 0; i < paths.size(); ++i) {
            const Path& path = paths[i];
            balls[i] = glm::vec4(
                0.55f * aspect * std::sin(path.x_rate * time + path.phase),
                0.50f * std::sin(path.y_rate * time + 1.7f * path.phase),
                path.radius * (1.0f + 0.1f * beat), 0.0f);
        }

        context().clear(0.0f, 0.0f, 0.0f);

        const gfx::gles2::Program& shader = program();
        shader.use();
        shader.set_uniform("u_params",
                           glm::vec4(time, aspect, beat, 2.0f / height));
        shader.set_uniform("u_balls", balls.data(), metaballs::ball_count);
        _quad->draw(shader, "a_position", "a_color");

        draw_text();
    }

private:
    std::unique_ptr<gfx::gles2::MeshBuffer> _quad;
};

} // namespace

int main(int argc, char** argv)
{
    app::gles2::Options options;
    if (const auto status =
            app::gles2::parse_options(variants, usage, argc, argv, options)) {
        return *status;
    }

    // Before SDL_Init: pref_path needs no video subsystem, and a failure during
    // construction should already have somewhere to be logged.
    const app::LogSession log(program_name);
    return app::run_guarded(program_name, [&] {
        Demo demo(options);
        return demo.run();
    });
}
