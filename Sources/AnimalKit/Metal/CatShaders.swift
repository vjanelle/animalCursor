// Compile once when the overlay starts. Keeping the source in the executable
// also works for SwiftPM builds without the optional Xcode Metal toolchain.
enum CatShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct Vertex {
    float4 rest;    // xyz in bind space, w is the surface
    float4 joints;  // bone indices, second bone weight, padding
};

struct Frame {
    uint4 style;    // fur, stripes, breed/coat flags, diagnostic link count
    float4 face;    // eye openness, effect origin, animation phase
    float4 motion;  // jump, sleep, dizzy, roll
    float4 layout;  // points per pixel, width, height, tilt angle
};

struct Skin {
    float4 position [[position]];
    float3 rest;
    float depth;
    uint surface [[flat]];
};

vertex Skin skin(uint i [[vertex_id]], const device Vertex *mesh [[buffer(0)]],
                 constant float4x4 *bones [[buffer(1)]]) {
    Vertex v = mesh[i];
    float4 p = float4(v.rest.xyz, 1);
    float3 a = (bones[uint(v.joints.x)] * p).xyz;
    float3 b = (bones[uint(v.joints.y)] * p).xyz;
    float3 world = mix(a, b, v.joints.z);
    constexpr float tilt = 0.52f;
    float level = sqrt(1.0f - tilt * tilt);
    float y = world.y * level + world.z * tilt;
    float depth = world.z * level - world.y * tilt;
    return {float4(world.x / 56, -y / 56, 0.5f - depth / 160, 1),
            v.rest.xyz, depth, uint(v.rest.w)};
}

float3 rgb(uint n) {
    return float3((n >> 16) & 255, (n >> 8) & 255, n & 255) / 255.0f;
}
float sq(float x) { return x * x; }

// Surface indices follow CatMesh.Surface. Keep colors in sync with Markings.fiona.
uint fiona(Skin in, float openness) {
    constexpr uint tanFur = 0xE4A568, sable = 0x986044, dark = 0x2B1C2F;
    float3 rest = in.rest;
    float3 p = rest - float3(0,-9,11);
    float x = abs(p.x), y = p.y, z = p.z;
    switch (in.surface) {
        case 0: // body
            if (rest.y > 18.6f || (rest.z > 9 && x < 6.5f)) return 0xFFF3DA;
            if (rest.z < -20) return rest.y < 7 ? 0xCE864A : tanFur;
            if (rest.y < 0.5f && rest.z < 2) return 0xDC985C;
            return tanFur;
        case 4: { // collar
            float h = (rest.y - 2) - 0.38f * (rest.z - 6);
            float phase = atan2(rest.x, rest.z - 6) * 7;
            if (abs(cos(phase) - cos(h * 1.9f)) < 0.7f && abs(h) < 1.7f) return 0x97BDD5;
            return 0x203958;
        }
        case 5: // tag
            if (rest.y < 8.2f) return 0xFFE6AC;
            if (rest.y < 10.9f && (abs(rest.x + 0.6f) < 0.37f ||
                (rest.x > -0.6f && rest.x < 1 && (rest.y < 8.9f || abs(rest.y - 9.6f) < 0.29f)))) return 0x704127;
            return rest.y < 10.6f ? 0xFFDC83 : 0xC18239;
        case 2: { // ear
            float dx = x - 8, dy = y + 4;
            float t = (10.5f * dx - 21.7f * dy) / 581.14f;
            float w = (dx - 10.5f * t) / 6.1f;
            float front = z + 1 + 0.6f * t - 2.4f * w * w + 1.6f * w;
            if (front > 0 && w * w + sq((t - 0.51f) / 0.4f) < 0.59f)
                return t < 0.4f ? 0xB56759 : 0xEDAB93;
            if (t > 0.46f || front > 0) return 0x684034;
            return sable;
        }
        case 3: // nose
            if (z > 20 && sq((p.x + 1.15f) / 1.36f) + sq((y - 3.25f) / 0.52f) < 1) return 0x726878;
            return 0x251E29;
    }
    if (z < 0) return tanFur;
    float u = x - 7.2f, v = y + 1.15f;
    if (openness < 0.19f) {
        if (abs(v - 0.8f + u * u * 0.123f) < 0.68f && abs(u) < 3.3f) return dark;
    } else {
        float radius = sq(u) / 12.6f + sq(v) / (14.4f * sq(openness));
        if (radius < 1) {
            float glint = p.x > 0 ? u + 1.05f : u - 1.05f;
            if (sq(glint) + sq(v + 1.3f * openness) < 1.28f * openness) return 0xFFFDF6;
            if (radius > 0.7f) return 0x3A2727;
            if (v > 0.5f && radius > 0.28f) return 0x995A37;
            return 0x24182A;
        }
    }
    if (z > 13) {
        if (abs(y - 8.1f + 0.075f * x * x) < 0.45f || (x < 0.42f && y < 8.1f && y > 5)) return dark;
        if (sq(x - 4.1f) + sq(y - 5) < 0.24f || sq(x - 3.15f) + sq(y - 6.3f) < 0.24f) return sable;
    }
    if (y < -3 && x < 0.35f + 0.4f * (-y - 3) && y > -11.7f + x * x * 0.25f) return sable;
    if (y > -3 && y < 5 && x < 0.42f + 0.54f * (y + 3)) return 0x77655F;
    if (z > 11 && y > 1 && y < 8.5f) return 0xD7C9BB;
    if (sq(u) / 22 + sq(v) / 28 < 1 || y > 0.05f * x * x - 2) return 0xFCE5C5;
    return tanFur;
}

