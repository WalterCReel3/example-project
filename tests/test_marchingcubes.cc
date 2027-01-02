// marchingcubes: the extraction, and the shaders in a real GL context.
//
// Most of this is arithmetic on a grid and needs nothing. What it pins is what
// a picture cannot: that the surface is closed (every edge shared by exactly
// two triangles, wound oppositely), that it is where the field says it is, that
// its normals are the field's, and that none of that fails for the balls the
// demo actually moves. A hole in the mesh or a flipped triangle is a flicker at
// one angle on one frame, which is not something to find by looking.
//
// The cases that need a GLES2 context return without asserting when there is
// none; see gles2_fixture.hpp.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include "gles2_fixture.hpp"

#include <wreel/gfx/gles2/api.hpp>
#include <wreel/gfx/gles2/program.hpp>
#include <wreel/gfx/gles2/triangle_stream.hpp>

#include <glm/geometric.hpp>
#include <glm/gtc/matrix_transform.hpp>
#include <glm/mat4x4.hpp>
#include <glm/vec3.hpp>
#include <glm/vec4.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>
#include <map>
#include <numeric>
#include <random>
#include <utility>
#include <vector>

#include "../demos/visuals/marchingcubes/mc.hpp"
#include "../demos/visuals/marchingcubes/shaders.hpp"

namespace
{

using marchingcubes::Ball;
using marchingcubes::Grid;
using marchingcubes::Mesher;

// What a list of triangles is, topologically, after welding vertices that
// share a position. The extraction computes a shared vertex from identical
// operands in every cube that has it, so equal means bit-equal here and no
// tolerance is involved: a crack would show up as a vertex that is not shared.
struct Topology {
    std::size_t vertices = 0;
    std::size_t edges = 0;
    std::size_t triangles = 0;

    // Sides that are used a different number of times in one direction than in
    // the other, which is a crack or a flipped triangle: a closed surface
    // crosses every side once each way. Sides lying in a boundary plane, when
    // one is given, are not counted.
    std::size_t unmatched = 0;
    // Sides used by more than one triangle in the same direction. A surface
    // can have these and still be closed, where four triangles meet along one
    // side; none of the smooth fields below should.
    std::size_t doubled = 0;

    int components = 0;

