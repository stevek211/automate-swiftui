// The Supra: "TOON Japan : Toyota Supra MK4" by LePoint_BAT (CC BY 4.0, credit text in CREDITS.md),
// packed into model/supra.bin and drawn here as a cel: flat tones, hard reflections, ink outline.
// It faces -z, sits on y = 0 and is measured in metres.
import * as THREE from 'three';
import { canvas } from './paint.js';

const Z = (s) => s - 2.2; // metres back from the nose

async function loadParts() {
  const res = await fetch('model/supra.bin'); if (!res.ok) throw new Error('The car model did not load');
  const buf = await res.arrayBuffer(), n = new DataView(buf).getUint32(0, true), head = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 4, n)));
  let at = 4 + n; const take = (T, len) => { const a = new T(buf, at, len); at += a.byteLength; return a; };
  const parts = head.meshes.map((m) => {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(take(Int16Array, m.nv * 4), 4, true));
    g.setAttribute('normal', new THREE.BufferAttribute(take(Int8Array, m.nv * 4), 4, true));
    g.setAttribute('ink', new THREE.BufferAttribute(take(Int8Array, m.nv * 4), 4, true));
    g.setIndex(new THREE.BufferAttribute(take(m.wide ? Uint32Array : Uint16Array, m.ni), 1)); at += -at & 3;
    return { ...m, g };
  });
  return { parts, pivots: head.pivots, scale: head.scale };
}

// What each part of the model is made of. kind: 0 car paint, 1 flat colour, 2 glass, 3 lamp, 4 number plate.
const LOOKS = {
  Paint: { kind: 0, ink: 2.1 }, Windows: { kind: 2, col: '#17204a', ink: 1.2 }, Black: { kind: 1, col: '#241d3a', ink: 1.4 }, Interior: { kind: 1, col: '#150f26' },
  Chrome: { kind: 1, col: '#aeb6dc' }, Licence_Plate: { kind: 4 }, Red_Lights: { kind: 3, col: '#ff2436' }, White_Lights: { kind: 3, col: '#fffbe6' }, Orange_Lights: { kind: 3, col: '#ff9d2e' },
  Tire: { kind: 1, col: '#1c172a', ink: 1.6 }, Rims: { kind: 1, col: '#d5dbf4', ink: 1 }, Disk: { kind: 1, col: '#575d85' }, Caliper: { kind: 1, col: '#e4141f' },
};

let plate; // REEVVV, front and back
function plateArt() {
  if (plate) return plate;
  const [c, g] = canvas(512, 288); g.fillStyle = '#fdfdf6'; g.fillRect(0, 0, 512, 288); g.strokeStyle = '#227770'; g.lineWidth = 9; g.strokeRect(14, 14, 484, 260);
  g.fillStyle = '#227770'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.font = '92px Audiowide, sans-serif'; g.fillText('REEVVV', 256, 152);
  plate = new THREE.CanvasTexture(c); plate.anisotropy = 8; return plate;
}

