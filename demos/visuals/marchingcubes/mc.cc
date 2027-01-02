#include "mc.hpp"

#include <glm/geometric.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <stdexcept>

namespace marchingcubes
{

namespace
{

// ---------------------------------------------------------------------------
// The cube: corners, edges, faces
// ---------------------------------------------------------------------------

// Corner i is at (x, y, z) = corner_offset[i]; bit i of a case mask says
// whether it is inside.
const int corner_offset[8][3] = {{0, 0, 0}, {1, 0, 0}, {1, 1, 0}, {0, 1, 0},
                                 {0, 0, 1}, {1, 0, 1}, {1, 1, 1}, {0, 1, 1}};

// Each edge runs along one axis from its `low` corner to its `high` one. The
// order matters: a vertex is interpolated from low to high, so every cube that
// shares the edge computes it with the same operands in the same order.
struct EdgeDef {
    int low;
    int high;
    int axis;
};

const EdgeDef edges[12] = {{0, 1, 0}, {1, 2, 1}, {3, 2, 0}, {0, 3, 1},
                           {4, 5, 0}, {5, 6, 1}, {7, 6, 0}, {4, 7, 1},
                           {0, 4, 2}, {1, 5, 2}, {2, 6, 2}, {3, 7, 2}};

// Corners of each face in counter-clockwise order seen from outside the cube,
// which is what makes "turn left" below mean the same thing for the two cubes
// that share a face.
const int faces[6][4] = {{0, 4, 7, 3}, {1, 2, 6, 5}, {0, 1, 5, 4},
                         {3, 7, 6, 2}, {0, 3, 2, 1}, {4, 5, 6, 7}};

int edge_between(int a, int b)
{
    for (int e = 0; e < 12; ++e) {
        if ((edges[e].low == a && edges[e].high == b) ||
            (edges[e].low == b && edges[e].high == a)) {
            return e;
        }
    }
    throw std::logic_error("marchingcubes: corners are not joined by an edge");
}

// ---------------------------------------------------------------------------
// The 256 cases
// ---------------------------------------------------------------------------

constexpr int max_triangles = 12;

struct Case {
    int triangles = 0;
    std::array<std::int8_t, 3 * max_triangles> edge = {};
};

// The table is derived, not transcribed. For each pattern of inside corners:
//
//   1. On every face, the surface is a set of line segments, each joining two
//      edges that the surface crosses. A segment goes from the edge where the
//      face's boundary enters the inside to the edge where it leaves, so the
//      inside is on its right seen from outside the cube.
//   2. Where a face has four crossings the inside corners are kept apart: each
//      corner is cut off by its own segment. That choice depends on the four
//      corner values and not on which cube is looking at the face, so the two
//      cubes sharing it always agree, and that agreement is the whole of what
//      keeps the surface closed.
//   3. Following segments from face to face closes them into loops, one per
//      patch of surface in the cube, and each loop is fanned into triangles.
//      Every crossing is the end of one segment and the start of the next,
//      which also fixes the winding: counter-clockwise seen from outside.
//
// This is the same family of tables as the usual 256-entry listing; where it
// differs it is in the diagonal fans, not in what is connected to what.
std::array<Case, 256> build_cases()
{
    std::array<Case, 256> cases;

    for (unsigned mask = 0; mask < 256; ++mask) {
        const auto inside = [mask](int corner) {
            return ((mask >> corner) & 1u) != 0;
        };

        std::array<int, 12> next;
        next.fill(-1);

        for (const auto& face : faces) {
            for (int k = 0; k < 4; ++k) {
                const int a = face[k];
                const int b = face[(k + 1) % 4];
                if (!(inside(a) && !inside(b))) {
                    continue;
                }
                // Walk back along the face to where it entered the inside.
                for (int back = 1; back <= 3; ++back) {
                    const int p = face[(k + 4 - back) % 4];
                    const int q = face[(k + 5 - back) % 4];
                    if (!inside(p) && inside(q)) {
                        next[static_cast<std::size_t>(edge_between(p, q))] =
                            edge_between(a, b);
                        break;
                    }
                }
            }
        }

        Case& out = cases[mask];
        std::array<bool, 12> visited;
        visited.fill(false);

        for (int start = 0; start < 12; ++start) {
            const std::size_t s = static_cast<std::size_t>(start);
            if (next[s] < 0 || visited[s]) {
                continue;
            }

            std::array<int, 12> loop;
            int length = 0;
            int current = start;
            do {
                const std::size_t c = static_cast<std::size_t>(current);
                if (current < 0 || visited[c]) {
                    throw std::logic_error(
                        "marchingcubes: a surface loop does not close");
                }
                visited[c] = true;
                loop[static_cast<std::size_t>(length++)] = current;
                current = next[c];
            } while (current != start);

            for (int i = 1; i + 1 < length; ++i) {
                if (out.triangles == max_triangles) {
                    throw std::logic_error(
                        "marchingcubes: case has too many triangles");
                }
                const std::size_t at =
                    static_cast<std::size_t>(3 * out.triangles++);
                out.edge[at] = static_cast<std::int8_t>(loop[0]);
                out.edge[at + 1] =
                    static_cast<std::int8_t>(loop[static_cast<std::size_t>(i)]);
                out.edge[at + 2] = static_cast<std::int8_t>(
                    loop[static_cast<std::size_t>(i + 1)]);
            }
        }
    }
    return cases;
}

const std::array<Case, 256>& case_table()
{
    static const std::array<Case, 256> table = build_cases();
    return table;
}

} // namespace

// ---------------------------------------------------------------------------
// The field
// ---------------------------------------------------------------------------

float field_at(const Ball* balls, std::size_t count, const glm::vec3& p)
{
    float sum = 0.0f;
    for (std::size_t i = 0; i < count; ++i) {
        const glm::vec3 d = p - balls[i].centre;
        sum += falloff(glm::dot(d, d), balls[i].radius);
    }
    return sum;
}

glm::vec3 gradient_at(const Ball* balls, std::size_t count, const glm::vec3& p)
{
    glm::vec3 gradient(0.0f);
    for (std::size_t i = 0; i < count; ++i) {
        const glm::vec3 d = p - balls[i].centre;
        const float r2 = balls[i].radius * balls[i].radius;
        const float t = 1.0f - glm::dot(d, d) / r2;
        if (t > 0.0f) {
            gradient -= (6.0f * t * t / r2) * d;
        }
    }
    return gradient;
}

// ---------------------------------------------------------------------------
// The grid
// ---------------------------------------------------------------------------

Grid::Grid(int cells, float half_extent)
    : _cells(cells)
    , _half_extent(half_extent)
    , _cell_size(2.0f * half_extent / static_cast<float>(cells))
{
    if (cells < 1 || !(half_extent > 0.0f)) {
        throw std::invalid_argument("marchingcubes: empty grid");
    }
    const std::size_t n = static_cast<std::size_t>(samples());
    _values.assign(n * n * n, 0.0f);
}

void Grid::clear(float value)
{
    std::fill(_values.begin(), _values.end(), value);
}

void Grid::add(const Ball& ball)
{
    const float r = ball.radius;
    const float r2 = r * r;
    const float last = static_cast<float>(_cells);

    // The first and last sample index within r of the centre along an axis,
    // clamped in floating point before the conversion so that a ball far
    // outside the grid is an empty range and not an overflowing cast.
    const auto first_index = [&](float c) {
        const float i = std::ceil((c - r + _half_extent) / _cell_size);
        return static_cast<int>(std::min(std::max(i, 0.0f), last + 1.0f));
    };
    const auto last_index = [&](float c) {
        const float i = std::floor((c + r + _half_extent) / _cell_size);
        return static_cast<int>(std::min(std::max(i, -1.0f), last));
    };

    const int x0 = first_index(ball.centre.x);
    const int x1 = last_index(ball.centre.x);
    const int y0 = first_index(ball.centre.y);
    const int y1 = last_index(ball.centre.y);
    const int z0 = first_index(ball.centre.z);
    const int z1 = last_index(ball.centre.z);

    for (int z = z0; z <= z1; ++z) {
        const float dz = coordinate(z) - ball.centre.z;
        for (int y = y0; y <= y1; ++y) {
            const float dy = coordinate(y) - ball.centre.y;
            const float rest = dz * dz + dy * dy;
            if (rest >= r2) {
                continue;
            }
            float* row = &at(0, y, z);
            for (int x = x0; x <= x1; ++x) {
                const float dx = coordinate(x) - ball.centre.x;
                const float t = 1.0f - (rest + dx * dx) / r2;
                if (t > 0.0f) {
                    row[x] += t * t * t;
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Extraction
// ---------------------------------------------------------------------------

int case_triangle_count(unsigned mask)
{
    return case_table()[mask & 255u].triangles;
}

void march(const Grid& grid, float iso, std::vector<glm::vec3>& positions)
{
    const std::array<Case, 256>& cases = case_table();

    const std::ptrdiff_t n = grid.samples();
    std::array<std::ptrdiff_t, 8> corner_step;
    for (std::size_t c = 0; c < 8; ++c) {
        corner_step[c] = corner_offset[c][0] + corner_offset[c][1] * n +
                         corner_offset[c][2] * n * n;
    }

    const float* const values = grid.data();
    const int cells = grid.cells();

    for (int z = 0; z < cells; ++z) {
        for (int y = 0; y < cells; ++y) {
            for (int x = 0; x < cells; ++x) {
                const float* const origin =
                    values +
                    (x + y * n + static_cast<std::ptrdiff_t>(z) * n * n);

                std::array<float, 8> corner;
                unsigned mask = 0;
                for (std::size_t c = 0; c < 8; ++c) {
                    corner[c] = origin[corner_step[c]];
                    mask |= (corner[c] >= iso ? 1u : 0u) << c;
                }
                if (mask == 0 || mask == 255) {
                    continue;
                }

                const Case& entry = cases[mask];

                // Each crossing is computed once per cube, on first use.
                std::array<glm::vec3, 12> vertex;
                unsigned computed = 0;
                const auto crossing = [&](int e) -> const glm::vec3& {
                    const std::size_t i = static_cast<std::size_t>(e);
                    if (!(computed & (1u << e))) {
                        computed |= 1u << e;
                        const EdgeDef& edge = edges[e];
                        const float low =
                            corner[static_cast<std::size_t>(edge.low)];
                        const float high =
                            corner[static_cast<std::size_t>(edge.high)];
                        const float t = (iso - low) / (high - low);
                        const int* o = corner_offset[edge.low];
                        glm::vec3 p =
                            grid.position(x + o[0], y + o[1], z + o[2]);
                        p[edge.axis] += t * grid.cell_size();
                        vertex[i] = p;
                    }
                    return vertex[i];
                };

                for (int t = 0; t < entry.triangles; ++t) {
                    const std::size_t at = static_cast<std::size_t>(3 * t);
                    const glm::vec3& a = crossing(entry.edge[at]);
                    const glm::vec3& b = crossing(entry.edge[at + 1]);
                    const glm::vec3& c = crossing(entry.edge[at + 2]);
                    if (a == b || b == c || a == c) {
                        continue;
                    }
                    positions.push_back(a);
                    positions.push_back(b);
                    positions.push_back(c);
                }
            }
        }
    }
}

void shade(const Ball* balls, std::size_t count,
           const std::vector<glm::vec3>& positions,
           std::vector<glm::vec3>& normals)
{
    normals.resize(positions.size());
    for (std::size_t i = 0; i < positions.size(); ++i) {
        const glm::vec3 gradient = gradient_at(balls, count, positions[i]);
        const float length2 = glm::dot(gradient, gradient);
        normals[i] = length2 > 1e-20f ? gradient * (-1.0f / std::sqrt(length2))
                                      : glm::vec3(0.0f, 1.0f, 0.0f);
    }
}

Mesher::Mesher(int cells, float half_extent, float iso)
    : _grid(cells, half_extent)
    , _iso(iso)
{
}

const Surface& Mesher::build(const Ball* balls, std::size_t count)
{
    _grid.clear();
    for (std::size_t i = 0; i < count; ++i) {
        _grid.add(balls[i]);
    }
    _surface.clear();
    march(_grid, _iso, _surface.positions);
    shade(balls, count, _surface.positions, _surface.normals);
    return _surface;
}

// ---------------------------------------------------------------------------
// The scene
// ---------------------------------------------------------------------------

namespace
{

// Every ball moves on a three-axis Lissajous figure, its own frequency and
// phase on each axis, so the paths cross at different angles and the balls
// drift into and out of each other rather than orbiting in step.
struct Path {
    glm::vec3 rate;
    glm::vec3 phase;
    float radius;
};

const std::array<Path, ball_count> paths = {{
    {{0.31f, 0.43f, 0.27f}, {0.0f, 1.0f, 2.0f}, 0.84f},
    {{0.47f, 0.29f, 0.39f}, {0.9f, 2.1f, 0.3f}, 0.78f},
    {{0.37f, 0.53f, 0.33f}, {1.8f, 0.4f, 4.1f}, 0.74f},
    {{0.57f, 0.35f, 0.51f}, {2.7f, 3.3f, 1.2f}, 0.80f},
    {{0.41f, 0.61f, 0.25f}, {3.6f, 5.0f, 2.2f}, 0.72f},
    {{0.53f, 0.33f, 0.59f}, {4.5f, 1.6f, 3.4f}, 0.76f},
    {{0.29f, 0.49f, 0.45f}, {5.4f, 4.2f, 5.2f}, 0.70f},
    {{0.63f, 0.37f, 0.43f}, {6.2f, 2.8f, 0.9f}, 0.82f},
}};

const float path_amplitude = 0.7f;

} // namespace

std::array<Ball, ball_count> balls_at(float time, float pulse)
{
    std::array<Ball, ball_count> balls;
    for (std::size_t i = 0; i < paths.size(); ++i) {
        const Path& path = paths[i];
        balls[i].centre =
            path_amplitude *
            glm::vec3(std::sin(path.rate.x * time + path.phase.x),
                      std::sin(path.rate.y * time + path.phase.y),
                      std::sin(path.rate.z * time + path.phase.z));
        balls[i].radius = path.radius * (1.0f + 0.05f * pulse);
    }
    return balls;
}

} // namespace marchingcubes