    long euler() const
    {
        return static_cast<long>(vertices) - static_cast<long>(edges) +
               static_cast<long>(triangles);
    }
    bool closed() const { return unmatched == 0; }
};

typedef std::array<float, 3> Key;

Key key_of(const glm::vec3& p)
{
    return Key{{p.x, p.y, p.z}};
}

// `box` is the half extent of a cube whose faces are allowed to be open: an
// edge with both ends on the same face of it is not an error to lack a
// neighbour. Zero means nothing is allowed to be open.
Topology analyse(const std::vector<glm::vec3>& positions, float box = 0.0f)
{
    Topology result;
    result.triangles = positions.size() / 3;

    std::map<Key, std::size_t> ids;
    std::vector<glm::vec3> welded;
    const auto id_of = [&](const glm::vec3& p) {
        const auto found = ids.emplace(key_of(p), welded.size());
        if (found.second) {
            welded.push_back(p);
        }
        return found.first->second;
    };

    typedef std::pair<std::size_t, std::size_t> Edge;
    std::map<Edge, int> directed;
    for (std::size_t t = 0; t < result.triangles; ++t) {
        const std::size_t v[3] = {id_of(positions[3 * t]),
                                  id_of(positions[3 * t + 1]),
                                  id_of(positions[3 * t + 2])};
        for (int i = 0; i < 3; ++i) {
            ++directed[Edge(v[i], v[(i + 1) % 3])];
        }
    }
    result.vertices = welded.size();

    std::vector<std::size_t> parent(welded.size());
    std::iota(parent.begin(), parent.end(), std::size_t(0));
    const auto root = [&](std::size_t i) {
        while (parent[i] != i) {
            parent[i] = parent[parent[i]];
            i = parent[i];
        }
        return i;
    };

    std::size_t undirected = 0;
    for (const auto& entry : directed) {
        const Edge& e = entry.first;
        if (entry.second > 1) {
            ++result.doubled;
        }
        const auto reverse = directed.find(Edge(e.second, e.first));
        const int opposite = (reverse == directed.end()) ? 0 : reverse->second;
        if (opposite != entry.second) {
            const glm::vec3& a = welded[e.first];
            const glm::vec3& b = welded[e.second];
            bool on_boundary = false;
            if (box > 0.0f) {
                for (int axis = 0; axis < 3; ++axis) {
                    for (float side : {-box, box}) {
                        on_boundary =
                            on_boundary || (a[axis] == side && b[axis] == side);
                    }
                }
            }
            if (!on_boundary) {
                ++result.unmatched;
            }
        }
        if (reverse == directed.end() || e.first < e.second) {
            ++undirected;
        }
        parent[root(e.first)] = root(e.second);
    }
    result.edges = undirected;

    for (std::size_t i = 0; i < welded.size(); ++i) {
        if (root(i) == i) {
            ++result.components;
        }
    }
    return result;
}

bool all_finite(const marchingcubes::Surface& surface)
{
    const auto finite = [](const glm::vec3& v) {
        return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
    };
    return std::all_of(surface.positions.begin(), surface.positions.end(),
                       finite) &&
           std::all_of(surface.normals.begin(), surface.normals.end(), finite);
}

float boundary_maximum(const Grid& grid)
{
    float largest = 0.0f;
    const int last = grid.cells();
    for (int z = 0; z <= last; ++z) {
        for (int y = 0; y <= last; ++y) {
            for (int x = 0; x <= last; ++x) {
                if (x == 0 || y == 0 || z == 0 || x == last || y == last ||
                    z == last) {
                    largest = std::max(largest, grid.at(x, y, z));
                }
            }
        }
    }
    return largest;
}

// The radius at which one ball's field falls to `iso`.
float surface_radius(float radius, float iso)
{
    return radius * std::sqrt(1.0f - std::cbrt(iso));
}

const int cells = 32;
const float half_extent = marchingcubes::arena_half_extent;
const float iso = marchingcubes::surface_iso;

} // namespace

TEST_CASE("the table has nothing to draw for an empty or a full cube")
{
    CHECK(marchingcubes::case_triangle_count(0) == 0);
    CHECK(marchingcubes::case_triangle_count(255) == 0);

    for (unsigned mask = 1; mask < 255; ++mask) {
        CAPTURE(mask);
        const int count = marchingcubes::case_triangle_count(mask);
        CHECK(count >= 1);
        CHECK(count <= 12);
    }
    for (unsigned corner = 0; corner < 8; ++corner) {
        CAPTURE(corner);
        CHECK(marchingcubes::case_triangle_count(1u << corner) == 1);
        CHECK(marchingcubes::case_triangle_count(255u ^ (1u << corner)) == 1);
    }
}

TEST_CASE("every case of a lone cube touches exactly its crossed edges")
{
    // One cube whose corners are 1 (inside) or 0 against a threshold of a half,
    // so every vertex is an edge midpoint and an edge is crossed exactly when
    // its ends differ.
    const float h = 0.5f;
    for (unsigned mask = 1; mask < 255; ++mask) {
        CAPTURE(mask);
        Grid grid(1, h);
        const int offset[8][3] = {{0, 0, 0}, {1, 0, 0}, {1, 1, 0}, {0, 1, 0},
                                  {0, 0, 1}, {1, 0, 1}, {1, 1, 1}, {0, 1, 1}};
        for (int c = 0; c < 8; ++c) {
            grid.at(offset[c][0], offset[c][1], offset[c][2]) =
                ((mask >> c) & 1u) ? 1.0f : 0.0f;
        }

        std::vector<glm::vec3> positions;
        marchingcubes::march(grid, 0.5f, positions);
        CHECK(positions.size() ==
              3u * static_cast<std::size_t>(
                       marchingcubes::case_triangle_count(mask)));

        // Every vertex is the midpoint of an edge: two coordinates are a
        // corner's, one is zero.
        for (const glm::vec3& p : positions) {
            int midpoints = 0;
            for (int axis = 0; axis < 3; ++axis) {
                midpoints += (p[axis] == 0.0f) ? 1 : 0;
                CHECK(std::abs(p[axis]) <= h);
            }
            CHECK(midpoints == 1);
        }

        // No side is used more than once in a direction, and a side used in
        // both directions is a diagonal inside the cube, not one on its faces.
        const Topology topology = analyse(positions, h);
        CHECK(topology.doubled == 0);
        CHECK(topology.closed());
    }
}

