// The shaders of the Hi-Res 3D display, which are those in Sources/SentinelApp/SceneShaders.swift put into WebGL's language, under the
// same names. A change there must be made here too. BBCGameKit's Web/painted/metal.js says how they are given their numbers.

export const common = `
#define saturate(x) clamp(x, 0., 1.)
const float PI = 3.14159265;
// Metal's smoothstep, whose edges may be either way round.
float ramp(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3. - 2. * t); }
// Metal counts depth from 0 to 1, and WebGL from -1.
vec4 placed(vec4 p) { return vec4(p.xy, 2. * p.z - p.w, p.w); }
float hash(vec3 p) {
  p = fract(p * .1031);
  p += dot(p, p.zyx + 31.32);
  return fract((p.x + p.y) * p.z);
}
`;

const FRAME = `
layout(std140) uniform B1 {
  mat4 view, nearLight, farLight;
  vec4 eye, sun, sunColour;       // the sun's strength in sunColour.w
  vec4 top, low;                  // stars in top.w, how far the horizon drops in low.w
  vec4 right, up, ahead;          // a point on the screen as a direction
  vec4 aim;                       // tile x, z, and 1 clear or 2 blocked; which clouds
  vec4 settings;                  // haze, whether there is land, reach of the finest shadows, how bright the shadows are
};
`;
const LIGHT = 'layout(std140) uniform B1 { mat4 light; };';
const PLACING = `
layout(std140) uniform B3 { vec4 place, turn; };        // position and scale; sin, cos, fade, locked
vec3 turned(vec3 q) { return vec3(q.x * turn.y + q.z * turn.x, q.y, q.z * turn.y - q.x * turn.x); }
// Things appear out of a drift of sparks, from the feet up.
float gone(vec3 own, float fade) { return fade <= 0. ? 1. : hash(floor(own * 46.)) * .6 + .4 * (1. - saturate(own.y)) - fade; }
`;

const SHADING = FRAME + `
out vec4 colour;
float noise(vec3 p) {
  vec3 i = floor(p), f = fract(p);
  f = f * f * f * (f * (f * 6. - 15.) + 10.);
  return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float clouding(vec3 p, int octaves) {
  float sum = 0., size = .5, total = 0.;
  for (int i = 0; i < octaves; i++) { sum += noise(p) * size; total += size; size *= .5; p = p * 2.03 + 17.1; }
  return sum / total;
}
vec3 skyColour(float height) {
  vec3 middle = .45 * low.rgb + .55 * top.rgb;
  return height < .13 ? mix(low.rgb, middle, saturate(height / .13)) : mix(middle, top.rgb, saturate((height - .13) / .29));
}
// Khronos PBR Neutral, which keeps the colours' own hues.
vec3 toned(vec3 c) {
  float x = min(c.r, min(c.g, c.b));
  c -= x < .08 ? x - 6.25 * x * x : .04;
  float peak = max(c.r, max(c.g, c.b));
  const float start = .76, d = .24;
  if (peak < start) return c;
  float now = 1. - d * d / (peak + d - start);
  c *= now / peak;
  return mix(c, vec3(now), 1. - 1. / (.15 * (peak - now) + 1.));
}
`;

