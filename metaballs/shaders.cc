#include "shaders.hpp"

#include <array>

namespace metaballs
{

namespace
{

// The quad is drawn in clip space with no transform: the fragment shader does
// everything, and v_uv is the only thing it needs from this stage.
const char* const vertex_text = R"glsl(#version 100
attribute vec3 a_position;
varying vec2 v_uv;
void main()
{
    v_uv = a_position.xy;
    gl_Position = vec4(a_position.xy, 0.0, 1.0);
}
)glsl";

// `#version 100` has to be the first thing in the source, which is why each
// variant is assembled as header + preamble + body and not the other way round.
const char* const fragment_header = R"glsl(#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
)glsl";

// The part every variant shares: what a ball is, and what the sum of them is.
//
// Each ball contributes (1 - (d/R)^2)^3 inside its radius R and nothing
// outside. Unlike the classic 1/d^2 field that is finite and smooth at the
// centre, so the gradient is zero there and the surface normal derived from it
// has no singularity to explain away; and it is exactly zero beyond R, so a
// ball cannot reach across the screen.
//
// The gradient is analytic. That is what the edge anti-aliasing and the
// lighting both use, and it is also what spares this from needing
// GL_OES_standard_derivatives, which GLES 2.0 does not guarantee: dFdx on a
// field would give a pixel-quantised answer where this gives the exact one.
const char* const fragment_common = R"glsl(
varying vec2 v_uv;
uniform vec4 u_params;
uniform vec4 u_balls[BALLS];

const float threshold = 0.4;

float field(vec2 p, out vec2 grad)
{
    float f = 0.0;
    grad = vec2(0.0);
    for (int i = 0; i < BALLS; ++i) {
        vec2 d = p - u_balls[i].xy;
        float r2 = u_balls[i].z * u_balls[i].z;
        float t = max(1.0 - dot(d, d) / r2, 0.0);
        f += t * t * t;
        grad -= (6.0 * t * t / r2) * d;
    }
    return f;
}

// First-order distance to the surface in world units, positive inside. Only
// meaningful near the surface, which is the only place it is used.
float edge_distance(float f, vec2 g)
{
    return (f - threshold) / max(length(g), 0.001);
}

// One pixel wide, centred on the surface.
float coverage(float d)
{
    return clamp(0.5 + d / u_params.w, 0.0, 1.0);
}

vec3 palette(float t)
{
    return 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));
}
)glsl";

