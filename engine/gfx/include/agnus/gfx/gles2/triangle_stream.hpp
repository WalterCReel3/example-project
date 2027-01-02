#pragma once

#include <cstddef>

#include <glm/vec3.hpp>

namespace gfx
{
namespace gles2
{

class Program;

//============================================================================
//
// Unindexed triangles that are replaced every frame
//
// MeshBuffer is the other end of the range: geometry uploaded once and drawn
// many times, with three buffers, an index list and a 65535-vertex ceiling.
// Geometry that is regenerated each frame — a surface extracted from a moving
// field, a particle trail — wants none of that. It wants one call that hands
// over the new triangles and one that draws them.
//
// Positions and normals are separate arrays because that is how a caller
// building them naturally holds them; the two are uploaded to two buffers and
// need no interleaving step. There are no indexes, so there is no 16-bit limit
// to hit: GLES 2.0 core only constrains glDrawElements. The cost is that a
// vertex shared by six triangles is stored six times.
//
// Each upload reallocates the buffer's store (glBufferData with the new size),
// which lets the driver hand back fresh memory instead of stalling on the one
// the previous frame's draw may still be reading.
//
//     TriangleStream stream;
//     stream.upload(positions.data(), normals.data(), positions.size());
//     stream.draw(program, "a_position", "a_normal");
//
//============================================================================
class TriangleStream
{
public:
    // Needs a current GL context.
    TriangleStream();
    ~TriangleStream();

    TriangleStream(TriangleStream&& rh) noexcept;
    TriangleStream& operator=(TriangleStream&& rh) noexcept;
    TriangleStream(const TriangleStream&) = delete;
    TriangleStream& operator=(const TriangleStream&) = delete;

    // Replaces the contents with `vertex_count` positions and as many normals;
    // three consecutive vertices make a triangle. Zero is allowed and makes
    // draw() a no-op. Throws std::invalid_argument if the count is not a
    // multiple of three, or a null pointer is given with a non-zero count.
    void upload(const glm::vec3* positions, const glm::vec3* normals,
                std::size_t vertex_count);

    // The program must already be in use() and have its uniforms set, as for
    // MeshBuffer::draw. A name the program does not have is skipped rather
    // than reported, because GL also reports an attribute the shader never
    // reads as absent; a missing position attribute draws nothing.
    void draw(const Program& program, const char* position_attribute,
              const char* normal_attribute) const;

    std::size_t vertex_count() const { return _vertex_count; }

private:
    void release();

    unsigned int _position_buffer;
    unsigned int _normal_buffer;
    std::size_t _vertex_count;
};

} // namespace gles2
} // namespace gfx