const SUNLIGHT = SHADING + `
uniform sampler2DShadow T0, T1;        // the near map and the far one
float lit(sampler2DShadow map, vec3 p, float soft) {
  float sum = 0.;
  for (int y = -2; y <= 2; y++)
    for (int x = -2; x <= 2; x++) sum += textureLod(map, vec3(p.xy + vec2(x, y) * soft, p.z), 0.);
  return sum / 25.;
}
float sunlight(vec3 p, vec3 n) {
  float facing = dot(n, sun.xyz);
  if (facing <= 0.) return 0.;
  float lean = 1. + 2. * (1. - facing);
  if (settings.z > 0.) {
    vec4 q = nearLight * vec4(p + n * .006 * lean, 1);
    vec2 edge = abs(q.xy);
    float inside = max(edge.x, edge.y);
    if (inside < .97) {
      float fine = lit(T0, vec3(q.xy * .5 + .5, q.z), 1.4 / 3072.);
      if (inside < .88 || settings.y == 0.) return fine;
      vec4 r = farLight * vec4(p + n * .02 * lean, 1);
      return mix(fine, lit(T1, vec3(r.xy * .5 + .5, r.z), .9 / 4096.), (inside - .88) / .09);
    }
  }
  if (settings.y == 0.) return 1.;
  vec4 r = farLight * vec4(p + n * .02 * lean, 1);
  return lit(T1, vec3(r.xy * .5 + .5, r.z), .9 / 4096.);
}
// The surface's colour in the sun and under the sky, faded by distance.
vec3 shaded(vec3 p, vec3 n, vec3 own, float rough, float metal, float open, float sunny, float fill) {
  vec3 v = normalize(eye.xyz - p), l = sun.xyz, h = normalize(v + l);
  float nl = saturate(dot(n, l)), nv = saturate(dot(n, v)) + 1e-3, nh = saturate(dot(n, h)), vh = saturate(dot(v, h));
  vec3 flat0 = mix(vec3(.04), own, metal), matt = own * (1. - metal);

  float a = rough * rough, a2 = a * a, d = nh * nh * (a2 - 1.) + 1.;
  float spread = a2 / (PI * d * d);
  float masks = .5 / max(nl * sqrt(nv * nv * (1. - a2) + a2) + nv * sqrt(nl * nl * (1. - a2) + a2), 1e-4);
  vec3 shine = (flat0 + (1. - flat0) * pow(1. - vh, 5.)) * spread * masks;
  vec3 c = (matt / PI + shine) * sunColour.rgb * sunColour.w * nl * sunny;

  // The sky: mostly overhead for what faces up, mostly horizon and ground for what does not.
  float upward = pow(n.y * .5 + .5, 1.5);
  vec3 around = mix(low.rgb, .12 * low.rgb + .88 * top.rgb, upward);
  vec3 r = reflect(-v, n);
  vec3 mirrored = mix(skyColour(r.y), around, rough * rough) * (r.y < 0. ? mix(1., .45, saturate(-r.y * 3.)) : 1.);
  vec3 edge = flat0 + (max(vec3(1. - rough), flat0) - flat0) * pow(max(1. - nv, 0.), 5.);
  float shade = .25 + .75 * open;
  // A little light of no colour too, so that every colour shows in the shade.
  c += (matt * (around + dot(around, vec3(.21, .72, .07)) * .6) * fill + mirrored * edge) * shade;

  if (settings.y == 0.) return c;
  return mix(low.rgb, c, exp(-distance(eye.xyz, p) * settings.x));
}
`;

const LAND = { stride: 64, fields: [[3, 'FLOAT', 0], [3, 'FLOAT', 16], [3, 'FLOAT', 32], [2, 'FLOAT', 48]] };
const FIGURE = { stride: 20, fields: [[3, 'FLOAT', 0], [3, 'BYTE', 12], [3, 'UNSIGNED_BYTE', 16]] };

export const vertex = {
  skyVertex: { code: `
out vec2 at;
void main() {
  at = vec2(gl_VertexID == 1 ? 3 : -1, gl_VertexID == 2 ? 3 : -1);
  gl_Position = vec4(at, 1, 1);
}` },

  landVertex: { ...LAND, code: FRAME + `
layout(location = 0) in vec3 position; layout(location = 1) in vec3 normal; layout(location = 2) in vec3 tint; layout(location = 3) in vec2 more;
out vec3 p, own; flat out vec3 n; out float open; flat out float kind;
void main() {
  p = position; n = normal; own = tint; open = more.x; kind = more.y;
  gl_Position = placed(view * vec4(p, 1));
}` },

  figureVertex: { ...FIGURE, code: FRAME + PLACING + `
layout(location = 0) in vec3 position; layout(location = 1) in vec3 normal; layout(location = 2) in vec3 more;
out vec3 p, n, own; out float tint, open; flat out int material;
void main() {
  own = position;
  p = turned(own) * place.w + place.xyz;
  n = turned(normal / 127.);
  material = int(more.x); tint = more.y / 160.; open = more.z / 255.;
  gl_Position = placed(view * vec4(p, 1));
}` },

  landShadow: { ...LAND, fields: LAND.fields.slice(0, 1), code: LIGHT + `
layout(location = 0) in vec3 position;
void main() { gl_Position = placed(light * vec4(position, 1)); }` },

  figureShadow: { ...FIGURE, fields: FIGURE.fields.slice(0, 1), code: LIGHT + PLACING + `
layout(location = 0) in vec3 position;
out vec3 own;
void main() {
  own = position;
  gl_Position = placed(light * vec4(turned(own) * place.w + place.xyz, 1));
}` },
};

