#pragma once

#include <string>

//============================================================================
//
// The metaballs shaders, GLSL ES 1.00
//
// One vertex shader and one fragment shader per variant. Every variant is the
// same scene — a sum of smooth fields, one per ball, thresholded into a surface
// — and differs in what it does with the field once it has it. The field code
// is shared text prepended to each variant's body, so the three cannot drift
// apart on what a ball is.
//
// Uniforms, the same for every variant:
//
//   u_params   x time in seconds, y aspect ratio, z music pulse 0..1,
//              w world units per pixel (what the edge anti-aliasing is
//              measured against)
//   u_balls[]  xy centre in world units, z influence radius; w unused
//
// The world is `v_uv * (aspect, 1)`: the screen is two units tall and
// 2 * aspect wide, centred on the origin.
//
//============================================================================
namespace metaballs
{

// Constant, because GLSL ES 1.00 loops need constant bounds and the uniform
// array needs a constant size. Shared with the host so the two agree.
constexpr int ball_count = 8;

constexpr int variant_count = 3;

// Short name of a variant, for the window title and the log.
const char* variant_name(int variant);

const std::string& vertex_source();
const std::string& fragment_source(int variant);

} // namespace metaballs
