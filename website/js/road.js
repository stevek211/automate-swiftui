// The line the road takes, measured along its middle from the car: a real curve that eases in and out.
// The car always sits at 0 pointing straight ahead, so the world turns around it.
const ramp = (v, a, b) => { const t = Math.min(1, Math.max(0, (v - a) / (b - a))); return t * t * (3 - 2 * t); };

export const STEP = 4, BACK = 132, COUNT = 190; // one point every 4 m, from 132 m behind to 624 m ahead
export const table = new Float32Array(COUNT * 4); // x, z, heading, unused

// How sharply the road turns at s: the corner itself, plus a lazy wander further out.
const turn = (c, wander, s) => c.k * ramp(s, c.from - 22, c.from + 22) * (1 - ramp(s, c.to - 30, c.to + 30)) + wander * 0.0022 * ramp(s, 6, 22);

export function layRoad(corner, wander) {
  const zero = BACK / STEP, put = (i, x, z, h) => { table[i * 4] = x; table[i * 4 + 1] = z; table[i * 4 + 2] = h; };
  put(zero, 0, 0, 0);
  for (const dir of [1, -1]) {
    let x = 0, z = 0, h = 0;
    for (let i = zero + dir; i >= 0 && i < COUNT; i += dir) {
      const mid = (i - dir / 2) * STEP - BACK, bend = turn(corner, wander, mid) * STEP * dir, a = h + bend / 2;
      x += Math.sin(a) * STEP * dir; z -= Math.cos(a) * STEP * dir; h += bend; put(i, x, z, h);
    }
  }
}

// A spot d metres along the road and `off` metres to the right of its middle.
export function along(d, off = 0) {
  const f = Math.min(COUNT - 1.001, Math.max(0, (d + BACK) / STEP)), i = Math.floor(f), t = f - i, m = (k) => table[i * 4 + k] * (1 - t) + table[i * 4 + 4 + k] * t, h = m(2);
  return { x: m(0) + Math.cos(h) * off, z: m(1) + Math.sin(h) * off, h };
}

// How far the corner has already swung the car round, in radians.
export function turned(corner) {
  let h = 0; for (let s = corner.from - 22; s < 0 && s < corner.to + 30; s += STEP) h += turn(corner, 0, s + STEP / 2) * STEP;
  return h;
}

// The same thing for the shaders: p.x is metres right of the middle, -p.z is metres along.
export const ROAD = /* glsl */`
  uniform highp sampler2D uRoad;
  vec3 bend(vec3 p) { float f = clamp((-p.z + ${BACK}.) / ${STEP}., 0., ${COUNT - 1}.001 - .002), i = floor(f);
    vec3 r = mix(texelFetch(uRoad, ivec2(int(i), 0), 0).xyz, texelFetch(uRoad, ivec2(int(i) + 1, 0), 0).xyz, f - i);
    float d = max(0., -p.z - 14.); return vec3(r.x + cos(r.z) * p.x, p.y - d * d * .00006, r.y + sin(r.z) * p.x); }`;
