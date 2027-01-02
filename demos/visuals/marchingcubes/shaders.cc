#include "shaders.hpp"

#include <array>

namespace marchingcubes
{

namespace
{

const char* const vertex_text = R"glsl(#version 100
attribute vec3 a_position;
attribute vec3 a_normal;
uniform mat4 u_mvp;
varying vec3 v_position;
varying vec3 v_normal;
void main()
{
    v_position = a_position;
    v_normal = a_normal;
    gl_Position = u_mvp * vec4(a_position, 1.0);
}
)glsl";

// `#version 100` has to be the first thing in the source, which is why each
// variant is assembled as header + common + body.
const char* const fragment_header = R"glsl(#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
)glsl";

const char* const fragment_common = R"glsl(
varying vec3 v_position;
varying vec3 v_normal;
uniform vec4 u_eye;
uniform vec4 u_params;
)glsl";

// Molten rock: the surface is cool and dark red, with bands of heat drifting up
// through it, lit by a wrapped Lambert term so the shadowed side still reads,
// a hot specular, and a rim that glows harder on the music's pulse.
const char* const lava_body = R"glsl(
void main()
{
    vec3 n = normalize(v_normal);
    vec3 v = normalize(u_eye.xyz - v_position);
    float t = u_params.x;
    float pulse = u_params.y;

    vec3 light = normalize(vec3(0.6, 0.8, 0.3));
    float lambert = max(dot(n, light), 0.0);
    float wrapped = 0.5 + 0.5 * dot(n, light);

    float heat = 0.5 + 0.5 * sin(v_position.y * 4.0 - t * 0.8
        + 2.0 * sin(v_position.x * 2.3 + t * 0.4)
        + 1.5 * sin(v_position.z * 2.9 - t * 0.3));
    heat *= heat;

    vec3 cool = vec3(0.30, 0.02, 0.01);
    vec3 hot = vec3(1.00, 0.55, 0.08);
    vec3 base = mix(cool, hot, heat);

    vec3 colour = base * (0.15 + 0.35 * wrapped * wrapped + 0.6 * lambert);
    colour += hot * heat * 0.35;

    vec3 h = normalize(light + v);
    colour += vec3(1.0, 0.8, 0.5) * pow(max(dot(n, h), 0.0), 40.0) * 0.5;

    float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0);
    colour += vec3(1.0, 0.30, 0.04) * rim * (0.7 + 0.8 * pulse);

    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

// Polished metal reflecting a procedural world: a sky that warms towards a
// horizon, a checkered floor, and a sun that circles slowly.
const char* const chrome_body = R"glsl(
vec3 environment(vec3 d, vec3 sun)
{
    vec3 horizon = vec3(0.90, 0.68, 0.46);
    vec3 zenith = vec3(0.10, 0.24, 0.56);

    vec3 colour;
    if (d.y >= 0.0) {
        colour = mix(horizon, zenith, clamp(d.y * 1.6, 0.0, 1.0));
    } else {
        vec2 plane = d.xz / (0.15 - d.y) * 2.0;
        float check = mod(floor(plane.x) + floor(plane.y), 2.0);
        // The squares shrink to nothing at the horizon, where a hard edge
        // would only shimmer, so their contrast fades out there.
        check = mix(0.5, check, smoothstep(0.03, 0.35, -d.y));
        vec3 floor_colour = mix(vec3(0.07, 0.06, 0.09), vec3(0.32, 0.27, 0.30),
                                check);
        colour = mix(horizon * 0.6, floor_colour, clamp(-d.y * 4.0, 0.0, 1.0));
    }
    colour += vec3(1.0, 0.92, 0.75) * pow(max(dot(d, sun), 0.0), 80.0) * 2.0;
    return colour;
}

void main()
{
    vec3 n = normalize(v_normal);
    vec3 v = normalize(u_eye.xyz - v_position);
    float t = u_params.x;
    float pulse = u_params.y;

    vec3 sun = normalize(vec3(cos(t * 0.3), 0.45, sin(t * 0.3)));
    vec3 r = reflect(-v, n);

    float fresnel = 0.35 + 0.65 * pow(1.0 - max(dot(n, v), 0.0), 4.0);
    vec3 colour = environment(r, sun) * vec3(0.92, 0.96, 1.0) * fresnel;
    colour += vec3(0.05, 0.08, 0.14) * (1.0 - fresnel);
    colour *= 1.0 + 0.25 * pulse;

    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

// No lighting model at all: the view angle picks a colour from a cycling
// palette, thin contour lines climb the surface, and distance fades into the
// background. The fog colour is background(2) and has to stay equal to it.
const char* const neon_body = R"glsl(
void main()
{
    vec3 n = normalize(v_normal);
    vec3 to_eye = u_eye.xyz - v_position;
    vec3 v = normalize(to_eye);
    float t = u_params.x;
    float pulse = u_params.y;

    float edge = 1.0 - max(dot(n, v), 0.0);

    vec3 phase = vec3(0.0, 0.33, 0.67)
        + edge * 0.8 + v_position.y * 0.25 + t * 0.08 + pulse * 0.1;
    vec3 palette = 0.5 + 0.5 * cos(6.28318 * phase);

    float line = smoothstep(0.42, 0.5,
        abs(fract(v_position.y * 5.0 - t * 0.2) - 0.5));

    vec3 colour = palette * (0.10 + 1.5 * edge * edge);
    colour += palette * line * 0.45;
    colour += vec3(1.0) * pow(edge, 5.0) * (0.5 + 0.5 * pulse);

    float fog = smoothstep(3.4, 6.2, length(to_eye));
    colour = mix(colour, vec3(0.02, 0.00, 0.06), fog);

    gl_FragColor = vec4(colour, 1.0);
}
)glsl";

struct Variant {
    const char* name;
    glm::vec3 background;
    const char* body;
};

const std::array<Variant, variant_count> variants = {{
    {"lava", glm::vec3(0.05f, 0.01f, 0.02f), lava_body},
    {"chrome", glm::vec3(0.04f, 0.06f, 0.11f), chrome_body},
    {"neon", glm::vec3(0.02f, 0.00f, 0.06f), neon_body},
}};

std::array<std::string, variant_count> assemble()
{
    std::array<std::string, variant_count> sources;
    for (std::size_t i = 0; i < variants.size(); ++i) {
        sources[i] =
            std::string(fragment_header) + fragment_common + variants[i].body;
    }
    return sources;
}

} // namespace

const char* variant_name(int variant)
{
    return variants.at(static_cast<std::size_t>(variant)).name;
}

glm::vec3 background(int variant)
{
    return variants.at(static_cast<std::size_t>(variant)).background;
}

const std::string& vertex_source()
{
    static const std::string source = vertex_text;
    return source;
}

const std::string& fragment_source(int variant)
{
    static const std::array<std::string, variant_count> sources = assemble();
    return sources.at(static_cast<std::size_t>(variant));
}

} // namespace marchingcubes
