// The slide through the phone: where the car points and sits, plus the tire smoke and the rubber it leaves.
import * as THREE from 'three';
import { along } from './road.js';

const ramp = (v, a, b) => { const t = Math.min(1, Math.max(0, (v - a) / (b - a))); return t * t * (3 - 2 * t); };
const bump = (v, a, b, c) => ramp(v, a, b) * (1 - ramp(v, b, c));

// The road turns right through the phone: it starts 70 m before it and ends 45 m after. All of it is measured from the
// phone, so the corner comes down the road with it. Sharpness, then where it starts and ends in metres ahead of the car.
export function cornerAt(u, gate, narrow) {
  const k = (narrow ? 0.0045 : 0.008) * (1 - ramp(u, 2.0, 2.5)), past = ramp(u, 1.55, 1.78) * 60 - (1 - ramp(u, 0.4, 0.85)) * 130; // out of sight until the drive to the phone begins
  const from = gate - 70 - past, to = gate + 45 - past;
  return { k, from, to };
}

// The phone reaches the car at u = 1.53. Flick left, throw it right into the corner, hold it through the screen, catch it.
export function driftAt(u) {
  const hold = ramp(u, 1.08, 1.34) * (1 - ramp(u, 1.545, 1.69));
  return {
    yaw: 0.2 * bump(u, 0.94, 1.06, 1.18) - 0.74 * hold + 0.07 * bump(u, 1.665, 1.7, 1.75), // radians, + is nose to the left
    x: 0.3 * bump(u, 0.92, 1.05, 1.2) - 0.95 * bump(u, 1.12, 1.29, 1.47), // swings wide, back to the middle for the phone
    smoke: ramp(u, 1.1, 1.26) * (1 - ramp(u, 1.58, 1.69)),
  };
}

const PUFFS = 110, MARKS = 72, STEP = 0.4;