// The same bind-space markings as the software renderer and preview icons.
uint pigment(Skin in, constant Frame &frame) {
    if (frame.style.z & 4) return fiona(in, frame.face.x);
    float3 p = in.rest;
    uint fur = frame.style.x, stripe = frame.style.y;
    bool fold = frame.style.z & 1, tuxedo = frame.style.z & 2;
    constexpr uint cream = 0xFFF3DA, dark = 0x2B1C2F;
    if (in.surface == 0) {
        if (p.y > 18.6f || p.z < -45) return cream;
        if (p.z < -19) return fmod(-p.z - 14, 9.0f) < 2.6f ? stripe : fur;
        if (p.z > 8 && abs(p.x) < 7.2f && p.y < 14) return cream;
        if (p.y < 6 && abs(p.z + 5 - 0.12f * p.y) < 2 - 0.14f * p.y) return stripe;
        return fur;
    }
    p -= float3(0,-9,11);
    float x = abs(p.x), y = p.y, z = p.z;
    if (in.surface == 2) {
        if (fold) return (y > -9.5f && z > 4) ? stripe : fur;
        float dx = abs(x - 14.2f + 0.28f * (y + 21));
        return z > -1 && dx < (y + 20.8f) * 0.41f && y < -10.7f ? 0xF49093 : fur;
    }
    if (z < 0) {
        if (y < 6 - x * 0.37f && (x < 1.7f || abs(x - 7 + 0.16f * y) < 1.5f)) return stripe;
        return fur;
    }
    float u = x - (fold ? 7.65f : 7.15f), v = y + 0.45f;
    float openness = frame.face.x;
    if (abs(u) < 3.55f) {
        if (openness < 0.19f) {
            if (abs(v - 0.8f + sq(u) * 0.123f) < 0.65f && abs(u) < 3) return dark;
        } else {
            float radius = sq(u) / 10.4f + sq(v) / (13.1f * sq(openness));
            if (radius < 1) {
                float glint = p.x > 0 ? u + 0.96f : u - 0.96f;
                if (sq(glint) + sq(v + 1.27f * openness) < 1.12f * openness) return 0xFFFDF6;
                if (radius > 0.67f && tuxedo) return 0xFFD889;
                if (v > 1.8f && radius < 0.73f) return 0x93594A;
                return 0x24182A;
            }
        }
    }
    if (x < 1.85f - (y - 2.55f) * 0.67f && y >= 2.55f && y < 4.45f) return 0x6B3541;
    if (x < 3.5f && abs(y - 4.26f - 1.18f * sin(x * 0.91f)) < 0.49f) return dark;
    if (sq((x - 10.6f) / 2.5f) + sq((y - 3.65f) / 1.18f) < 1) return 0xFF938D;
    if (sq((x - 3.6f) / 5.1f) + sq((y - 6.3f) / 4.35f) < 1 ||
        sq(x) / 134 + sq((y - 11.6f) / 6.4f) < 1) return cream;
    if (tuxedo) {
        if (y >= -2 && x < 0.68f * sqrt(y + 2) + 0.075f * (y + 2)) return cream;
    } else {
        if (y < -6 && x < (-y - 6) * 0.22f + 0.55f) return stripe;
        if (y < -7.5f && abs(x - 4.1f + (y + 8) * 0.16f) < (-y - 7.5f) * 0.23f + 0.4f) return stripe;
        if (x > 13 && (abs(y - 1) < 0.65f || abs(y + 2.6f) < 0.7f)) return stripe;
    }
    return fur;
}

fragment half4 coat(Skin in [[stage_in]], constant Frame &frame [[buffer(0)]]) {
    // Alpha holds biased view-space depth. Zero is reserved for empty samples.
    return half4(half3(rgb(pigment(in, frame))), half(80 + in.depth));
}

vertex float4 screen(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
}

constant int2 rim[] = { {4,0}, {3,3}, {0,4}, {-3,3}, {-4,0}, {-3,-3}, {0,-4}, {3,-3},
                         {7,0}, {6,3}, {5,5}, {3,6}, {0,7}, {-3,6}, {-5,5}, {-6,3},
                         {-7,0}, {-6,-3}, {-5,-5}, {-3,-6}, {0,-7}, {3,-6}, {5,-5}, {6,-3} };