function celMaterial(U, { kind, col = '#fff' }, scale) {
  return new THREE.ShaderMaterial({
    side: THREE.DoubleSide, uniforms: { ...U, uCol: { value: new THREE.Color(col) }, uScale: { value: scale }, uPlate: { value: kind === 4 ? plateArt() : null } }, defines: { KIND: kind },
    vertexShader: /* glsl */`
      uniform float uScale; varying vec3 vN, vW, vO, vE;
      void main() { vO = position * uScale; vE = vO - (inverse(modelMatrix) * vec4(cameraPosition, 1.)).xyz; vN = normalize(mat3(modelMatrix) * normal);
        vec4 w = modelMatrix * vec4(vO, 1.); vW = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }`,
    fragmentShader: /* glsl */`
      uniform sampler2D uPlate; uniform vec3 uCol, uPaint, uSun, uTint, uSkyTop, uSkyLow; uniform float uDist, uLamp, uNight;
      varying vec3 vN, vW, vO, vE;
      float cel(float e, float x) { float w = fwidth(x) * .8 + .004; return smoothstep(e - w, e + w, x); }
      #if KIND == 3
      // One round lamp set back behind the headlamp glass: follow the eye through the glass to the plane it sits on.
      // Gives where we hit it, in lamp radii from its middle.
      vec2 bowl(vec3 o, vec3 e, vec3 mid, float r) {
        vec3 n = normalize(vec3(.2, .34, -1.)), x = normalize(cross(n, vec3(0., 1., 0.))), y = cross(x, n);
        vec3 h = o + e * (dot(mid - o, n) / min(dot(e, n), -.12)) - mid; return vec2(dot(h, x), dot(h, y)) / r;
      }
      // Small projector: chrome ring, dark barrel, glass ball
      vec3 projector(vec3 c, vec2 q, float on) {
        float r = length(q); vec3 chrome = mix(vec3(.6, .64, .84), vec3(1.), cel(.1, q.y + q.x * .4));
        c = mix(c, vec3(.07, .055, .14), 1. - cel(1.12, r)); c = mix(c, chrome, 1. - cel(1., r)); c = mix(c, vec3(.1, .09, .2), 1. - cel(.76, r));
        vec3 ball = mix(vec3(.2, .24, .45), vec3(.4, .5, .78), cel(.05, -q.y - q.x * .3));
        ball = mix(ball, vec3(.95, .98, 1.), 1. - cel(.17, length(q - vec2(-.2, .24))));
        return mix(c, mix(ball, vec3(1., .97, .84), on), 1. - cel(.62, r));
      }
      #endif
      void main() {
        vec3 V = normalize(cameraPosition - vW), N = normalize(vN); if (dot(N, V) < 0.) N = -N;
        float d = dot(N, uSun), nv = max(dot(N, V), 0.); vec3 R = reflect(-V, N), c;
        #if KIND == 0
          float luma = dot(uPaint, vec3(.3, .59, .11));
          // Three flat tones; shadows lean violet the way painted cels do.
          vec3 dark = uPaint * mix(vec3(.5, .34, .56), vec3(.6, .63, .84), luma) + vec3(.02, .0, .05);
          vec3 lite = mix(uPaint, vec3(1., .96, .9), mix(.2, .5, luma));
          c = mix(dark, uPaint, cel(.08, d)); c = mix(c, lite, cel(.7, d) * .75);
          // Road and sky mirrored in the paint, with hard edges
          c = mix(c, dark, (1. - cel(-.12, R.y)) * .4);
          float run = sin(vO.z * 2.1 + uDist * .32) + sin(vO.z * 3.9 + uDist * .41 + 1.3);
          c = mix(c, mix(uPaint, uSkyLow, .5), cel(1.05, run) * cel(.3, R.y) * .38);
          c = mix(c, vec3(1.), cel(.965, dot(R, uSun)) * .95);
          c = mix(c, mix(uSkyLow, vec3(1.), .4), cel(.8, 1. - nv) * .5 * cel(.12, N.y)); // rim light, upper edges only
          c *= mix(uTint, vec3(.98, .84, 1.), uNight * .55); // street light keeps the paint alive at night
        #elif KIND == 1
          c = mix(uCol, uCol * vec3(.62, .6, .8), 1. - cel(.05, d)) * uTint;
        #elif KIND == 2
          c = mix(uCol, uSkyTop, smoothstep(.0, .75, R.y) * .65);
          float g = fract((vO.x * .55 + vO.z * .8 + vO.y) * .9 + uDist * .018);
          c = mix(c, uSkyLow, (cel(.38, g) - cel(.5, g) + cel(.56, g) - cel(.6, g)) * .55 * smoothstep(-.1, .4, R.y));
          c *= mix(uTint, vec3(1.), .4);
        #elif KIND == 3
          c = uCol; float ax = abs(vO.x);
          if (vO.z > 1.9 && ax > .17 && vO.y > .7) { // the four round tail lamps, in their dark housing
            float r = length(vec2((fract((ax - .2275) / .1005) - .5) * .1005, vO.y - .787)), n = floor((ax - .2275) / .1005);
            vec3 on = n < .5 ? vec3(1., .93, .9) : n > 2.5 ? vec3(1., .5, .16) : uCol;
            c = mix(vec3(.3, .03, .1), on, 1. - cel(.0455, r)); c = mix(c, mix(on, vec3(1.), .45), 1. - cel(.02, r));
            if (n < .5 || n > 2.5) c *= 1. - uLamp * .5; // reversing and turn lamps are off at night
            if (n < 0. || n > 3.5) c = vec3(.3, .03, .1);
          } else if (vO.z < -1.75 && vO.y > .48) { // headlamps: smoked housing under clear glass, a big reflector inboard and two projectors stepping out
            vec3 o = vec3(ax, vO.yz), e = vec3(vE.x * sign(vO.x), vE.yz);
            vec2 a = bowl(o, e, vec3(.437, .58, -1.965), .068), b = bowl(o, e, vec3(.56, .572, -1.93), .046), s = bowl(o, e, vec3(.655, .562, -1.875), .037);
            c = mix(vec3(.16, .145, .28), vec3(.27, .26, .43), cel(.03, .545 - vO.y - (ax - .5) * .05)); // lighter shelf along the bottom
            float r = length(a), w = atan(a.y, a.x);
            c = mix(c, vec3(.07, .055, .14), 1. - cel(1.1, r)); c = mix(c, vec3(.93, .95, 1.), 1. - cel(1., r));
            vec3 cut = mix(vec3(.6, .66, .86), vec3(.86, .9, 1.), cel(.1, a.y + a.x * .5)); // lit from above, like a bowl
            cut = mix(cut, vec3(.42, .46, .68), cel(.45, sin(w * 7. + .6) * .6 + sin(w * 4. - r * 3.) * .5) * cel(.36, r)); // uneven cut-glass facets
            c = mix(c, mix(cut, vec3(1., .97, .84), uLamp * .8), 1. - cel(.9, r));
            c = mix(c, mix(vec3(.2, .19, .36), vec3(1.), uLamp), 1. - cel(.27, r)); c = mix(c, vec3(1.), 1. - cel(.13, r));
            c = projector(c, b, uLamp); c = projector(c, s, uLamp);
            c = mix(c, vec3(.75, .84, 1.), cel(.632, vO.y + (ax - .5) * .06) * .55 * (1. - uLamp * .6)); // sky along the top of the glass
          }
          c *= mix(uTint, vec3(1.25), uLamp);
        #else
          vec2 q = vO.z > 0. ? vec2((vO.x + .141) / .285, (vO.y - .495) / .16) : vec2((.135 - vO.x) / .278, (vO.y - .276) / .148);
          c = texture2D(uPlate, clamp(q, 0., 1.)).rgb * mix(uTint, vec3(.9), uNight * .4);
        #endif
        gl_FragColor = vec4(c, 1.);
      }`,
  });
}

