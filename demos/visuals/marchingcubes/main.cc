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

#include <wreel/app/gles2/shader_demo.hpp>
#include <wreel/app/guard.hpp>
#include <wreel/app/log.hpp>
#include <wreel/gfx/gles2/triangle_stream.hpp>
#include <wreel/util/logging.hpp>

#include <glm/gtc/matrix_transform.hpp>
#include <glm/mat4x4.hpp>
#include <glm/vec3.hpp>
#include <glm/vec4.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <string>

#include "mc.hpp"
#include "shaders.hpp"

namespace
{

const char* const program_name = "marchingcubes";

const app::gles2::Variants variants = {
    program_name,
    marchingcubes::variant_count,
    marchingcubes::variant_name,
    marchingcubes::vertex_source,
    marchingcubes::fragment_source,
};

// Cubes along each side of the sampling grid. The cost of a frame is dominated
// by the cube march and so grows with the cube of this; the figure in the
// README says what 32 costs.
const int default_cells = 32;

struct Options : app::gles2::Options {
    int cells = default_cells;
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

// Where the work of a frame goes, kept so a run can say what extraction costs.
struct Timings {
    double extract_total = 0.0;
    double extract_worst = 0.0;
    double upload_total = 0.0;
    double triangle_total = 0.0;
    long frames = 0;
};

class Demo : public app::gles2::ShaderDemo<Demo>
{
public:
    explicit Demo(const Options& options)
        : ShaderDemo(variants, options)
        , _cells(options.cells)
        , _mesher(options.cells, marchingcubes::arena_half_extent,
                  marchingcubes::surface_iso)
    {
        log_started(", " + std::to_string(_cells) + "^3 grid");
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
        const float time = static_cast<float>(clock().elapsed());
        const float beat = pulse();
        const float aspect = static_cast<float>(context().width()) /
                             static_cast<float>(context().height());

        const auto balls = marchingcubes::balls_at(time, beat);

        const auto extract_start = std::chrono::steady_clock::now();
        const marchingcubes::Surface& surface =
            _mesher.build(balls.data(), balls.size());
        const double extract = milliseconds_since(extract_start);

        const auto upload_start = std::chrono::steady_clock::now();
        _stream.upload(surface.positions.data(), surface.normals.data(),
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

        const glm::vec3 background = marchingcubes::background(variant());
        context().clear(background.r, background.g, background.b);

        const gfx::gles2::Program& shader = program();
        shader.use();
        shader.set_uniform("u_mvp", projection * view);
        shader.set_uniform("u_eye", glm::vec4(eye, 1.0f));
        shader.set_uniform("u_params", glm::vec4(time, beat, 0.0f, 0.0f));
        _stream.draw(shader, "a_position", "a_normal");

        draw_text();
    }

    void finish() const
    {
        if (_timings.frames == 0) {
            return;
        }
        const double frames = static_cast<double>(_timings.frames);
        util::log_info("%s: %ld frames, %d^3 grid, %.0f triangles a frame; "
                       "extraction %.2f ms mean, %.2f ms worst; upload %.2f ms "
                       "mean",
                       program_name, _timings.frames, _cells,
                       _timings.triangle_total / frames,
                       _timings.extract_total / frames, _timings.extract_worst,
                       _timings.upload_total / frames);
    }

private:
    int _cells;
    marchingcubes::Mesher _mesher;
    Timings _timings;
    gfx::gles2::TriangleStream _stream;
};

} // namespace

int main(int argc, char** argv)
{
    Options options;
    if (const auto status =
            app::gles2::parse_options(variants, usage, argc, argv, options,
                                      {{"--cells", 8, 128, &options.cells}})) {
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
