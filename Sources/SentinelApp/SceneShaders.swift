/// The Hi-Res display's shaders, compiled when it is first shown.
let sceneShaders = """
#include <metal_stdlib>
using namespace metal;

struct Frame {
    float4x4 view, nearLight, farLight;
    float4 eye, sun, sunColour;     // the sun's strength in sunColour.w
    float4 top, low;                // stars in top.w, how far the horizon drops in low.w
    float4 right, up, ahead;        // a point on the screen as a direction
    float4 aim;                     // tile x, z, and 1 clear or 2 blocked; which clouds
    float4 settings;                // haze, whether there is land, reach of the finest shadows,
                                    // how bright the shadows are
};
struct Placing { float4 place, turn; };   // position and scale; sin, cos, fade, locked

struct LandVertex { float3 position, normal, colour; float open, kind; };
struct FigureVertex { packed_float3 position; packed_char4 normal; uchar material, tint, open, spare; };

// ---- Noise

static float hash(float3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}
static float noise(float3 p) {
    float3 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6 - 15) + 10);
    return mix(mix(mix(hash(i), hash(i + float3(1, 0, 0)), f.x), mix(hash(i + float3(0, 1, 0)), hash(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(hash(i + float3(0, 0, 1)), hash(i + float3(1, 0, 1)), f.x), mix(hash(i + float3(0, 1, 1)), hash(i + float3(1, 1, 1)), f.x), f.y), f.z);
}
static float clouding(float3 p, int octaves) {
    float sum = 0, size = 0.5, total = 0;
    for (int i = 0; i < octaves; i++) { sum += noise(p) * size; total += size; size *= 0.5; p = p * 2.03 + 17.1; }
    return sum / total;
}

// ---- Sky

static float3 skyColour(constant Frame &f, float height) {
    float3 low = f.low.rgb, top = f.top.rgb, mid = 0.45 * low + 0.55 * top;
    return height < 0.13 ? mix(low, mid, saturate(height / 0.13)) : mix(mid, top, saturate((height - 0.13) / 0.29));
}

// Khronos PBR Neutral, which keeps the colours' own hues.
static float3 toned(float3 c) {
    float x = min(c.r, min(c.g, c.b));
    c -= x < 0.08 ? x - 6.25 * x * x : 0.04;
    float peak = max(c.r, max(c.g, c.b));
    const float start = 0.76, d = 0.24;
    if (peak < start) return c;
    float now = 1 - d * d / (peak + d - start);
    c *= now / peak;
    return mix(c, float3(now), 1 - 1 / (0.15 * (peak - now) + 1));
}

struct SkyOut { float4 position [[position]]; float2 at; };
vertex SkyOut skyVertex(uint i [[vertex_id]]) {
    float2 p = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return { float4(p, 1, 1), p };
}
fragment float4 skyFragment(SkyOut in [[stage_in]], constant Frame &f [[buffer(1)]]) {
    if (f.settings.y == 0) {
        // The lab: a dark room with a pool of light.
        float r = length(in.at * float2(0.8, 1));
        return float4(toned(mix(float3(0.030, 0.042, 0.075), float3(0.004, 0.005, 0.010), saturate(r))), 1);
    }
    float3 d = normalize(f.ahead.xyz + in.at.x * f.right.xyz + in.at.y * f.up.xyz);
    float height = d.y + f.low.w;
    float3 c = skyColour(f, height);
    if (f.top.w > 0) {
        float3 p = d * 210, cell = floor(p);
        float h = hash(cell + 3.7);
        float3 away = fract(p) - 0.5 - (float3(hash(cell + 1.3), hash(cell + 5.9), hash(cell + 9.1)) - 0.5) * 0.6;
        c += f.top.w * step(0.9915, h) * smoothstep(0.17, 0.02, length(away)) * smoothstep(0.06, 0.35, height) * float3(0.85, 0.9, 1);
    }
    float toward = saturate(dot(d, f.sun.xyz));
    c += f.sunColour.rgb * (0.30 * pow(toward, 24) + 0.12 * pow(toward, 5));
    float cloud = clouding(float3(d.x * 1.6, height * 11, d.z * 1.6) * 2.4 + 4.0 + float3(f.aim.w, 0, f.aim.w * 0.7), 6);
    cloud = smoothstep(0.52, 0.80, cloud) * 0.75;
    c = mix(c, min(float3(1), 0.55 * f.low.rgb + 0.45 * f.sunColour.rgb * mix(0.35, 1.0, saturate(dot(f.low.rgb, float3(0.5)) * 1.4))) * (1 + 0.8 * pow(toward, 8)), cloud);
    return float4(toned(c), 1);
}

// ---- Light

constexpr sampler shadowed(coord::normalized, address::clamp_to_edge, filter::linear, compare_func::less_equal);

static float lit(depth2d<float> map, float3 p, float soft) {
    float sum = 0;
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++)
            sum += map.sample_compare(shadowed, p.xy + float2(x, y) * soft, p.z, level(0));
    return sum / 25;
}
static float sunlight(constant Frame &f, depth2d<float> nearMap, depth2d<float> farMap, float3 p, float3 n) {
    float facing = dot(n, f.sun.xyz);
    if (facing <= 0) return 0;
    float lean = 1 + 2 * (1 - facing);
    if (f.settings.z > 0) {
        float4 q = f.nearLight * float4(p + n * 0.006 * lean, 1);
        float2 edge = abs(q.xy);
        float inside = max(edge.x, edge.y);
        if (inside < 0.97) {
            float fine = lit(nearMap, float3(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5, q.z), 1.4 / 3072.0);
            if (inside < 0.88 || f.settings.y == 0) return fine;
            float4 r = f.farLight * float4(p + n * 0.02 * lean, 1);
            return mix(fine, lit(farMap, float3(r.x * 0.5 + 0.5, 0.5 - r.y * 0.5, r.z), 0.9 / 4096.0), (inside - 0.88) / 0.09);
        }
    }
    if (f.settings.y == 0) return 1;
    float4 r = f.farLight * float4(p + n * 0.02 * lean, 1);
    return lit(farMap, float3(r.x * 0.5 + 0.5, 0.5 - r.y * 0.5, r.z), 0.9 / 4096.0);
}

/// The surface's colour in the sun and under the sky, faded by distance.
static float3 shaded(constant Frame &f, float3 p, float3 n, float3 colour, float rough, float metal, float open, float sun, float fill) {
    float3 v = normalize(f.eye.xyz - p), l = f.sun.xyz, h = normalize(v + l);
    float nl = saturate(dot(n, l)), nv = saturate(dot(n, v)) + 1e-3, nh = saturate(dot(n, h)), vh = saturate(dot(v, h));
    float3 flat0 = mix(float3(0.04), colour, metal), matt = colour * (1 - metal);

    float a = rough * rough, a2 = a * a, d = nh * nh * (a2 - 1) + 1;
    float spread = a2 / (M_PI_F * d * d);
    float masks = 0.5 / max(nl * sqrt(nv * nv * (1 - a2) + a2) + nv * sqrt(nl * nl * (1 - a2) + a2), 1e-4);
    float3 shine = (flat0 + (1 - flat0) * pow(1 - vh, 5)) * spread * masks;
    float3 c = (matt / M_PI_F + shine) * f.sunColour.rgb * f.sunColour.w * nl * sun;

    // The sky: mostly overhead for what faces up, mostly horizon and ground for what does not.
    float up = pow(n.y * 0.5 + 0.5, 1.5);
    float3 around = mix(f.low.rgb, 0.12 * f.low.rgb + 0.88 * f.top.rgb, up);
    float3 r = reflect(-v, n);
    float3 mirrored = mix(skyColour(f, r.y), around, rough * rough) * (r.y < 0 ? mix(1.0, 0.45, saturate(-r.y * 3)) : 1.0);
    float3 edge = flat0 + (max(float3(1 - rough), flat0) - flat0) * pow(1 - nv, 5);
    float shade = 0.25 + 0.75 * open;
    // A little light of no colour too, so that every colour shows in the shade.
    c += (matt * (around + dot(around, float3(0.21, 0.72, 0.07)) * 0.6) * fill + mirrored * edge) * shade;

    if (f.settings.y == 0) return c;
    return mix(f.low.rgb, c, exp(-distance(f.eye.xyz, p) * f.settings.x));
}

// ---- Land

struct LandOut { float4 position [[position]]; float3 p, colour; float3 n [[flat]]; float open; float kind [[flat]]; };
vertex LandOut landVertex(uint i [[vertex_id]], device const LandVertex *v [[buffer(0)]], constant Frame &f [[buffer(1)]]) {
    LandOut o;
    o.p = v[i].position; o.n = v[i].normal; o.colour = v[i].colour; o.open = v[i].open; o.kind = v[i].kind;
    o.position = f.view * float4(o.p, 1);
    return o;
}
fragment float4 landFragment(LandOut in [[stage_in]], constant Frame &f [[buffer(1)]],
                             depth2d<float> nearMap [[texture(0)]], depth2d<float> farMap [[texture(1)]]) {
    float3 c = in.colour;
    float grain = clouding(in.p * 2.2, 5);
    c *= mix(0.78, 1.18, saturate((grain - 0.3) / 0.4));
    float3 glow = 0;
    if (in.kind > 0) {
        // A dark joint along every line of the grid, kept from sparkling far away.
        float2 w = fwidth(in.p.xz), to = abs(fract(in.p.xz + 0.5) - 0.5);
        float2 line = smoothstep(0.010 - w, 0.028 + w, to);
        c *= mix(0.24, 1.0, mix(min(line.x, line.y), 0.9, saturate(max(w.x, w.y) * 3)));
        if (f.aim.z > 0 && all(floor(in.p.xz) == f.aim.xy)) {
            float e = min(to.x, to.y), ww = max(w.x, w.y);
            float band = smoothstep(0.085 + ww, 0.075, e) * smoothstep(0.018, 0.028 + ww, e);
            float3 hue = f.aim.z == 1 ? float3(1.0, 0.86, 0.35) : float3(1.0, 0.10, 0.06);
            glow = hue * (0.95 * band + 0.10);
            c *= 1 - 0.8 * band;
        }
    } else {
        c = mix(f.low.rgb * 0.30, c, smoothstep(0.0, 4.5, in.p.y));
    }
    float3 n = normalize(in.n);
    float s = sunlight(f, nearMap, farMap, in.p, n);
    return float4(toned(shaded(f, in.p, n, c, 0.88, 0, in.open, s, f.settings.w) + glow), 1);
}

// ---- Figures

struct FigureOut { float4 position [[position]]; float3 p, n, own; float tint, open; uint material [[flat]]; };
static float3 placed(float3 q, constant Placing &w) { return float3(q.x * w.turn.y + q.z * w.turn.x, q.y, q.z * w.turn.y - q.x * w.turn.x); }

vertex FigureOut figureVertex(uint i [[vertex_id]], device const FigureVertex *v [[buffer(0)]],
                              constant Frame &f [[buffer(1)]], constant Placing &w [[buffer(3)]]) {
    FigureOut o;
    o.own = float3(v[i].position);
    o.p = placed(o.own, w) * w.place.w + w.place.xyz;
    o.n = placed(float3(char3(v[i].normal[0], v[i].normal[1], v[i].normal[2])) / 127, w);
    o.tint = v[i].tint / 160.0; o.open = v[i].open / 255.0; o.material = v[i].material;
    o.position = f.view * float4(o.p, 1);
    return o;
}
/// Things appear out of a drift of sparks, from the feet up.
static float gone(float3 own, float fade) { return fade <= 0 ? 1 : hash(floor(own * 46)) * 0.6 + 0.4 * (1 - saturate(own.y)) - fade; }

fragment float4 figureFragment(FigureOut in [[stage_in]], bool front [[front_facing]], constant Frame &f [[buffer(1)]],
                               device const float4 *materials [[buffer(2)]], constant Placing &w [[buffer(3)]],
                               depth2d<float> nearMap [[texture(0)]], depth2d<float> farMap [[texture(1)]]) {
    float left = gone(in.own, w.turn.z);
    if (left < 0) discard_fragment();
    float4 one = materials[in.material * 2], two = materials[in.material * 2 + 1];
    float3 spark = w.turn.z > 0 ? float3(0.55, 0.85, 1.0) * smoothstep(0.16, 0.0, left) * 1.6 : float3(0);
    if (two.y > 0) return float4(toned(one.rgb * two.y * (w.turn.w > 0 ? 2.2 : 1.0) + spark), 1);
    float3 n = normalize(in.n), v = normalize(f.eye.xyz - in.p);
    if (dot(n, v) < -0.15) n = -n;
    float s = sunlight(f, nearMap, farMap, in.p, n);
    return float4(toned(shaded(f, in.p, n, one.rgb * in.tint, max(one.w, 0.12), two.x, in.open, s, min(f.settings.w, 1.0 + 0.3 * (f.settings.w - 1.0))) + spark), 1);
}

// ---- Shadows

vertex float4 landShadow(uint i [[vertex_id]], device const LandVertex *v [[buffer(0)]], constant float4x4 &m [[buffer(1)]]) {
    return m * float4(v[i].position, 1);
}
struct ShadowOut { float4 position [[position]]; float3 own; };
vertex ShadowOut figureShadow(uint i [[vertex_id]], device const FigureVertex *v [[buffer(0)]],
                              constant float4x4 &m [[buffer(1)]], constant Placing &w [[buffer(3)]]) {
    float3 own = float3(v[i].position);
    return { m * float4(placed(own, w) * w.place.w + w.place.xyz, 1), own };
}
fragment void fadingShadow(ShadowOut in [[stage_in]], constant Placing &w [[buffer(3)]]) {
    if (gone(in.own, w.turn.z) < 0) discard_fragment();
}
"""
