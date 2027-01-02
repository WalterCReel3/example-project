// The metaballs shaders, in a real GL context.
//
// The shader text is the only part of the demo with enough in it to be wrong in
// a way that does not show until run time: GLSL ES 1.00 has constant-bound
// loops, mandatory fragment precision and no implicit conversions, and a
// compiler that is stricter than the one the shader was written against rejects
// it with a message and no other symptom. So this compiles and links every
// variant, then draws each and checks that something is on the screen.
//
// Needs a GLES2 context; see gles2_fixture.hpp for what happens without one.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include "gles2_fixture.hpp"

#include <wreel/gfx/gles2/api.hpp>
#include <wreel/gfx/gles2/mesh_buffer.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/types.hpp>

#include <glm/vec4.hpp>

#include <array>
#include <cstdlib>

#include "../demos/visuals/metaballs/shaders.hpp"

namespace
{

const int size = 64;

struct Pixel {
    int r;
    int g;
    int b;
};

Pixel read_pixel(int x, int y)
{
    unsigned char rgba[4] = {0, 0, 0, 0};
    gfx::gles2::gl::PixelStorei(GL_PACK_ALIGNMENT, 1);
    gfx::gles2::gl::ReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    return Pixel{rgba[0], rgba[1], rgba[2]};
}

int distance(const Pixel& a, const Pixel& b)
{
    return std::abs(a.r - b.r) + std::abs(a.g - b.g) + std::abs(a.b - b.b);
}

gfx::Mesh unit_quad()
{
    gfx::Mesh quad;
    quad.vertices = {{-1.0f, -1.0f, 0.0f},
                     {1.0f, -1.0f, 0.0f},
                     {1.0f, 1.0f, 0.0f},
                     {-1.0f, 1.0f, 0.0f}};
    quad.colors.assign(quad.vertices.size(), glm::vec3(1.0f));
    quad.indexes = {0, 1, 2, 0, 2, 3};
    return quad;
}

} // namespace

TEST_CASE("every variant compiles and links")
{
    Gles2Fixture gl(size, size);
    if (!gl.available()) {
        return;
    }

    for (int i = 0; i < metaballs::variant_count; ++i) {
        CAPTURE(metaballs::variant_name(i));
        CHECK_NOTHROW(gfx::gles2::Program(metaballs::variant_name(i),
                                          metaballs::vertex_source(),
                                          metaballs::fragment_source(i)));
    }
}

TEST_CASE("every variant draws a ball, and only where the ball is")
{
    Gles2Fixture gl(size, size);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::MeshBuffer quad(unit_quad());

    // One ball at the centre and the rest far off the screen. The far ones
    // reach nothing: the field is exactly zero beyond a ball's radius.
    std::array<glm::vec4, metaballs::ball_count> balls;
    balls.fill(glm::vec4(50.0f, 50.0f, 0.5f, 0.0f));
    balls[0] = glm::vec4(0.0f, 0.0f, 0.9f, 0.0f);

    for (int i = 0; i < metaballs::variant_count; ++i) {
        CAPTURE(metaballs::variant_name(i));

        const gfx::gles2::Program program(metaballs::variant_name(i),
                                          metaballs::vertex_source(),
                                          metaballs::fragment_source(i));
        gl.context->clear(0.0f, 0.0f, 0.0f);
        program.use();
        program.set_uniform("u_params",
                            glm::vec4(0.0f, 1.0f, 0.0f, 2.0f / size));
        program.set_uniform("u_balls", balls.data(), metaballs::ball_count);
        quad.draw(program, "a_position", "a_color");

        const Pixel centre = read_pixel(size / 2, size / 2);
        const Pixel corner = read_pixel(1, 1);
        CAPTURE(centre.r);
        CAPTURE(centre.g);
        CAPTURE(centre.b);
        CAPTURE(corner.r);
        CAPTURE(corner.g);
        CAPTURE(corner.b);
        CHECK(distance(centre, corner) > 40);
    }
}
