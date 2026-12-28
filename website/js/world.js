// The coast road. Nothing here moves on the CPU: shaders slide the road, trees and
// poles past the car using one number, uDist (metres driven).
import * as THREE from 'three';
import * as paint from './paint.js';
import { ROAD, table, COUNT } from './road.js';

const LOOP = 400, AHEAD = 280; // scenery repeats every LOOP metres, from AHEAD in front to 120 behind

const rgb = (h) => new THREE.Color(h);
export const MOODS = {
  day: { uSkyTop: '#1c55dc', uSkyMid: '#3f95f6', uSkyLow: '#c4ebff', uLit: '#ffffff', uShade: '#7fb0ee', uTint: '#ffffff', uFog: '#c9ecff', uSea: '#1f74dc', uSeaLit: '#8fdcff', sun: [-0.5, 0.72, 0.48], uLamp: 0, uNight: 0, uDisc: 0 },
  sunset: { uSkyTop: '#3a2f9a', uSkyMid: '#ee5a86', uSkyLow: '#ffce73', uLit: '#ffe3a6', uShade: '#b5488c', uTint: '#ffc6b4', uFog: '#ffb27c', uSea: '#a33f8e', uSeaLit: '#ffd27a', sun: [-0.62, 0.5, 0.6], uLamp: 0.45, uNight: 0, uDisc: 1 },
  night: { uSkyTop: '#070a2c', uSkyMid: '#1a1f6b', uSkyLow: '#6a4bb0', uLit: '#6f78d6', uShade: '#22246c', uTint: '#7c86dc', uFog: '#3a2f86', uSea: '#10154f', uSeaLit: '#7f86ff', sun: [-0.35, 0.8, 0.48], uLamp: 1, uNight: 1, uDisc: 0 },
};
for (const m of Object.values(MOODS)) for (const k in m) if (typeof m[k] === 'string') m[k] = rgb(m[k]); else if (k === 'sun') m[k] = new THREE.Vector3(...m[k]).normalize();

export function makeUniforms() {
  const U = { uDist: { value: 0 }, uTime: { value: 0 }, uRes: { value: new THREE.Vector2(1, 1) }, uPaint: { value: rgb('#f2ede1') }, uSun: { value: new THREE.Vector3() }, uTurn: { value: 0 } };
  const road = new THREE.DataTexture(table, COUNT, 1, THREE.RGBAFormat, THREE.FloatType); road.needsUpdate = true; U.uRoad = { value: road };
  for (const k in MOODS.day) if (k !== 'sun') U[k] = { value: MOODS.day[k].isColor ? MOODS.day[k].clone() : 0 };
  return U;
}
export function setMood(U, a, b, t) {
  for (const k in a) {
    if (k === 'sun') U.uSun.value.lerpVectors(a.sun, b.sun, t).normalize();
    else if (a[k].isColor) U[k].value.lerpColors(a[k], b[k], t);
    else U[k].value = a[k] + (b[k] - a[k]) * t;
  }
}

const COMMON = /* glsl */`
  uniform float uTurn, uDist, uTime, uNight, uLamp, uDisc; uniform vec3 uTint, uFog, uSkyTop, uSkyMid, uSkyLow, uLit, uShade, uSea, uSeaLit, uSun; uniform vec2 uRes;
  float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
  float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
  ${ROAD}
  float slide(float z) { return mod(z + uDist, ${LOOP}.) - ${AHEAD}.; }
  float haze(float d) { return smoothstep(60., 330., d) * .92; }`;

const mat = (U, o) => new THREE.ShaderMaterial({ uniforms: { ...U, ...(o.uniforms || {}) }, transparent: !!o.transparent, side: o.side ?? THREE.DoubleSide, depthWrite: o.depthWrite ?? true, blending: o.blending ?? THREE.NormalBlending, vertexShader: COMMON + o.v, fragmentShader: COMMON + o.f });
const tex = (c, rep) => { const t = new THREE.CanvasTexture(c); t.anisotropy = 8; if (rep) t.wrapS = THREE.RepeatWrapping; return t; };