// 1: a lava lamp. Lambert and Blinn lighting on a normal taken from the field
// gradient, a rim light, and a warm halo.
const char* const fragment_lava = R"glsl(
void main()
{
    vec2 p = v_uv * vec2(u_params.y, 1.0);
    float time = u_params.x;
    float pulse = u_params.z;

    vec2 g;
    float f = field(p, g);

    vec3 background = mix(vec3(0.12, 0.02, 0.10), vec3(0.02, 0.03, 0.12),
                          0.5 + 0.5 * v_uv.y);
    background *= 1.0 - 0.3 * dot(v_uv, v_uv);

    vec3 halo_colour = mix(vec3(1.0, 0.35, 0.1), vec3(1.0, 0.1, 0.5),
                           0.5 + 0.5 * sin(time * 0.3));
    float outside = clamp(f / threshold, 0.0, 1.0);
    vec3 colour = background + halo_colour * pow(outside, 3.0) * 0.5;

    // Pretending the field is a height: a normal that tilts away from the
    // blob's centre in proportion to how steeply the field falls.
    vec3 n = normalize(vec3(-g * 0.3, 1.0));
    vec3 light = normalize(vec3(-0.5, 0.6, 0.7));
    float diffuse = max(dot(n, light), 0.0);
    float specular =
        pow(max(dot(n, normalize(light + vec3(0.0, 0.0, 1.0))), 0.0), 64.0);
    float rim = pow(1.0 - n.z, 2.0);

    vec3 base = mix(vec3(1.0, 0.55, 0.1), vec3(0.9, 0.1, 0.35),
                    clamp((f - threshold) * 0.6, 0.0, 1.0));
    vec3 lit = base * (0.3 + 0.8 * diffuse) + specular * 0.45 +
               halo_colour * rim * 0.6;
    lit *= 1.0 + 0.3 * pulse;

    colour = mix(colour, lit, coverage(edge_distance(f, g)));
    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

// 2: chrome. The same normal, steeper, looking up a procedural environment:
// a sky, a horizon glow and two soft lights that drift around the room.
const char* const fragment_chrome = R"glsl(
vec3 environment(vec3 r, float time)
{
    // The room's up is tilted toward the viewer. With it straight up the
    // horizon would pass through the point every flat part of a blob reflects,
    // and each one would show a pinched bow-tie there instead of a surface.
    float height = dot(r, normalize(vec3(0.0, 0.55, 0.85)));
    float up = 0.5 + 0.5 * height;
    vec3 sky = mix(vec3(0.10, 0.05, 0.10), vec3(0.45, 0.65, 0.95),
                   smoothstep(0.2, 0.9, up));
    float horizon = (height + 0.05) * 6.0;
    sky += vec3(1.0, 0.6, 0.3) * exp(-horizon * horizon) * 0.9;

    vec3 key = normalize(vec3(cos(time * 0.6) * 0.8, 0.7, 0.6));
    vec3 fill = normalize(vec3(-sin(time * 0.4) * 0.9, -0.3, 0.7));
    sky += vec3(1.0, 0.95, 0.9) * pow(max(dot(r, key), 0.0), 24.0) * 1.6;
    sky += palette(time * 0.07) * pow(max(dot(r, fill), 0.0), 16.0) * 1.2;
    return sky;
}

void main()
{
    vec2 p = v_uv * vec2(u_params.y, 1.0);
    float time = u_params.x;
    float pulse = u_params.z;

    vec2 g;
    float f = field(p, g);

    vec3 background = mix(vec3(0.02, 0.03, 0.07), vec3(0.06, 0.09, 0.16),
                          0.5 + 0.5 * v_uv.y);
    background *= 1.0 - 0.35 * dot(v_uv, v_uv);

    float outside = clamp(f / threshold, 0.0, 1.0);
    vec3 colour =
        background + vec3(0.2, 0.5, 0.9) * pow(outside, 4.0) * 0.35;

    vec3 n = normalize(vec3(-g * 0.55, 1.0));
    vec3 reflected = reflect(vec3(0.0, 0.0, -1.0), n);
    float fresnel = pow(1.0 - n.z, 3.0);
    vec3 metal = environment(reflected, time) * 0.85 + fresnel * 0.5;
    metal *= 1.0 + 0.25 * pulse;

    colour = mix(colour, metal, coverage(edge_distance(f, g)));
    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

// 3: neon. No lighting: the field itself is the picture, banded and run through
// a cycling palette, with a bright line on the surface and a halo that bleeds
// well outside it.
const char* const fragment_neon = R"glsl(
void main()
{
    vec2 p = v_uv * vec2(u_params.y, 1.0);
    float time = u_params.x;
    float pulse = u_params.z;

    vec2 g;
    float f = field(p, g);
    float d = edge_distance(f, g);

    float outside = clamp(f / threshold, 0.0, 1.0);
    vec3 halo = palette(time * 0.1 + 0.5) * pow(outside, 4.0) * (0.8 + 0.4 * pulse);
    vec3 colour = vec3(0.01, 0.01, 0.03) + halo;

    float bands = 0.5 + 0.5 * sin(f * 10.0 - time * 2.0);
    vec3 fill = palette(f * 0.8 + time * 0.1) * (0.12 + 0.55 * bands);
    colour = mix(colour, fill, coverage(d));

    float line = 1.0 - smoothstep(0.0, 2.5 * u_params.w, abs(d));
    colour += line * mix(vec3(1.0), palette(time * 0.1), 0.5) * (1.0 + 0.5 * pulse);

    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

const std::array<const char*, variant_count> names = {"lava", "chrome", "neon"};

const std::array<const char*, variant_count> bodies = {
    fragment_lava, fragment_chrome, fragment_neon};

std::string assemble(int variant)
{
    std::string source = fragment_header;
    source += "#define BALLS " + std::to_string(ball_count) + "\n";
    source += fragment_common;
    source += bodies[static_cast<std::size_t>(variant)];
    return source;
}

} // namespace

const char* variant_name(int variant)
{
    if (variant < 0 || variant >= variant_count) {
        return "?";
    }
    return names[static_cast<std::size_t>(variant)];
}

const std::string& vertex_source()
{
    static const std::string source = vertex_text;
    return source;
}

const std::string& fragment_source(int variant)
{
    static const std::array<std::string, variant_count> sources = {
        assemble(0), assemble(1), assemble(2)};
    if (variant < 0 || variant >= variant_count) {
        variant = 0;
    }
    return sources[static_cast<std::size_t>(variant)];
}

} // namespace metaballs
