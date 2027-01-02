#include <agnus/gfx/gles2/triangle_stream.hpp>

#include <agnus/gfx/gles2/api.hpp>
#include <agnus/gfx/gles2/program.hpp>

#include <stdexcept>

namespace gfx
{
namespace gles2
{

TriangleStream::TriangleStream()
    : _position_buffer(0)
    , _normal_buffer(0)
    , _vertex_count(0)
{
    gl::GenBuffers(1, &_position_buffer);
    gl::GenBuffers(1, &_normal_buffer);
    if (_position_buffer == 0 || _normal_buffer == 0) {
        release();
        throw std::runtime_error(
            "TriangleStream: glGenBuffers produced no name");
    }
}

TriangleStream::~TriangleStream()
{
    release();
}

void TriangleStream::release()
{
    if (_position_buffer != 0) {
        gl::DeleteBuffers(1, &_position_buffer);
        _position_buffer = 0;
    }
    if (_normal_buffer != 0) {
        gl::DeleteBuffers(1, &_normal_buffer);
        _normal_buffer = 0;
    }
}

TriangleStream::TriangleStream(TriangleStream&& rh) noexcept
    : _position_buffer(rh._position_buffer)
    , _normal_buffer(rh._normal_buffer)
    , _vertex_count(rh._vertex_count)
{
    rh._position_buffer = 0;
    rh._normal_buffer = 0;
    rh._vertex_count = 0;
}

TriangleStream& TriangleStream::operator=(TriangleStream&& rh) noexcept
{
    if (this != &rh) {
        release();
        _position_buffer = rh._position_buffer;
        _normal_buffer = rh._normal_buffer;
        _vertex_count = rh._vertex_count;
        rh._position_buffer = 0;
        rh._normal_buffer = 0;
        rh._vertex_count = 0;
    }
    return *this;
}

void TriangleStream::upload(const glm::vec3* positions,
                            const glm::vec3* normals, std::size_t vertex_count)
{
    if (vertex_count % 3 != 0) {
        throw std::invalid_argument(
            "TriangleStream: vertex count is not a whole number of triangles");
    }
    if (vertex_count != 0 && (positions == nullptr || normals == nullptr)) {
        throw std::invalid_argument("TriangleStream: null vertex data");
    }

    const GLsizeiptr bytes =
        static_cast<GLsizeiptr>(vertex_count * sizeof(glm::vec3));

    gl::BindBuffer(GL_ARRAY_BUFFER, _position_buffer);
    gl::BufferData(GL_ARRAY_BUFFER, bytes, positions, GL_STREAM_DRAW);
    gl::BindBuffer(GL_ARRAY_BUFFER, _normal_buffer);
    gl::BufferData(GL_ARRAY_BUFFER, bytes, normals, GL_STREAM_DRAW);
    gl::BindBuffer(GL_ARRAY_BUFFER, 0);

    _vertex_count = vertex_count;
}

void TriangleStream::draw(const Program& program,
                          const char* position_attribute,
                          const char* normal_attribute) const
{
    const int position = program.attribute_location(position_attribute);
    const int normal = program.attribute_location(normal_attribute);
    if (position < 0 || _vertex_count == 0) {
        return;
    }

    const GLuint position_index = static_cast<GLuint>(position);

    gl::BindBuffer(GL_ARRAY_BUFFER, _position_buffer);
    gl::EnableVertexAttribArray(position_index);
    gl::VertexAttribPointer(position_index, 3, GL_FLOAT, GL_FALSE,
                            sizeof(glm::vec3), nullptr);

    const bool has_normal = (normal >= 0);
    const GLuint normal_index = has_normal ? static_cast<GLuint>(normal) : 0;
    if (has_normal) {
        gl::BindBuffer(GL_ARRAY_BUFFER, _normal_buffer);
        gl::EnableVertexAttribArray(normal_index);
        gl::VertexAttribPointer(normal_index, 3, GL_FLOAT, GL_FALSE,
                                sizeof(glm::vec3), nullptr);
    }

    gl::DrawArrays(GL_TRIANGLES, 0, static_cast<GLsizei>(_vertex_count));

    gl::DisableVertexAttribArray(position_index);
    if (has_normal) {
        gl::DisableVertexAttribArray(normal_index);
    }
    gl::BindBuffer(GL_ARRAY_BUFFER, 0);
}

} // namespace gles2
} // namespace gfx