export function buildWorld(U) {
  const world = new THREE.Group();
  const add = (geo, m, order = 0) => { const o = new THREE.Mesh(geo, m); o.frustumCulled = false; o.renderOrder = order; world.add(o); return o; };

  /* Sky */
  const cloudMap = tex(paint.clouds(), true);
  add(new THREE.SphereGeometry(1800, 48, 32), mat(U, {
    side: THREE.BackSide, depthWrite: false, uniforms: { map: { value: cloudMap } },
    v: 'varying vec3 d; void main(){ d=position; vec4 p=projectionMatrix*viewMatrix*vec4(position+cameraPosition,1.); gl_Position=p.xyww; }',
    f: /* glsl */`uniform sampler2D map; varying vec3 d;
      vec4 layer(vec3 n, float drift, float lift, float rep) { float a = atan(n.x, -n.z) / 6.28318; float v = (n.y - lift) / .62; vec4 t = texture2D(map, vec2(a * rep + drift, clamp(v, .002, .998))); t.a *= step(.0, v) * (1. - smoothstep(.93, 1., v)); return t; }
      void main() { vec3 n = normalize(d); n.xz = mat2(cos(uTurn), sin(uTurn), -sin(uTurn), cos(uTurn)) * n.xz; float h = max(n.y, 0.);
        vec3 c = mix(uSkyLow, uSkyMid, smoothstep(.0, .24, h)); c = mix(c, uSkyTop, smoothstep(.16, .72, h));
        // Low sun, ahead and to the right
        vec3 sd = normalize(vec3(.3, .13, -1.)); float s = dot(n, sd);
        c = mix(c, vec3(1., .93, .7), uDisc * (smoothstep(.9945, .9952, s) + .45 * smoothstep(.93, 1., s)));
        float st = hash(floor(n.xy * 260.) + floor(n.z * 260.)); vec2 cell = fract(n.xy * 260.) - .5;
        c += uNight * step(.9955, st) * smoothstep(.34, .05, length(cell)) * (.6 + .4 * sin(uTime * 2. + st * 900.)) * smoothstep(.05, .3, h);
        for (int i = 0; i < 2; i++) { vec4 t = i == 0 ? layer(n, .37 + uTime * .0003, .035, 1.) : layer(n, uTime * .0005, -.005, 1.);
          float l = t.a > 0. ? t.r : 0.; vec3 cc = mix(uShade, uLit, smoothstep(.12, .76, l)); cc = mix(cc, uSkyLow, (1. - smoothstep(.0, .2, h)) * .42);
          if (i == 1 || h < .3) c = mix(c, cc, t.a * (i == 0 ? .5 : 1.)); }
        c = mix(uFog, c, smoothstep(-.01, .05, n.y)); gl_FragColor = vec4(c, 1.); }`,
  }), -10);

  /* Far horizon: Fuji by day, the city by night */
  const far = (map, w, h, x, y, z, alpha) => { const g = new THREE.PlaneGeometry(w, h); g.translate(0, h / 2, 0);
    const o = add(g, mat(U, { transparent: true, depthWrite: false, uniforms: { map: { value: map } }, v: `varying vec2 q; void main(){ q=uv; gl_Position=projectionMatrix*viewMatrix*vec4(position+vec3(cameraPosition.x*.96+${x.toFixed(1)}+tan(uTurn)*${z.toFixed(1)},${y.toFixed(1)},cameraPosition.z+${z.toFixed(1)}),1.); }`, f: `uniform sampler2D map; varying vec2 q; void main(){ vec4 t=texture2D(map,q); ${alpha} }` }), -5); return o; };
  far(tex(paint.fuji()), 1250, 430, 360, -30, -1300, 'vec3 c=mix(t.rgb*mix(uTint,vec3(1.),.25),uFog,.05+.75*pow(1.-q.y,2.6)); gl_FragColor=vec4(c,t.a*(1.-uNight*.55));');
  far(tex(paint.city()), 1500, 210, 420, -24, -1150, 'gl_FragColor=vec4(mix(t.rgb,uFog,.25*(1.-q.y)),t.a*uNight);');

  /* Sea */
  const sea = new THREE.PlaneGeometry(3200, 3200, 1, 1); sea.rotateX(-Math.PI / 2); sea.translate(1605, -15, 0);
  add(sea, mat(U, { v: 'varying vec3 w; void main(){ w=position; gl_Position=projectionMatrix*viewMatrix*vec4(position,1.); }', f: /* glsl */`
    varying vec3 w; void main(){ float d=length(w.xz-cameraPosition.xz); vec2 p=vec2(w.x, w.z-uDist); vec3 c=mix(uSea,uSkyLow,smoothstep(60.,1300.,d)*.75);
      float k=1.+d*.012; float a=noise(vec2(p.x*.05,p.y*.16)/k*2.2+uTime*.12), b=noise(vec2(p.x*.09,p.y*.31)/k*2.+7.-uTime*.18);
      c=mix(c,uSea*.82,step(.62,b)*.35*(1.-smoothstep(300.,900.,d))); c=mix(c,uSeaLit,step(.72,a*.6+b*.5)*.8*(1.-smoothstep(500.,1400.,d))); c=mix(c,uFog,smoothstep(700.,1600.,d)); gl_FragColor=vec4(c,1.); }` }));

  /* Ground: one ribbon across, extruded along the drive */
  const profile = [[-150, 62], [-90, 40], [-52, 21], [-30, 9], [-17, 3.2], [-9, 0.7], [-5.6, 0.12], [-5.0, 0], [5.4, 0], [5.9, 0.02], [7.2, -0.6], [10, -5], [14, -15.5]];
  const gp = [], gi = [], NZ = 190;
  for (let i = 0; i <= NZ; i++) { const z = 120 - (720 * i) / NZ; for (const [x, y] of profile) gp.push(x, y, z); }
  for (let i = 0; i < NZ; i++) for (let j = 0; j < profile.length - 1; j++) { const a = i * profile.length + j, b = a + 1, c = a + profile.length, d = c + 1; gi.push(a, b, c, b, d, c); }
  const ground = new THREE.BufferGeometry(); ground.setAttribute('position', new THREE.Float32BufferAttribute(gp, 3)); ground.setIndex(gi);
  add(ground, mat(U, {
    v: 'varying vec3 o,w; void main(){ o=position; o.z-=uDist; vec3 p=position; if(p.x<-9.) p.y+=(noise(vec2(o.x*.05,o.z*.035))-.5)*min(14.,(-9.-p.x)*.5); w=p; p.y*=p.x<-5.?1.-.92*smoothstep(-215.,-330.,p.z):1.; p.y-=smoothstep(-330.,-590.,p.z)*70.; gl_Position=projectionMatrix*viewMatrix*vec4(bend(p),1.); }',
    f: /* glsl */`varying vec3 o,w; void main(){ float d=length(w-cameraPosition), x=o.x, z=mod(o.z,${LOOP}.); vec3 c;
      float soft=1.-smoothstep(30.,130.,d);
      // Leaf shade from the trees on the hill side
      float leaf=noise(vec2(x*.75+z*.2,z*.34))*.62+noise(vec2(x*2.1,z*1.05))*.38; float shade=smoothstep(.5,.53,leaf+(-x-1.)*.075-.09)*(1.-uNight*.7);
      if (x>-5. && x<5.6) {
        c=vec3(.475,.5,.655); c*=1.-.07*step(.56,noise(vec2(x*7.,z*.35)))*soft; c*=1.-.055*step(.6,noise(vec2(x*1.6,z*.08)));
        c=mix(c,vec3(.325,.32,.55),shade*.8);
        float ln=step(abs(x-.1),.075)*step(fract(z/10.),.55)+step(abs(x+3.9),.07)+step(abs(x-4.1),.07);
        c=mix(c,mix(vec3(1.),vec3(.78,.78,1.),shade),min(ln,1.)*.95);
        c=mix(c,vec3(.72,.72,.8),step(4.85,x));
      } else {
        float n=noise(vec2(x*.32,z*.22))*.55+noise(vec2(x*1.3,z*.8))*.3+noise(vec2(x*4.,z*2.4))*.15;
        c=mix(vec3(.13,.45,.36),vec3(.24,.62,.36),step(.4,n)); c=mix(c,vec3(.49,.79,.36),step(.53,n)); c=mix(c,vec3(.8,.92,.45),step(.665,n)*soft);
        c=mix(c,vec3(1.,.72,.83),step(.78,noise(vec2(x*5.,z*5.)))*step(.5,n)*soft*step(x,-5.));
        // Sea cliff: a grassy lip, then rock in flat planes, then surf
        float drop=-w.y+noise(vec2(z*.45,3.))*1.6; if (x>7. && drop>2.6) { float k=noise(vec2(z*.16+w.y*.1,w.y*.2))*.6+noise(vec2(z*.55-w.y*.2,w.y*.5))*.4;
          c=mix(vec3(.36,.36,.56),vec3(.5,.5,.68),step(.46,k)); c=mix(c,vec3(.66,.66,.8),step(.62,k)); c=mix(c,vec3(.93,.97,1.),step(13.9+sin(uTime*1.3+z*.3)*.25,-w.y)); }
      }
      c*=uTint; c=mix(c,uFog,haze(d)); gl_FragColor=vec4(c,1.); }`,
  }));

  /* Guard rail: a still band plus posts that slide by */
  const rail = []; const railIdx = []; const rp = [[5.32, 0.46], [5.25, 0.53], [5.33, 0.6], [5.25, 0.68], [5.32, 0.76], [5.4, 0.76], [5.4, 0.46]];
  for (let i = 0; i <= 130; i++) for (const [x, y] of rp) rail.push(x, y, 120 - i * 4.5);
  for (let i = 0; i < 130; i++) for (let j = 0; j < rp.length - 1; j++) { const a = i * rp.length + j; railIdx.push(a, a + 1, a + rp.length, a + 1, a + rp.length + 1, a + rp.length); }
  const rg = new THREE.BufferGeometry(); rg.setAttribute('position', new THREE.Float32BufferAttribute(rail, 3)); rg.setIndex(railIdx);
  const solidF = 'varying vec3 w; varying vec3 k; void main(){ vec3 c=mix(k*uTint,uFog,haze(length(w-cameraPosition))); gl_FragColor=vec4(c,1.); }';
  add(rg, mat(U, { v: 'varying vec3 w,k; void main(){ w=position; k=mix(vec3(.62,.68,.86),vec3(1.),step(.5,fract((position.y-.46)*6.6))); gl_Position=projectionMatrix*viewMatrix*vec4(bend(position),1.); }', f: solidF }));

  const instanced = (geo, n, place, m, order) => {
    const g = new THREE.InstancedBufferGeometry(); g.index = geo.index; for (const k in geo.attributes) g.setAttribute(k, geo.attributes[k]);
    const a = new Float32Array(n * 4), b = new Float32Array(n * 4); for (let i = 0; i < n; i++) { const [p, q] = place(i); a.set(p, i * 4); b.set(q || [0, 0, 0, 0], i * 4); }
    g.setAttribute('at', new THREE.InstancedBufferAttribute(a, 4)); g.setAttribute('ex', new THREE.InstancedBufferAttribute(b, 4)); g.instanceCount = n; return add(g, m, order);
  };
  const box = (w, h, d, y = h / 2) => { const g = new THREE.BoxGeometry(w, h, d); g.translate(0, y, 0); return g; };
  const solid = (col) => mat(U, { uniforms: { col: { value: rgb(col) } }, v: 'attribute vec4 at,ex; uniform vec3 col; varying vec3 w,k; void main(){ vec3 p=position; p.x*=1.+ex.x; p+=at.xyz; p.z=position.z+slide(at.z); w=p; k=col*(normal.x>.5?.68:normal.z>.5?1.:.84); gl_Position=projectionMatrix*viewMatrix*vec4(bend(p),1.); }', f: solidF });
  instanced(box(0.09, 0.78, 0.12), 100, (i) => [[5.44, 0, i * 4, 0]], solid('#c9d2ee'));

  /* Utility poles and sagging wires: it isn't Japan without them */
  const P = 40;
  instanced(box(0.24, 9.6, 0.24), LOOP / P, (i) => [[-6.4, 0, i * P, 0]], solid('#8d86a4'));
  for (const y of [8.8, 7.9]) instanced(box(2.3, 0.13, 0.13, y), LOOP / P, (i) => [[-6.4, 0, i * P, 0]], solid('#6d6688'));
  instanced(new THREE.CylinderGeometry(0.26, 0.26, 0.85, 12).translate(0.4, 7.0, 0), LOOP / P, (i) => [[-6.4, 0, i * P, 0]], solid('#aab0c8'));
  const wire = new THREE.BufferGeometry(); { const p = [], ix = [], n = 16; for (let i = 0; i <= n; i++) { const t = i / n, y = -4 * 0.75 * t * (1 - t); p.push(0, y - 0.02, -t * P, 0, y + 0.02, -t * P); if (i < n) ix.push(i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2); } wire.setAttribute('position', new THREE.Float32BufferAttribute(p, 3)); wire.setIndex(ix); }
  const wires = []; for (let i = 0; i < LOOP / P; i++) for (const [x, y] of [[-7.4, 8.95], [-6.9, 8.95], [-5.4, 8.95], [-7.3, 8.05], [-5.5, 8.05]]) wires.push([x, y, i * P, 0]);
  instanced(wire, wires.length, (i) => [wires[i]], mat(U, { v: 'attribute vec4 at,ex; varying vec3 w,k; void main(){ vec3 p=position+at.xyz; p.z=position.z+slide(at.z); w=p; k=vec3(.2,.16,.34); vec4 c=projectionMatrix*viewMatrix*vec4(bend(p),1.); c.y+=(position.y>-.75*4.?1.:-1.)*0.; gl_Position=c; }', f: solidF }));

  /* Street lamps on the sea side, lit at dusk */
  instanced(box(0.14, 6.6, 0.14), 10, (i) => [[6.3, 0, i * P + 20, 0]], solid('#7c7a9c'));
  instanced(box(1.9, 0.1, 0.14, 6.6).translate(-0.85, 0, 0), 10, (i) => [[6.3, 0, i * P + 20, 0]], solid('#7c7a9c'));
  const quad = new THREE.PlaneGeometry(1, 1);
  const right = 'vec3 r=normalize(vec3(viewMatrix[0][0],0.,viewMatrix[2][0]));';
  instanced(quad, 10, (i) => [[4.7, 6.5, i * P + 20, 0]], mat(U, { transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, v: `attribute vec4 at; varying vec2 q; void main(){ ${right} q=uv*2.-1.; vec3 p=vec3(at.x,at.y,slide(at.z)); p=bend(p)+r*q.x*2.4+vec3(0.,q.y*2.4,0.); gl_Position=projectionMatrix*viewMatrix*vec4(p,1.); }`, f: 'varying vec2 q; void main(){ float d=length(q); float a=smoothstep(.16,.1,d)+.42*pow(max(0.,1.-d),2.2); gl_FragColor=vec4(vec3(1.,.83,.52)*a*uLamp,1.); }' }), 6);
  const pool = new THREE.PlaneGeometry(9, 13); pool.rotateX(-Math.PI / 2);
  instanced(pool, 10, (i) => [[2.6, 0.03, i * P + 20, 0]], mat(U, { transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, v: 'attribute vec4 at; varying vec2 q; void main(){ q=uv*2.-1.; vec3 p=position+at.xyz; p.z=position.z+slide(at.z); gl_Position=projectionMatrix*viewMatrix*vec4(bend(p),1.); }', f: 'varying vec2 q; void main(){ float d=length(q); float a=.5*(step(d,.55)*.4+step(d,.8)*.35+step(d,1.)*.25); gl_FragColor=vec4(vec3(.62,.42,.34)*a*uNight,1.); }' }), 1);

  /* Painted trees and grass, turned to face the camera */
  const R = paint.rng(77);
  const card = (map, order) => mat(U, { transparent: true, uniforms: { map: { value: map } },
    v: `attribute vec4 at,ex; varying vec2 q; varying vec3 w; void main(){ ${right} vec3 p=vec3(at.x,at.y,slide(at.z)); float s=at.w; float sway=sin(uTime*1.7+at.z)*.018*uv.y; w=p; p=bend(p)+r*(position.x*ex.y+sway)*s+vec3(0.,(position.y+.5)*s*ex.z,0.); q=vec2((uv.x+ex.x)/ex.w,uv.y); gl_Position=projectionMatrix*viewMatrix*vec4(p,1.); }`,
    f: 'uniform sampler2D map; varying vec2 q; varying vec3 w; void main(){ vec4 t=texture2D(map,q); float d=length(w-cameraPosition); float a=t.a*smoothstep(2.5,6.,d); if(a<.4) discard; vec3 c=mix(t.rgb/max(t.a,.01)*uTint,uFog,haze(d)*.9); gl_FragColor=vec4(c,1.); }' });
  const treeMap = tex(paint.trees()), T = [];
  for (let i = 0; i < 30; i++) T.push([[-9.6 - R() * 1.6, 0.1, i * (LOOP / 30) + R() * 4, 9.5 + R() * 3], [i % 2, 1, 1, 2]]);
  for (let i = 0; i < 64; i++) { const x = -17 - R() * 60; T.push([[x, x > -30 ? 2.5 + (-17 - x) * 0.4 : 8.5 + (-30 - x) * 0.6, R() * LOOP, 11 + R() * 6], [i % 2, 1, 1, 2]]); }
  T.sort((a, b) => a[0][0] - b[0][0]);
  instanced(quad, T.length, (i) => T[i], card(treeMap));
  const grassMap = tex(paint.grass());
  instanced(quad, 520, (i) => { const left = R() > 0.38; return [[left ? -5.7 - R() * 2.6 : 6 + R() * 0.7, left ? 0.05 : -0.15, R() * LOOP, 0.6 + R() * 0.55], [i % 4, 1, 1, 4]]; }, card(grassMap));

  /* Cherry blossom petals on the wind: narrow at the stem, round at the tip with the little notch, gently cupped */
  const petal = new THREE.PlaneGeometry(2, 1, 8, 6), pp = petal.attributes.position;
  for (let i = 0; i < pp.count; i++) {
    const s = pp.getX(i), v = pp.getY(i) + 0.5, u = Math.sin(s * Math.PI / 2);
    const x = u * 0.4 * Math.sin(Math.PI / 2 * Math.pow(v, 0.75)), y = v * (0.62 + 0.38 * Math.cos(s * Math.PI / 2) - 0.2 * Math.max(0, 1 - Math.abs(u) / 0.383)) - 0.5;
    pp.setXYZ(i, x, y, x * x * 1.1 + y * y * 0.45);
  }
  const petals = instanced(petal, 340, () => [[(R() - 0.5) * 26, R() * 9, R() * 70, R() * 6.28], [R(), 0.6 + R(), R(), R()]], mat(U, {
    v: /* glsl */`attribute vec4 at,ex; varying vec3 k; varying vec2 q; void main(){ float t=uTime*(.8+ex.x*.6)+at.w*3.; q=position.xy; vec3 p=position*.19*(.7+ex.y*.45);
      float a=at.w+t*.45+sin(t*1.3)*.7, b=ex.z*6.28+t*.5+sin(t*1.9+at.w)*.8; p.xy=mat2(cos(a),-sin(a),sin(a),cos(a))*p.xy; p.yz=mat2(cos(b),-sin(b),sin(b),cos(b))*p.yz;
      vec3 c=vec3(at.x+sin(t*.8)*1.3, mod(at.y-uTime*.5*ex.y,9.)+sin(t*1.9+at.w)*.12, mod(at.z+uDist*.55+uTime*2.,70.)-56.); k=mix(vec3(1.,.66,.79),vec3(1.,.87,.92),step(.45,ex.w));
      vec4 e=viewMatrix*vec4(c,1.); e.xyz+=mat3(viewMatrix)*p*smoothstep(.6,3.5,-e.z); gl_Position=projectionMatrix*e; }`,
    f: /* glsl */`varying vec3 k; varying vec2 q; void main(){ vec3 c=mix(k,vec3(.96,.42,.62),.75*(1.-smoothstep(-.3,-.12,q.y+abs(q.x)*.9))); c=mix(c,c*vec3(.95,.8,.9),(1.-smoothstep(.0,.03,abs(q.x)))*step(q.y,.12)*.7); if(!gl_FrontFacing) c*=vec3(.95,.84,.92);
      gl_FragColor=vec4(c*mix(uTint,vec3(1.),.3),1.); }` }));

  return { group: world, petals };
}

