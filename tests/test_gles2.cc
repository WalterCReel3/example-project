// gfx::gles2::Program — the uniform setters.
//
// Reads back what GL holds rather than trusting that the call was made, which
// is the only evidence a uniform upload gives. Needs a GLES2 context; see
// gles2_fixture.hpp for what happens without one.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include "gles2_fixture.hpp"

#include <gfx/gles2/api.hpp>
#include <gfx/gles2/program.hpp>

#include <glm/vec4.hpp>

namespace
{

const char* const vertex = R"(#version 100
attribute vec3 a_position;
void main() { gl_Position = vec4(a_position, 1.0); }
)";

// Every uniform is read, so the compiler cannot optimise one away and turn the
// location into -1.
const char* const fragment = R"(#version 100
precision mediump float;
uniform vec4 u_one;
uniform vec4 u_many[3];
void main() { gl_FragColor = u_one + u_many[0] + u_many[1] + u_many[2]; }
)";

glm::vec4 read_back(const gfx::gles2::Program& program, const char* name)
{
    const int location = program.uniform_location(name);
    REQUIRE(location >= 0);
    float value[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    gfx::gles2::gl::GetUniformfv(program.id(), location, value);
    return glm::vec4(value[0], value[1], value[2], value[3]);
}

} // namespace

TEST_CASE("vec4 uniforms round-trip")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::Program program("uniforms", vertex, fragment);
    program.use();

    program.set_uniform("u_one", glm::vec4(1.0f, 2.0f, 3.0f, 4.0f));
    CHECK(read_back(program, "u_one") == glm::vec4(1.0f, 2.0f, 3.0f, 4.0f));
}

TEST_CASE("a vec4 array fills every element")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::Program program("uniforms", vertex, fragment);
    program.use();

    const glm::vec4 values[3] = {{1.0f, 0.0f, 0.0f, 0.5f},
                                 {0.0f, 2.0f, 0.0f, 0.25f},
                                 {0.0f, 0.0f, 3.0f, 0.125f}};
    program.set_uniform("u_many", values, 3);

    // Each element by its own location: a setter that uploaded only the first,
    // or uploaded all three to element 0, passes a check of "u_many" alone.
    CHECK(read_back(program, "u_many[0]") == values[0]);
    CHECK(read_back(program, "u_many[1]") == values[1]);
    CHECK(read_back(program, "u_many[2]") == values[2]);
}

TEST_CASE("an absent uniform is not an error")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::Program program("uniforms", vertex, fragment);
    program.use();

    const glm::vec4 value(1.0f);
    CHECK_NOTHROW(program.set_uniform("u_not_there", value));
    CHECK_NOTHROW(program.set_uniform("u_not_there", &value, 1));
}
