// gfx::gles2::Program — the uniform setters — and gfx::gles2::TriangleStream.
//
// Reads back what GL holds rather than trusting that the call was made, which
// is the only evidence a uniform upload gives; the stream is checked by the
// pixels it draws. Needs a GLES2 context; see gles2_fixture.hpp for what
// happens without one.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include "gles2_fixture.hpp"

#include <wreel/gfx/gles2/api.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/gles2/triangle_stream.hpp>

#include <glm/vec3.hpp>
#include <glm/vec4.hpp>

#include <stdexcept>
#include <utility>
#include <vector>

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

namespace
{

// Each vertex's normal comes out as the colour of the pixels it covers, so a
// pixel says which upload it came from.
const char* const stream_vertex = R"(#version 100
attribute vec3 a_position;
attribute vec3 a_normal;
varying vec3 v_colour;
void main()
{
    v_colour = a_normal;
    gl_Position = vec4(a_position, 1.0);
}
)";

const char* const stream_fragment = R"(#version 100
precision mediump float;
varying vec3 v_colour;
void main() { gl_FragColor = vec4(v_colour, 1.0); }
)";

// A triangle covering the middle of the viewport and leaving the corners alone.
std::vector<glm::vec3> middle_triangle()
{
    return {{-0.8f, -0.8f, 0.0f}, {0.8f, -0.8f, 0.0f}, {0.0f, 0.8f, 0.0f}};
}

std::vector<glm::vec3> flat_normals(const glm::vec3& normal)
{
    return std::vector<glm::vec3>(3, normal);
}

struct Rgb {
    int r;
    int g;
    int b;
};

Rgb pixel(int x, int y)
{
    unsigned char rgba[4] = {0, 0, 0, 0};
    gfx::gles2::gl::PixelStorei(GL_PACK_ALIGNMENT, 1);
    gfx::gles2::gl::ReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    return Rgb{rgba[0], rgba[1], rgba[2]};
}

} // namespace

TEST_CASE("a stream draws what was last uploaded, and nothing after an empty "
          "upload")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::Program program("stream", stream_vertex, stream_fragment);
    gfx::gles2::TriangleStream stream;
    const std::vector<glm::vec3> positions = middle_triangle();

    const auto draw = [&]() {
        gl.context->clear(0.0f, 0.0f, 0.0f);
        program.use();
        stream.draw(program, "a_position", "a_normal");
    };

    const std::vector<glm::vec3> red = flat_normals(glm::vec3(1, 0, 0));
    stream.upload(positions.data(), red.data(), positions.size());
    CHECK(stream.vertex_count() == 3);
    draw();
    CHECK(pixel(32, 24).r == 255);
    CHECK(pixel(32, 24).g == 0);
    CHECK(pixel(1, 62).r == 0);

    // A second upload replaces the first rather than adding to it.
    const std::vector<glm::vec3> green = flat_normals(glm::vec3(0, 1, 0));
    stream.upload(positions.data(), green.data(), positions.size());
    draw();
    CHECK(pixel(32, 24).r == 0);
    CHECK(pixel(32, 24).g == 255);

    // Two triangles: the count follows the upload, not the first one.
    std::vector<glm::vec3> two = positions;
    two.insert(two.end(), positions.begin(), positions.end());
    std::vector<glm::vec3> two_normals = green;
    two_normals.insert(two_normals.end(), green.begin(), green.end());
    stream.upload(two.data(), two_normals.data(), two.size());
    CHECK(stream.vertex_count() == 6);
    draw();
    CHECK(pixel(32, 24).g == 255);

    stream.upload(nullptr, nullptr, 0);
    CHECK(stream.vertex_count() == 0);
    draw();
    CHECK(pixel(32, 24).g == 0);
}

TEST_CASE("a stream refuses what is not whole triangles")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    gfx::gles2::TriangleStream stream;
    const std::vector<glm::vec3> positions = middle_triangle();
    const std::vector<glm::vec3> normals = flat_normals(glm::vec3(1, 0, 0));

    CHECK_THROWS_AS(stream.upload(positions.data(), normals.data(), 2),
                    std::invalid_argument);
    CHECK_THROWS_AS(stream.upload(nullptr, normals.data(), 3),
                    std::invalid_argument);
    CHECK_THROWS_AS(stream.upload(positions.data(), nullptr, 3),
                    std::invalid_argument);
    CHECK(stream.vertex_count() == 0);
}

TEST_CASE("a moved stream draws, and the moved-from one has nothing")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    const gfx::gles2::Program program("stream", stream_vertex, stream_fragment);
    gfx::gles2::TriangleStream first;
    const std::vector<glm::vec3> positions = middle_triangle();
    const std::vector<glm::vec3> red = flat_normals(glm::vec3(1, 0, 0));
    first.upload(positions.data(), red.data(), positions.size());

    gfx::gles2::TriangleStream second(std::move(first));
    CHECK(first.vertex_count() == 0);
    CHECK(second.vertex_count() == 3);

    gl.context->clear(0.0f, 0.0f, 0.0f);
    program.use();
    first.draw(program, "a_position", "a_normal");
    CHECK(pixel(32, 24).r == 0);
    second.draw(program, "a_position", "a_normal");
    CHECK(pixel(32, 24).r == 255);
}