export const fragment = {
  '': 'void main() {}',

  skyFragment: SHADING + `
in vec2 at;
void main() {
  if (settings.y == 0.) {
    // The lab: a dark room with a pool of light.
    float r = length(at * vec2(.8, 1));
    colour = vec4(toned(mix(vec3(.030, .042, .075), vec3(.004, .005, .010), saturate(r))), 1);
    return;
  }
  vec3 d = normalize(ahead.xyz + at.x * right.xyz + at.y * up.xyz);
  float height = d.y + low.w;
  vec3 c = skyColour(height);
  if (top.w > 0.) {
    vec3 p = d * 210., cell = floor(p);
    float h = hash(cell + 3.7);
    vec3 away = fract(p) - .5 - (vec3(hash(cell + 1.3), hash(cell + 5.9), hash(cell + 9.1)) - .5) * .6;
    c += top.w * step(.9915, h) * ramp(.17, .02, length(away)) * ramp(.06, .35, height) * vec3(.85, .9, 1);
  }
  float toward = saturate(dot(d, sun.xyz));
  c += sunColour.rgb * (.30 * pow(toward, 24.) + .12 * pow(toward, 5.));
  float cloud = clouding(vec3(d.x * 1.6, height * 11., d.z * 1.6) * 2.4 + 4. + vec3(aim.w, 0, aim.w * .7), 6);
  cloud = ramp(.52, .80, cloud) * .75;
  c = mix(c, min(vec3(1), .55 * low.rgb + .45 * sunColour.rgb * mix(.35, 1., saturate(dot(low.rgb, vec3(.5)) * 1.4))) * (1. + .8 * pow(toward, 8.)), cloud);
  colour = vec4(toned(c), 1);
}`,

  landFragment: SUNLIGHT + `
in vec3 p, own; flat in vec3 n; in float open; flat in float kind;
void main() {
  vec3 c = own;
  float grain = clouding(p * 2.2, 5);
  c *= mix(.78, 1.18, saturate((grain - .3) / .4));
  vec3 glow = vec3(0);
  vec2 w = fwidth(p.xz);
  if (kind > 0.) {
    // A dark joint along every line of the grid, kept from sparkling far away.
    vec2 to = abs(fract(p.xz + .5) - .5);
    vec2 line = vec2(ramp(.010 - w.x, .028 + w.x, to.x), ramp(.010 - w.y, .028 + w.y, to.y));
    c *= mix(.24, 1., mix(min(line.x, line.y), .9, saturate(max(w.x, w.y) * 3.)));
    if (aim.z > 0. && floor(p.xz) == aim.xy) {
      float e = min(to.x, to.y), ww = max(w.x, w.y);
      float band = ramp(.085 + ww, .075, e) * ramp(.018, .028 + ww, e);
      vec3 hue = aim.z == 1. ? vec3(1, .86, .35) : vec3(1, .10, .06);
      glow = hue * (.95 * band + .10);
      c *= 1. - .8 * band;
    }
  } else {
    c = mix(low.rgb * .30, c, ramp(0., 4.5, p.y));
  }
  vec3 facing = normalize(n);
  float s = sunlight(p, facing);
  colour = vec4(toned(shaded(p, facing, c, .88, 0., open, s, settings.w) + glow), 1);
}`,

  figureFragment: SUNLIGHT + PLACING + `
layout(std140) uniform B2 { vec4 materials[64]; };
in vec3 p, n, own; in float tint, open; flat in int material;
void main() {
  float left = gone(own, turn.z);
  if (left < 0.) discard;
  vec4 one = materials[material * 2], two = materials[material * 2 + 1];
  vec3 spark = turn.z > 0. ? vec3(.55, .85, 1) * ramp(.16, 0., left) * 1.6 : vec3(0);
  if (two.y > 0.) { colour = vec4(toned(one.rgb * two.y * (turn.w > 0. ? 2.2 : 1.) + spark), 1); return; }
  vec3 facing = normalize(n), v = normalize(eye.xyz - p);
  if (dot(facing, v) < -.15) facing = -facing;
  float s = sunlight(p, facing);
  colour = vec4(toned(shaded(p, facing, one.rgb * tint, max(one.w, .12), two.x, open, s, min(settings.w, 1. + .3 * (settings.w - 1.))) + spark), 1);
}`,

  fadingShadow: PLACING + `
in vec3 own;
void main() { if (gone(own, turn.z) < 0.) discard; }`,
};