fragment half4 ink(float4 pixel [[position]], texture2d<half, access::read> field [[texture(0)]]) {
    uint2 p = uint2(pixel.xy);
    if (any(p < 7u) || any(p >= field.get_width() - 7u)) return 0;
    half4 c = field.read(p);
    if (c.a == 0) {
        for (uint i = 0; i < 24; ++i) {
            if (field.read(uint2(int2(p) + rim[i])).a > 0)
                return half4(half3(rgb(i < 8 ? 0x332334 : 0xFFF3DA)), 1);
        }
        return 0;
    }
    float left = field.read(p - uint2(3,0)).a, right = field.read(p + uint2(3,0)).a;
    float up = field.read(p - uint2(0,3)).a, down = field.read(p + uint2(0,3)).a;
    if (max(max(left, right), max(up, down)) > c.a + 6.5f) return half4(half3(rgb(0x332334)), 1);
    float dx = left * right > 0 ? right - left : 0;
    float dy = up * down > 0 ? down - up : 0;
    float light = (1.4f + 0.34f * dx + 0.68f * dy) * rsqrt(4 + dx*dx + dy*dy);
    return half4(c.rgb * half(0.87f + 0.18f * light), 1);
}

struct Link { float4 a, b; };

float lineDistance(float2 p, float2 a, float2 b) {
    float2 d = b - a;
    return length(p - a - d * saturate(dot(p - a, d) / max(0.0001f, dot(d,d))));
}

float4 stroke(float4 base, float d, float outer, float inner, float aa, float3 color, float opacity) {
    float coverage = (1 - smoothstep(outer - aa, outer + aa, d)) * opacity;
    float3 paint = mix(color, rgb(0x332334), smoothstep(inner - aa, inner + aa, d));
    return mix(base, float4(paint,1), coverage);
}

fragment float4 composite(float4 pixel [[position]], texture2d<half> image [[texture(0)]],
                          constant Frame &frame [[buffer(0)]], constant Link *links [[buffer(1)]]) {
    float aa = frame.layout.x * 0.55f;
    float2 p = (pixel.xy - frame.layout.yz * 0.5f) * frame.layout.x;
    float shadow = length((p - float2(0,20)) / float2(21 - 6 * frame.motion.x, 4.2f));
    float alpha = 0.15f * (1 - smoothstep(1 - aa/5, 1 + aa/5, shadow));
    float4 result = float4(rgb(0x332334) * alpha, alpha);
    float tuck = abs(sin(frame.motion.w * 0.5f));
    float c = cos(frame.layout.w), s = sin(frame.layout.w);
    p.y += 6 * tuck;
    p = float2(p.x*c + p.y*s, p.y*c - p.x*s) / (1 - float2(0.1f,0.19f) * tuck);
    if (all(abs(p) < 56)) {
        constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = p / 112 + 0.5f;
        float2 d = float2(0.25f,0.25f) * frame.layout.x / 112;
        float4 sample = float4(image.sample(linearSampler, uv + d) + image.sample(linearSampler, uv - d)
                      + image.sample(linearSampler, uv + float2(d.x,-d.y))
                      + image.sample(linearSampler, uv + float2(-d.x,d.y))) * 0.25f;
        result = sample + result * (1 - sample.a);
    }
    float2 relative = p - frame.face.yz;
    float t = frame.face.w;
    if (frame.motion.y > 0.25f) {
        for (int i = 0; i < 2; ++i) {
            float2 q = relative - float2(13 + 7*i, -20 - 9*i + sin(2*t+i)*1.6f);
            float dist = min(lineDistance(q, float2(0,0), float2(5,0)),
                         min(lineDistance(q, float2(5,0), float2(0,5)),
                             lineDistance(q, float2(0,5), float2(5,5))));
            result = stroke(result, dist, 1.75f, 0.775f, aa, rgb(0xFFF3D8), frame.motion.y);
        }
    }
    if (frame.motion.z > 0) {
        for (int i = 0; i < 3; ++i) {
            float a = t * 6 + i * 2.0943951f;
            float2 q = relative - float2(cos(a) * 17, -21 + sin(a) * 4);
            float dist = min(lineDistance(q, float2(0,-3),float2(0,3)),
                             lineDistance(q, float2(-2.1f,0),float2(2.1f,0)));
            result = stroke(result, dist, 1.6f, 0.9f, aa, rgb(0xFFDC57), frame.motion.z);
        }
    }
    if (frame.style.w > 0 && all(abs(p) < 56)) {
        float nearest = -100;
        float4 base = result;
        for (uint i = 0; i < frame.style.w; ++i) {
            Link l = links[i];
            float2 span = l.b.xy - l.a.xy;
            float u = saturate(dot(p - l.a.xy, span) / max(0.001f, dot(span, span)));
            float dist = length(p - mix(l.a.xy, l.b.xy, u));
            float z = mix(l.a.z, l.b.z, u);
            float joint = min(length(p - l.a.xy), length(p - l.b.xy));
            float r = min(dist, joint - 0.65f);
            if (r < 1.4f + aa && z >= nearest) {
                result = stroke(base, r, 1.4f, 0.65f, aa, rgb(uint(l.a.w)), 1);
                nearest = z;
            }
        }
    }
    return result;
}
"""#
}