TEST_CASE("neighbouring cubes agree on the face they share, for any field")
{
    // The property the whole surface rests on: take a 2x2x2 block of cubes with
    // arbitrary samples, and every side the surface has on a face between two
    // of them is met by the other cube. Only the outer faces may be open.
    // Values are drawn from a few levels, one of them the threshold itself, so
    // exact ties and the degenerate triangles they make are included.
    std::mt19937 random(12345);
    const float levels[4] = {0.0f, 0.5f, 1.0f, 0.25f};
    std::uniform_int_distribution<int> pick(0, 3);
    std::uniform_real_distribution<float> any(0.0f, 1.0f);

    for (int trial = 0; trial < 6000; ++trial) {
        Grid grid(2, 1.0f);
        const bool ties = (trial % 2) == 0;
        for (int z = 0; z <= 2; ++z) {
            for (int y = 0; y <= 2; ++y) {
                for (int x = 0; x <= 2; ++x) {
                    grid.at(x, y, z) =
                        ties ? levels[pick(random)] : any(random);
                }
            }
        }

        std::vector<glm::vec3> positions;
        marchingcubes::march(grid, 0.5f, positions);
        const Topology topology = analyse(positions, 1.0f);
        CAPTURE(trial);
        REQUIRE(topology.closed());
    }
}

TEST_CASE("an empty field and a full one have no surface")
{
    Grid grid(8, 1.0f);
    std::vector<glm::vec3> positions;

    grid.clear(0.0f);
    marchingcubes::march(grid, 0.3f, positions);
    CHECK(positions.empty());

    grid.clear(1.0f);
    marchingcubes::march(grid, 0.3f, positions);
    CHECK(positions.empty());

    // Exactly at the threshold counts as inside, so this is full too.
    grid.clear(0.3f);
    marchingcubes::march(grid, 0.3f, positions);
    CHECK(positions.empty());

    Mesher mesher(8, 1.0f, 0.3f);
    CHECK(mesher.build(nullptr, 0).triangle_count() == 0);
}

TEST_CASE("one ball is a sphere at the radius the field gives")
{
    const Ball ball = {glm::vec3(0.13f, -0.21f, 0.07f), 0.7f};
    Mesher mesher(cells, half_extent, iso);
    const marchingcubes::Surface& surface = mesher.build(&ball, 1);

    REQUIRE(surface.triangle_count() > 100);
    REQUIRE(surface.normals.size() == surface.positions.size());
    CHECK(all_finite(surface));

    const float expected = surface_radius(ball.radius, iso);
    float worst = 0.0f;
    float area = 0.0f;
    for (std::size_t i = 0; i < surface.positions.size(); ++i) {
        const glm::vec3 radial = surface.positions[i] - ball.centre;
        worst = std::max(worst, std::abs(glm::length(radial) - expected));

        // The field is radial, so its gradient is exactly so, and the normal
        // taken from it is the direction out of the centre.
        CHECK(std::abs(glm::length(surface.normals[i]) - 1.0f) < 1e-4f);
        CHECK(glm::dot(surface.normals[i], glm::normalize(radial)) > 0.9999f);
    }

    for (std::size_t t = 0; t < surface.triangle_count(); ++t) {
        const glm::vec3& a = surface.positions[3 * t];
        const glm::vec3& b = surface.positions[3 * t + 1];
        const glm::vec3& c = surface.positions[3 * t + 2];
        const glm::vec3 normal = glm::cross(b - a, c - a);
        area += 0.5f * glm::length(normal);

        // Wound counter-clockwise from outside: the face points away from the
        // centre.
        CHECK(glm::dot(normal, (a + b + c) / 3.0f - ball.centre) > 0.0f);
    }

    // Linear interpolation along an edge of a field that is not linear: the
    // vertices are on the surface to a fraction of a cell, not exactly.
    CHECK(worst < 0.01f);
    CHECK(area == doctest::Approx(4.0f * 3.14159265f * expected * expected)
                      .epsilon(0.01));

    const Topology topology = analyse(surface.positions);
    CHECK(topology.closed());
    CHECK(topology.doubled == 0);
    CHECK(topology.components == 1);
    CHECK(topology.euler() == 2);
}

