#pragma once

#include <string>

#include <glm/vec3.hpp>

//============================================================================
//
// The marchingcubes shaders, GLSL ES 1.00
//
// One vertex shader and one fragment shader per variant. The geometry is
// already a smooth surface with a normal at every vertex, so a variant is only
// a way of colouring a position, a normal and a direction to the eye.
//
// Attributes: a_position (world space), a_normal (unit, outward).
//
// Uniforms:
//
//   u_mvp      world to clip
//   u_eye      xyz camera position in world space
//   u_params   x time in seconds, y music pulse 0..1
//
//============================================================================
namespace marchingcubes
{

constexpr int variant_count = 3;

// Short name of a variant, for the window title and the log.
const char* variant_name(int variant);

// What the frame is cleared to. The neon variant fades distant surface into it,
// so it is part of the shader's contract and not a free choice of the caller.
glm::vec3 background(int variant);

const std::string& vertex_source();
const std::string& fragment_source(int variant);

} // namespace marchingcubes