// The ink line: the same shape swollen by a pixel or two, seen from the inside.
function inkMaterial(U, scale, px) {
  return new THREE.ShaderMaterial({
    side: THREE.BackSide, uniforms: { ...U, uPx: { value: px }, uScale: { value: scale } },
    vertexShader: /* glsl */`
      attribute vec3 ink; uniform vec2 uRes; uniform float uPx, uScale;
      void main() { vec4 c = projectionMatrix * modelViewMatrix * vec4(position * uScale, 1.);
        vec2 n = (projectionMatrix * vec4(normalize(normalMatrix * ink), 0.)).xy; n *= uRes; n /= max(length(n), uRes.y * .9); // panels facing us stay put, only edges swell
        c.xy += n / uRes * 2. * uPx * c.w * clamp(9. / c.w, .35, 1.6); c.z += .0004 * c.w; gl_Position = c; }`,
    fragmentShader: 'void main() { gl_FragColor = vec4(.075, .05, .15, 1.); }',
  });
}

export async function buildCar(U) {
  const { parts, pivots, scale } = await loadParts();
  const car = new THREE.Group(), shell = new THREE.Group(); car.add(shell);

  // Wheels turn on their own axles; the calipers stay put
  const wheels = {};
  for (const k in pivots) { const w = new THREE.Group(), spin = new THREE.Group(); w.position.set(...pivots[k]); w.add(spin); car.add(w); wheels[k] = { w, spin }; }
  for (const { part, mat, g } of parts) {
    const look = LOOKS[mat], home = part === 'body' ? shell : mat === 'Caliper' ? wheels[part].w : wheels[part].spin;
    const add = (m) => { const mesh = new THREE.Mesh(g, m); mesh.frustumCulled = false; mesh.name = mat; home.add(mesh); };
    add(celMaterial(U, look, scale)); if (look.ink) add(inkMaterial(U, scale, look.ink));
  }

  // Contact shadow
  const shadow = new THREE.Mesh(new THREE.PlaneGeometry(2.64, 5.25), new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: U,
    vertexShader: 'varying vec2 p;void main(){p=uv*2.-1.;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: 'varying vec2 p;void main(){vec2 q=max(abs(p)-vec2(.5,.62),0.)/vec2(.32,.24);float a=1.-smoothstep(.55,.8,length(q));gl_FragColor=vec4(.09,.06,.22,a*.72);}' }));
  shadow.rotation.x = -Math.PI / 2; shadow.position.y = 0.012; shadow.renderOrder = 1; car.add(shadow);

  // Lamp glow for dusk and night
  const glowTex = (() => { const [c, g] = canvas(128, 128), r = g.createRadialGradient(64, 64, 2, 64, 64, 64); r.addColorStop(0, 'rgba(255,255,255,1)'); r.addColorStop(0.25, 'rgba(255,255,255,.45)'); r.addColorStop(1, 'rgba(255,255,255,0)'); g.fillStyle = r; g.fillRect(0, 0, 128, 128); return new THREE.CanvasTexture(c); })();
  const glows = [];
  const glow = (x, y, s, size, col) => { const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, color: col, blending: THREE.AdditiveBlending, transparent: true, depthWrite: false })); sp.position.set(x, y, Z(s)); sp.scale.setScalar(size); shell.add(sp); glows.push(sp); };
  for (const m of [-1, 1]) { glow(m * 0.5, 0.787, 4.46, 0.85, '#ff2436'); glow(m * 0.34, 0.787, 4.48, 0.6, '#ff2436'); glow(m * 0.56, 0.57, 0.05, 1.1, '#ffeeb8'); }
  const beam = new THREE.Mesh(new THREE.PlaneGeometry(7, 22), new THREE.ShaderMaterial({ transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: U,
    vertexShader: 'varying vec2 p;void main(){p=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: 'uniform float uLamp;varying vec2 p;void main(){float w=.1+p.y*.36;float a=(1.-smoothstep(w*.7,w,abs(p.x-.5)))*pow(1.-p.y,1.3);gl_FragColor=vec4(vec3(1.,.9,.62)*a*.55*uLamp,1.);}' }));
  beam.rotation.x = -Math.PI / 2; beam.position.set(0, 0.02, Z(0) - 11); car.add(beam);

  return {
    group: car, rear: { x: 0.77, z: pivots.rear[2] },
    update(dt, speed, lamp, sway, time, slide = 0) { // slide: how far the car points away from where it is going, in radians
      const turn = Math.min(speed / 0.32, 26) * dt;
      for (const k in wheels) { wheels[k].spin.rotation.x -= turn; if (k !== 'rear') wheels[k].w.rotation.y = -sway * 2.2 - Math.max(-0.6, Math.min(0.6, slide * 0.85)); } // steer into the slide
      shell.position.y = Math.sin(time * 17) * 0.0035 * Math.min(1, speed / 20) + Math.sin(time * 2.3) * 0.006;
      shell.rotation.z = -sway * 0.35 - slide * 0.075; shell.rotation.x = -0.006 + Math.abs(slide) * 0.018;
      for (const g of glows) g.material.opacity = lamp * 0.9;
    },
  };
}