/* The giant phone across the road. Its screen is the launch screen in two sliding
   halves; behind them is a window onto the next scene (drawn separately). */
export function buildGate(U, portal, icon) {
  const gate = new THREE.Group(), W = 5.7, H = 11.9, r = 0.92, rim = 0.17;
  const rr = (w, h, q) => { const s = new THREE.Shape(), x = -w / 2, y = -h / 2; s.moveTo(x + q, y); s.lineTo(x + w - q, y); s.quadraticCurveTo(x + w, y, x + w, y + q); s.lineTo(x + w, y + h - q); s.quadraticCurveTo(x + w, y + h, x + w - q, y + h); s.lineTo(x + q, y + h); s.quadraticCurveTo(x, y + h, x, y + h - q); s.lineTo(x, y + q); s.quadraticCurveTo(x, y, x + q, y); return s; };
  const frame = rr(W, H, r); frame.holes.push(rr(W - rim * 2, H - rim * 2, r - rim * 0.8));
  const body = new THREE.ExtrudeGeometry(frame, { depth: 0.62, bevelEnabled: true, bevelSize: 0.05, bevelThickness: 0.05, bevelSegments: 3, curveSegments: 20 });
  const shade = new THREE.ShaderMaterial({ side: THREE.DoubleSide, uniforms: U, vertexShader: 'varying vec3 n; void main(){ n=normalize(mat3(modelMatrix)*normal); gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.); }', fragmentShader: 'uniform vec3 uTint; varying vec3 n; void main(){ vec3 c=vec3(.12,.1,.2); c=mix(c,vec3(.36,.38,.56),step(.35,abs(n.x)+max(n.y,0.)*.6)); c=mix(c,vec3(.86,.9,1.),step(.93,abs(n.x))*.55); gl_FragColor=vec4(c*uTint,1.); }' });
  gate.add(new THREE.Mesh(body, shade));
  gate.add(new THREE.Mesh(body, new THREE.ShaderMaterial({ side: THREE.BackSide, uniforms: U, vertexShader: 'void main(){ vec4 c=projectionMatrix*modelViewMatrix*vec4(position+normalize(normal)*.045,1.); gl_Position=c; }', fragmentShader: 'void main(){ gl_FragColor=vec4(.075,.05,.15,1.); }' })));
  for (const [x, y, h] of [[W / 2 + 0.06, 2.0, 1.5], [-W / 2 - 0.06, 2.6, 0.9], [-W / 2 - 0.06, 1.3, 0.9]]) { const b = new THREE.Mesh(new THREE.BoxGeometry(0.1, h, 0.3), shade); b.position.set(x, y, 0.31); gate.add(b); }

  const sg = new THREE.ShapeGeometry(rr(W - rim * 1.6, H - rim * 1.6, r - rim * 0.7), 20);
  const screen = new THREE.ShaderMaterial({
    side: THREE.DoubleSide, uniforms: { ...U, uPortal: { value: portal }, uDoor: { value: new THREE.CanvasTexture(paint.launchScreen(icon)) }, uOpen: { value: 0 } },
    vertexShader: `varying vec2 q; void main(){ q=position.xy/vec2(${W.toFixed(2)},${H.toFixed(2)})+.5; gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.); }`,
    fragmentShader: /* glsl */`uniform sampler2D uPortal,uDoor; uniform vec2 uRes; uniform float uOpen; varying vec2 q;
      void main(){ float side=q.x<.5?-1.:1.; float gap=uOpen*.52; vec3 c;
        if (abs(q.x-.5)>gap) { vec2 t=vec2(q.x-side*gap,q.y); c=texture2D(uDoor,t).rgb; c=mix(c,vec3(.1,.06,.16),(1.-smoothstep(.004,.012,abs(q.x-.5)-gap))*step(.001,uOpen)); }
        else c=texture2D(uPortal,gl_FragCoord.xy/uRes).rgb;
        vec2 i=abs((q-vec2(.5,.951))*vec2(${W.toFixed(2)},${H.toFixed(2)}))-vec2(.55,.0); float isl=length(max(i,0.)); if(isl<.19) c=vec3(.03,.02,.06);
        gl_FragColor=vec4(c,1.); }`,
  });
  const s = new THREE.Mesh(sg, screen); s.position.z = 0.3; gate.add(s);
  gate.userData = { screen, height: H };
  return gate;
}