export function buildDrift(U, rear) {
  const group = new THREE.Group(), uSmoke = { value: 0 }, uFrom = { value: [new THREE.Vector3(), new THREE.Vector3()] };

  // Smoke: round puffs peeling off the rear tires, two flat tones. A darker, larger copy behind them inks only the outer edge.
  const quad = new THREE.PlaneGeometry(2, 2), puff = new THREE.InstancedBufferGeometry(); puff.index = quad.index; puff.setAttribute('position', quad.attributes.position);
  const seed = new Float32Array(PUFFS * 4); let s = 7; for (let i = 0; i < seed.length; i++) { s = (s * 16807) % 2147483647; seed[i] = s / 2147483647; }
  puff.setAttribute('seed', new THREE.InstancedBufferAttribute(seed, 4)); puff.instanceCount = PUFFS;
  const smoke = (ink) => {
    const m = new THREE.Mesh(puff, new THREE.ShaderMaterial({
      alphaToCoverage: true, uniforms: { ...U, uSmoke, uFrom }, defines: { INK: ink },
      vertexShader: /* glsl */`
        attribute vec4 seed; uniform float uTime, uSmoke; uniform vec3 uFrom[2]; varying vec2 q; varying float vSeed;
        void main() {
          float age = fract(uTime * (1.1 + seed.y * .5) + seed.x), on = step(seed.z * .96, uSmoke); vec3 p = seed.w < .5 ? uFrom[0] : uFrom[1];
          float a = age * 6.28 + seed.x * 40.;
          p += vec3(-(.2 + seed.y * 1.5) * age, (.12 + seed.z * .62) * age, age * (1.2 + seed.x * 2.6)); p.x += sin(a) * .1 * age;
          float r = (.09 + .42 * age) * (.6 + seed.z * .6) * (1. - smoothstep(.62, 1., age)) * on * (.55 + .45 * uSmoke);
          q = position.xy; vSeed = seed.x;
          vec4 mv = viewMatrix * vec4(p, 1.);
          #if INK == 1
            r += .0032 * -mv.z * step(.001, r); mv.xy += position.xy * r; mv.xyz *= 1. + .55 / -mv.z; // same place on screen, just behind the rest
          #else
            mv.xy += position.xy * r;
          #endif
          gl_Position = projectionMatrix * mv; }`,
      fragmentShader: /* glsl */`
        uniform vec3 uTint; varying vec2 q; varying float vSeed;
        void main() {
          float an = atan(q.y, q.x), edge = .94 + .035 * sin(an * 5. + vSeed * 30.) + .02 * sin(an * 8. - vSeed * 50.), l = length(q);
          float w = fwidth(l) + .001, a = clamp((edge - l) / w + .5, 0., 1.); if (a < .02) discard;
          #if INK == 1
            vec3 c = vec3(.3, .27, .5);
          #else
            float lit = smoothstep(-w, w, .86 - length(q - vec2(-.3, .42))); // shadow gathers low and to the right
            vec3 c = mix(vec3(.74, .75, .93), vec3(1., .99, 1.), lit);
          #endif
          gl_FragColor = vec4(c * mix(uTint, vec3(1.), .3), a); }`,
    })); m.frustumCulled = false; m.renderOrder = 3; group.add(m); return m;
  };
  const puffs = [smoke(1), smoke(0)];

  // Rubber: a ribbon per rear tire, laid down as the road goes by
  const strips = [0, 1].map(() => {
    const g = new THREE.BufferGeometry(), pos = new THREE.BufferAttribute(new Float32Array(MARKS * 6), 3), dark = new THREE.BufferAttribute(new Float32Array(MARKS * 2), 1), side = new Float32Array(MARKS * 2), idx = [];
    for (let i = 0; i < MARKS; i++) { side[i * 2] = -1; side[i * 2 + 1] = 1; if (i) idx.push(i * 2 - 2, i * 2 - 1, i * 2, i * 2, i * 2 - 1, i * 2 + 1); }
    g.setAttribute('position', pos); g.setAttribute('dark', dark); g.setAttribute('side', new THREE.BufferAttribute(side, 1)); g.setIndex(idx);
    const m = new THREE.Mesh(g, new THREE.ShaderMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide,
      vertexShader: 'attribute float dark,side; varying float a,e; void main(){ a=dark; e=side; gl_Position=projectionMatrix*viewMatrix*vec4(position,1.); }',
      fragmentShader: 'varying float a,e; void main(){ gl_FragColor=vec4(.1,.08,.2,a*.72*smoothstep(1.,.8,abs(e))); }' }));
    m.frustumCulled = false; m.renderOrder = 1; group.add(m); return { m, pos, dark, trail: [] };
  });

  const at = new THREE.Vector3();
  return {
    group,
    update(car, amount, dist) {
      uSmoke.value = amount; for (const p of puffs) p.visible = amount > 0.01;
      car.updateMatrixWorld();
      strips.forEach((st, i) => {
        at.set((i ? 1 : -1) * rear.x, 0, rear.z).applyMatrix4(car.matrixWorld); uFrom.value[i].set(at.x, 0.12, at.z + 0.15);
        const t = st.trail, now = { x: at.x - along(-at.z).x, z: at.z, d: dist, a: amount };
        if (!t.length || dist - t[0].d >= STEP) { t.unshift(now); if (t.length > MARKS - 1) t.pop(); }
        const seen = amount > 0.01 || t.some((p) => p.a > 0.01); st.m.visible = seen; if (!seen) return;
        const width = 0.115 + 0.05 * amount;
        for (let k = 0; k < MARKS; k++) { // the newest point rides with the tire, the rest slide back with the road
          const p = k ? t[Math.min(k - 1, t.length - 1)] : now, d = p.d - dist - p.z, l = along(d, p.x - width), r = along(d, p.x + width), y = 0.008;
          st.pos.setXYZ(k * 2, l.x, y, l.z); st.pos.setXYZ(k * 2 + 1, r.x, y, r.z); st.dark.setX(k * 2, p.a); st.dark.setX(k * 2 + 1, p.a);
        }
        st.pos.needsUpdate = st.dark.needsUpdate = true;
      });
    },
  };
}