TEST_CASE("two balls separate, touch and merge without a hole or a NaN")
{
    Mesher mesher(cells, half_extent, iso);

    // One ball's surface is 0.4 out from its centre; two merge a little before
    // their centres are twice that apart.
    int merged_at = -1;
    for (int step = 0; step <= 40; ++step) {
        const float gap = 2.0f - 0.04f * static_cast<float>(step);
        CAPTURE(gap);
        const Ball balls[2] = {{glm::vec3(-gap / 2.0f, 0.02f, 0.0f), 0.7f},
                               {glm::vec3(gap / 2.0f, 0.0f, 0.03f), 0.7f}};

        const marchingcubes::Surface& surface = mesher.build(balls, 2);
        CHECK(all_finite(surface));
        CHECK(surface.triangle_count() > 100);
        CHECK(surface.triangle_count() < 20000);

        const Topology topology = analyse(surface.positions);
        CHECK(topology.closed());
        CHECK(topology.euler() == 2 * topology.components);
        if (topology.components == 1 && merged_at < 0) {
            merged_at = step;
        }
        if (merged_at >= 0) {
            CHECK(topology.components == 1);
        }
    }

    // Two spheres when far apart and one body when close, with the change
    // somewhere in between rather than never or at the first step.
    CHECK(merged_at > 0);
    CHECK(merged_at < 40);
}

TEST_CASE("the scene the demo runs stays closed, finite and inside its grid")
{
    Mesher mesher(cells, half_extent, iso);
    std::size_t most = 0;
    int fewest_bodies = 1000;
    int most_bodies = 0;

    for (int step = 0; step < 600; ++step) {
        const float time = 0.37f * static_cast<float>(step);
        const float pulse = 0.5f + 0.5f * std::sin(time * 1.3f);
        const auto balls = marchingcubes::balls_at(time, pulse);
        CAPTURE(time);

        const marchingcubes::Surface& surface =
            mesher.build(balls.data(), balls.size());
        REQUIRE(all_finite(surface));
        REQUIRE(surface.triangle_count() > 0);
        REQUIRE(boundary_maximum(mesher.grid()) == 0.0f);

        const Topology topology = analyse(surface.positions);
        REQUIRE(topology.closed());
        REQUIRE(topology.euler() % 2 == 0);
        most = std::max(most, surface.triangle_count());
        fewest_bodies = std::min(fewest_bodies, topology.components);
        most_bodies = std::max(most_bodies, topology.components);
    }

    CAPTURE(most);
    CHECK(most < 40000);

    // The point of the scene is that the balls merge and part: over the run
    // it is sometimes one body and sometimes several.
    CAPTURE(fewest_bodies);
    CAPTURE(most_bodies);
    CHECK(fewest_bodies <= 2);
    CHECK(most_bodies >= 3);
}

TEST_CASE("the gradient is the derivative of the field")
{
    const auto balls = marchingcubes::balls_at(3.0f, 0.4f);
    std::mt19937 random(99);
    std::uniform_real_distribution<float> any(-1.4f, 1.4f);

    const float h = 1e-3f;
    int tested = 0;
    for (int i = 0; i < 200; ++i) {
        const glm::vec3 p(any(random), any(random), any(random));
        const glm::vec3 g =
            marchingcubes::gradient_at(balls.data(), balls.size(), p);
        for (int axis = 0; axis < 3; ++axis) {
            glm::vec3 lo = p;
            glm::vec3 hi = p;
            lo[axis] -= h;
            hi[axis] += h;
            const float numeric =
                (marchingcubes::field_at(balls.data(), balls.size(), hi) -
                 marchingcubes::field_at(balls.data(), balls.size(), lo)) /
                (2.0f * h);
            CHECK(g[axis] == doctest::Approx(numeric).epsilon(0.02).scale(1.0));
            ++tested;
        }
    }
    CHECK(tested == 600);
}

