#pragma once

#include <array>
#include <cstddef>
#include <vector>

#include <glm/vec3.hpp>

//============================================================================
//
// Metaballs in three dimensions, and the surface extracted from them
//
// The field is a sum of one smooth bump per ball. A ball contributes
// (1 - (d/R)^2)^3 inside its radius R and exactly nothing outside, so the sum
// has finite support and a closed-form gradient, and a ball can never reach a
// sample further than R from its centre. The surface is where the sum equals a
// threshold; "inside" is the side where it is at least that.
//
// The pipeline each frame is: clear a grid of samples, add each ball into the
// cells it can reach, march the cubes of the grid, and give every vertex the
// normal of the field's gradient there. GLES 2 has no geometry or compute
// stage, so this is CPU work, and what it hands the GPU is a triangle list.
//
// Nothing here includes GL or SDL: it is the half of the demo a test can run.
//
//============================================================================
namespace marchingcubes
{

struct Ball {
    glm::vec3 centre;
    float radius;
};

// One ball's contribution at squared distance d2 from its centre.
inline float falloff(float d2, float radius)
{
    const float t = 1.0f - d2 / (radius * radius);
    return t > 0.0f ? t * t * t : 0.0f;
}

// The summed field, and its gradient. The gradient points towards stronger
// field, which is into the surface; the outward normal is its negation.
float field_at(const Ball* balls, std::size_t count, const glm::vec3& p);
glm::vec3 gradient_at(const Ball* balls, std::size_t count, const glm::vec3& p);

// A cube of field samples: `cells` cubes along each side, so `cells + 1`
// samples, spanning [-half_extent, half_extent] on every axis.
class Grid
{
public:
    Grid(int cells, float half_extent);

    int cells() const { return _cells; }
    int samples() const { return _cells + 1; }
    float half_extent() const { return _half_extent; }
    float cell_size() const { return _cell_size; }

    // The one definition of where sample i lies, used by sampling and by
    // extraction alike: two cubes sharing an edge must compute a vertex on it
    // from identical operands, or the surface would have hairline cracks.
    float coordinate(int i) const
    {
        return -_half_extent + static_cast<float>(i) * _cell_size;
    }

    glm::vec3 position(int x, int y, int z) const
    {
        return glm::vec3(coordinate(x), coordinate(y), coordinate(z));
    }

    float& at(int x, int y, int z) { return _values[index(x, y, z)]; }
    float at(int x, int y, int z) const { return _values[index(x, y, z)]; }

    void clear(float value = 0.0f);

    // Adds the ball's field to every sample it reaches; the rest are not
    // visited.
    void add(const Ball& ball);

    const float* data() const { return _values.data(); }

private:
    std::size_t index(int x, int y, int z) const
    {
        const std::size_t n = static_cast<std::size_t>(samples());
        return (static_cast<std::size_t>(z) * n + static_cast<std::size_t>(y)) *
                   n +
               static_cast<std::size_t>(x);
    }

    int _cells;
    float _half_extent;
    float _cell_size;
    std::vector<float> _values;
};

// Triangles as three vertices each, wound counter-clockwise seen from outside
// the surface. Normals are per vertex.
struct Surface {
    std::vector<glm::vec3> positions;
    std::vector<glm::vec3> normals;

    std::size_t triangle_count() const { return positions.size() / 3; }
    void clear()
    {
        positions.clear();
        normals.clear();
    }
};

// Appends the triangles of the surface at `iso` to `positions`. A sample
// counts as inside when it is at least `iso`. Vertices lie on cube edges,
// linearly interpolated between the two samples, and a vertex shared by
// several cubes is bit-identical in each. Triangles that collapse to a line
// because a sample sits exactly on the threshold are dropped.
//
// The surface is closed wherever it does not reach the grid's boundary: a cube
// face on the boundary has no neighbour to share its edges with.
void march(const Grid& grid, float iso, std::vector<glm::vec3>& positions);

// Number of triangles the table gives for one cube, by the bit pattern of
// which corners are inside (bit i is corner i). For checking the table.
int case_triangle_count(unsigned mask);

// Fills `normals` with the outward unit normal of the field at each position.
// Where the gradient vanishes, which a vertex on the threshold can only do at
// a saddle between balls, the normal is +y rather than NaN.
void shade(const Ball* balls, std::size_t count,
           const std::vector<glm::vec3>& positions,
           std::vector<glm::vec3>& normals);

// Sampling, marching and shading together, keeping the grid and the output
// vectors between frames so a steady-state frame allocates nothing.
class Mesher
{
public:
    Mesher(int cells, float half_extent, float iso);

    // Valid until the next call.
    const Surface& build(const Ball* balls, std::size_t count);

    const Grid& grid() const { return _grid; }
    float iso() const { return _iso; }

private:
    Grid _grid;
    float _iso;
    Surface _surface;
};

// ---------------------------------------------------------------------------
// The scene the demo shows
// ---------------------------------------------------------------------------

constexpr int ball_count = 8;

// Half the grid's side. Every ball stays inside it at its largest, so the field
// is zero on the boundary, the surface never touches it and is always closed:
// centres move within +-0.7 on each axis and radii are at most 0.84, which the
// pulse scales by at most 1.05.
constexpr float arena_half_extent = 1.7f;

// The surface threshold; with the falloff above, one ball alone has a surface
// at about 0.58 of its radius.
constexpr float surface_iso = 0.3f;

// Where the balls are `time` seconds in. `pulse` is 0 to 1 and swells every
// radius by up to 5 per cent.
std::array<Ball, ball_count> balls_at(float time, float pulse);

} // namespace marchingcubes