TEST_CASE("a ball outside the grid, or only partly in it, is harmless")
{
    Grid grid(8, 1.0f);

    grid.add({glm::vec3(50.0f, 0.0f, 0.0f), 0.5f});
    grid.add({glm::vec3(0.0f, -1e30f, 0.0f), 0.5f});
    for (int z = 0; z <= 8; ++z) {
        for (int y = 0; y <= 8; ++y) {
            for (int x = 0; x <= 8; ++x) {
                CHECK(grid.at(x, y, z) == 0.0f);
            }
        }
    }

    // Straddling a face: every sample it writes is what the field says.
    const Ball edge = {glm::vec3(1.0f, 0.0f, 0.0f), 0.6f};
    grid.add(edge);
    for (int z = 0; z <= 8; ++z) {
        for (int y = 0; y <= 8; ++y) {
            for (int x = 0; x <= 8; ++x) {
                CHECK(grid.at(x, y, z) ==
                      doctest::Approx(marchingcubes::field_at(
                          &edge, 1, grid.position(x, y, z))));
            }
        }
    }
}

namespace
{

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

} // namespace

TEST_CASE("every variant compiles and links")
{
    Gles2Fixture gl(64, 64);
    if (!gl.available()) {
        return;
    }

    for (int i = 0; i < marchingcubes::variant_count; ++i) {
        CAPTURE(marchingcubes::variant_name(i));
        CHECK_NOTHROW(gfx::gles2::Program(marchingcubes::variant_name(i),
                                          marchingcubes::vertex_source(),
                                          marchingcubes::fragment_source(i)));
    }
}

TEST_CASE("every variant draws a ball where the camera sees it, and only there")
{
    const int size = 96;
    Gles2Fixture gl(size, size);
    if (!gl.available()) {
        return;
    }

    // One ball at the origin, seen from the demo's distance down the z axis.
    const Ball ball = {glm::vec3(0.0f), 1.2f};
    Mesher mesher(cells, half_extent, iso);
    const marchingcubes::Surface& surface = mesher.build(&ball, 1);
    REQUIRE(surface.triangle_count() > 100);

    gfx::gles2::TriangleStream stream;
    stream.upload(surface.positions.data(), surface.normals.data(),
                  surface.positions.size());

    const glm::vec3 eye(0.0f, 0.0f, 4.6f);
    const glm::mat4 view =
        glm::lookAt(eye, glm::vec3(0.0f), glm::vec3(0.0f, 1.0f, 0.0f));
    const glm::mat4 projection =
        glm::perspective(glm::radians(45.0f), 1.0f, 0.5f, 20.0f);

    for (int i = 0; i < marchingcubes::variant_count; ++i) {
        CAPTURE(marchingcubes::variant_name(i));

        const gfx::gles2::Program program(marchingcubes::variant_name(i),
                                          marchingcubes::vertex_source(),
                                          marchingcubes::fragment_source(i));
        const glm::vec3 background = marchingcubes::background(i);
        gl.context->clear(background.r, background.g, background.b);
        program.use();
        program.set_uniform("u_mvp", projection * view);
        program.set_uniform("u_eye", glm::vec4(eye, 1.0f));
        program.set_uniform("u_params", glm::vec4(1.0f, 0.5f, 0.0f, 0.0f));
        stream.draw(program, "a_position", "a_normal");

        // The ball is about 18 pixels in radius here. Somewhere along its
        // diameter the picture has to differ from the corner, which nothing
        // drew on, and the corner has to be the clear colour.
        const Pixel corner = read_pixel(1, 1);
        CHECK(distance(corner,
                       Pixel{static_cast<int>(background.r * 255.0f + 0.5f),
                             static_cast<int>(background.g * 255.0f + 0.5f),
                             static_cast<int>(background.b * 255.0f + 0.5f)}) <=
              2);

        int most = 0;
        for (int x = size / 2 - 14; x <= size / 2 + 14; ++x) {
            most = std::max(most, distance(read_pixel(x, size / 2), corner));
        }
        CHECK(most > 40);

        // Outside the ball's outline, just past its edge, nothing was drawn.
        CHECK(distance(read_pixel(size / 2 + 30, size / 2), corner) <= 2);
    }
}
