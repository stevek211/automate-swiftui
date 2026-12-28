import * as THREE from 'three';
import { buildCar } from './car.js';
import { layRoad, along, turned } from './road.js';
import { driftAt, cornerAt, buildDrift } from './drift.js';
import { buildWorld, buildGate, makeUniforms, setMood, MOODS } from './world.js';

THREE.ColorManagement.enabled = false; // colours are painted, not simulated

const $ = (s) => document.querySelector(s), $$ = (s) => [...document.querySelectorAll(s)];
const root = document.documentElement;
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const ramp = (v, a, b) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
const mix = (a, b, t) => a + (b - a) * t;

/* ---------- Page: works with or without the 3D scene ---------- */

const scenes = $$('[data-scene]');
let tops = [];
const measure = () => { tops = scenes.map((s) => s.offsetTop); tops.push(document.body.scrollHeight - innerHeight); };
// Set by where you are, not which way you are going, so scrolling back up plays it in reverse.
// inside = the car is through the phone: "Open the app." goes before the first feature card (u 1.75) comes up.
const leave = () => { root.classList.toggle('moving', scrollY > 80); root.classList.toggle('inside', playhead(scrollY) > 1.58); };
addEventListener('scroll', leave, { passive: true }); leave();
// The down arrow: only for someone who has sat at the top for a while. 5 seconds at first, 2 once they have been down the page and back
let idle = 0, wait = 5000;
const hint = () => { root.classList.remove('hint'); clearTimeout(idle); if (scrollY > 80) wait = 2000; if (scrollY < 8 && root.classList.contains('ready')) idle = setTimeout(() => root.classList.add('hint'), wait); };
addEventListener('scroll', hint, { passive: true });
// Where we are in the film: 0 = hero, 1 = the gate, 2-6 = features, 7 = the end.
function playhead(y) {
  const n = scenes.length;
  for (let i = 0; i < n; i++) if (y < tops[i + 1] || i === n - 1) return i + clamp((y - tops[i]) / Math.max(1, tops[i + 1] - tops[i]));
  return n;
}

// The menu drives there instead of jumping: pull away, ease off for the drift, pick up again past the features, roll to a stop.
// Any scroll, tap or key hands the wheel back. Reduced motion and browsers without the scene keep the plain jump.
function driveTo(id) {
  const goal = scenes.findIndex((s) => s.id === id), hands = new AbortController(), stop = () => hands.abort(), on = { passive: true, signal: hands.signal };
  const at = (u) => { const i = Math.floor(u); return tops[i] + (tops[i + 1] - tops[i]) * (u - i); };
  let u = playhead(scrollY), t = 0, last = performance.now();
  addEventListener('wheel', (e) => { if (Math.abs(e.deltaY) > 3) stop(); }, on);
  for (const e of ['touchstart', 'pointerdown', 'keydown']) addEventListener(e, stop, on);
  requestAnimationFrame(function step(now) {
    if (hands.signal.aborted) return;
    const dt = clamp((now - last) / 1000, 0, 0.05); last = now; t += dt;
    const drift = ramp(u, 0.8, 1.08) * (1 - ramp(u, 1.8, 1.95));
    u += Math.min((mix(0.8, 0.31, drift) + 0.3 * ramp(u, 2, 2.6)) * ramp(t, -0.1, 0.7), (goal - u) * 2.6) * dt;
    if (goal - u < 0.002) { stop(); scrollTo({ top: tops[goal], behavior: 'instant' }); location.hash = id; return; }
    scrollTo({ top: at(u), behavior: 'instant' }); requestAnimationFrame(step);
  });
}
for (const id of ['due', 'get']) $(`nav a[href="#${id}"]`).addEventListener('click', (e) => {
  if (calm || root.classList.contains('flat') || !root.classList.contains('ready') || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
  e.preventDefault(); driveTo(id);
});

// The odometer: five number wheels. The last rolls with the miles; each of the others turns over as the one after it passes 9.
const odo = $('#odo');
odo.setAttribute('role', 'img'); odo.innerHTML = '<span class="wheel"><b>0<br>1<br>2<br>3<br>4<br>5<br>6<br>7<br>8<br>9<br>0</b></span>'.repeat(5);
const wheels = $$('.wheel b').reverse();
let miles = -1, said = -1;
function setOdo(u, dt) {
  const goal = Math.round(mix(47230, 50000, clamp((u - 0.05) / 6.95))), was = miles;
  miles = !dt || calm || miles < 0 || Math.abs(goal - miles) < 0.01 ? goal : mix(miles, goal, 1 - Math.exp(-dt * 7));
  if (goal !== said) { said = goal; odo.setAttribute('aria-label', goal.toLocaleString('en-US')); }
  if (miles === was) return;
  wheels.forEach((w, p) => {
    const size = 10 ** p, turn = p ? Math.floor(miles / size) % 10 + Math.max(0, miles % size - (size - 1)) : miles % 10;
    w.style.transform = `translateY(${(-turn * 1.5).toFixed(3)}em)`;
    w.classList.toggle('spin', miles !== goal && was >= 0 && Math.abs(miles - was) / size > 0.45);
  });
}
const phones = $$('.phone');
function setPhones() {
  for (const p of phones) {
    const box = p.parentElement.getBoundingClientRect(); if (box.bottom < -200 || box.top > innerHeight + 400) continue;
    const t = clamp((box.top + box.height / 2 - innerHeight / 2) / innerHeight, -1, 1), side = +p.dataset.side;
    p.style.transform = calm ? '' : `perspective(1500px) translateY(${(t * 8).toFixed(2)}%) rotateY(${(side * (-13 + t * 16)).toFixed(2)}deg) rotateX(${(t * 9).toFixed(2)}deg) rotateZ(${(side * (2 + t * 5)).toFixed(2)}deg)`;
  }
}

/* ---------- The film ---------- */

// Camera marks. ang: 0 = behind the car, 90 = its right side, 180 = in front.
// shift moves the car across the page so words and phone have room: [wide], [narrow].
const MARKS = [
  { u: 0, ang: -25, r: 7.0, h: 1.2, look: [0, 0.72, -0.2], fov: 42, w: [0.17, -0.2], n: [0.03, -0.24] },
  { u: 0.55, ang: -10, r: 7.6, h: 1.75, look: [0, 1.1, -3], fov: 46, w: [-0.03, -0.1], n: [0, -0.12] },
  { u: 1.0, ang: 0, r: 8.6, h: 1.9, look: [0, 2.6, -10], fov: 50, w: [0, 0], n: [0, 0] },
  { u: 1.8, ang: 0, r: 7.2, h: 1.7, look: [0, 1.7, -8], fov: 54, w: [0, 0], n: [0, 0] },
  { u: 2.4, ang: -34, r: 8.2, h: 1.3, look: [0, 0.7, 0], fov: 42, w: [0.04, -0.2], n: [0, -0.24] },
  { u: 3.4, ang: -88, r: 7.4, h: 1.0, look: [0, 0.75, 0], fov: 40, w: [0.02, -0.16], n: [0, -0.26] },
  { u: 4.4, ang: -148, r: 7.0, h: 0.95, look: [0, 0.65, 0], fov: 40, w: [0.02, -0.15], n: [0, -0.26] },
  { u: 5.4, ang: -205, r: 7.4, h: 2.7, look: [0, 0.5, 0], fov: 42, w: [0.0, -0.13], n: [0, -0.24] },
  { u: 6.4, ang: -325, r: 7.0, h: 1.15, look: [0, 0.75, -0.4], fov: 42, w: [0.02, -0.15], n: [0, -0.24] },
  { u: 7.3, ang: -360, r: 7.0, h: 1.25, look: [0, 1.0, -2], fov: 44, w: [0, -0.2], n: [0, -0.22] },
  { u: 8, ang: -360, r: 7.8, h: 1.5, look: [0, 1.3, -4], fov: 46, w: [0, -0.2], n: [0, -0.22] },
];
function markAt(u, narrow) {
  let i = 0; while (i < MARKS.length - 2 && u > MARKS[i + 1].u) i++;
  const a = MARKS[i], b = MARKS[i + 1], t = ramp(u, a.u, b.u), k = narrow ? 'n' : 'w', m = {};
  for (const f of ['ang', 'r', 'h', 'fov']) m[f] = mix(a[f], b[f], t);
  m.look = a.look.map((v, j) => mix(v, b.look[j], t)); m.shift = a[k].map((v, j) => mix(v, b[k][j], t));
  if (narrow) { // step back so the car fits, but never into the hillside: there, widen the lens instead
    const far = m.r * 1.5, side = -Math.sin((m.ang * Math.PI) / 180) * far;
    m.r = side > 7.6 ? (far * 7.6) / side : far;
    m.fov = (Math.atan((Math.tan((m.fov * Math.PI) / 360) * far) / m.r) * 360) / Math.PI;
  }
  return m;
}

async function film() {
  const el = $('#film');
  const renderer = new THREE.WebGLRenderer({ canvas: el, antialias: true, powerPreference: 'high-performance' });
  renderer.outputColorSpace = THREE.LinearSRGBColorSpace;
  const icon = await new Promise((ok) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => ok(null); i.src = 'img/icon.png'; });
  await Promise.race([Promise.all(['92px Audiowide', '64px "Dela Gothic One"'].map((f) => document.fonts.load(f, 'REEVVVレヴ'))), new Promise((r) => setTimeout(r, 2500))]);

  const U = makeUniforms(), scene = new THREE.Scene(), camera = new THREE.PerspectiveCamera(42, 1, 0.1, 4000);
  const pause = () => new Promise((r) => setTimeout(r)); // let the loader breathe between paintings
  const progress = (v) => root.style.setProperty('--load', v);
  progress(0.25); await pause();
  const world = buildWorld(U); scene.add(world.group); progress(0.7); await pause();
  const car = await buildCar(U); scene.add(car.group); const drift = buildDrift(U, car.rear); scene.add(drift.group); progress(0.85); await pause();
  const portal = new THREE.WebGLRenderTarget(4, 4, { samples: 2 });
  const gate = buildGate(U, portal.texture, icon); gate.visible = false; scene.add(gate);

  // Manga speed lines, drawn straight onto the frame
  const uLines = { value: 0 };
  const lines = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), new THREE.ShaderMaterial({
    transparent: true, depthTest: false, depthWrite: false, uniforms: { uTime: U.uTime, uRes: U.uRes, uLines },
    vertexShader: 'varying vec2 q; void main(){ q=position.xy; gl_Position=vec4(position.xy,0.,1.); }',
    fragmentShader: `uniform float uTime,uLines; uniform vec2 uRes; varying vec2 q; float h(float n){return fract(sin(n*127.1)*43758.5);}
      void main(){ vec2 p=q*vec2(uRes.x/uRes.y,1.)*.8; float r=length(p), a=atan(p.y,p.x)*46.; float f=floor(uTime*16.); float k=h(floor(a)+f*7.); float e=abs(fract(a)-.5);
        float from=mix(1.45,.5,uLines)+k*.5; float w=step(.5,h(floor(a)*3.1+f))*smoothstep(from,from+.55,r)*.5; float on=smoothstep(w+.02,w-.02,e)*step(.01,w); gl_FragColor=vec4(1.,1.,1.,on*uLines*.9); }`,
  })); lines.frustumCulled = false; lines.renderOrder = 99; scene.add(lines);

  let W = 0, H = 0, narrow = false;
  const size = () => {
    W = el.clientWidth || innerWidth; H = el.clientHeight || innerHeight; narrow = W / H < 0.95;
    renderer.setPixelRatio(Math.min(devicePixelRatio, narrow ? 2 : 1.6)); renderer.setSize(W, H, false);
    renderer.getDrawingBufferSize(U.uRes.value); portal.setSize(U.uRes.value.x, U.uRes.value.y); camera.aspect = W / H; measure();
  };
  addEventListener('resize', size); new ResizeObserver(measure).observe(document.body); size();

  let time = 0, dist = 0, intro = calm || scrollY > 60 ? 99 : 0, u = playhead(scrollY), lastY = scrollY, boost = 0, sway = 0;
  const RUN = 1.35, SETTLE = 2.1; // the fly-by, then the swing round behind the car

  function frame(dt) {
    time += dt; if (intro < 90) intro += dt;
    const y = scrollY; if (y > 60 && intro < 90) { intro = 99; root.classList.add('titles'); }
    const vel = Math.abs(y - lastY) / Math.max(dt, 0.008) / Math.max(H, 1); lastY = y;
    boost = mix(boost, calm ? 0 : clamp(vel * 0.5), 1 - Math.exp(-dt * 5));
    u = mix(u, playhead(y), calm ? 1 : 1 - Math.exp(-dt * 9));
    const flyby = intro < RUN + 0.5, speed = calm ? 5 : flyby ? 62 : 27 + boost * 40;
    dist += speed * dt;
    U.uDist.value = dist; U.uTime.value = time;
    const wander = Math.sin(dist * 0.0052) * (1 - ramp(u, 0.35, 0.8) * (1 - ramp(u, 2, 2.4)));
    const wind = flyby ? 0 : wander * ramp(intro, RUN, RUN + 3); sway = wind * 0.035;
    car.group.rotation.y = -sway * 1.4 + (calm ? 0 : Math.sin(time * 0.9) * 0.012); car.group.position.x = calm ? 0 : Math.sin(time * 0.5) * 0.12 * (1 - ramp(u, 0.8, 1.1) * (1 - ramp(u, 1.8, 2.2)));
    // The bay road turns right where the phone stands, then runs straight again
    const gateZ = mix(-210, 11, 1 - Math.pow(1 - clamp((u - 0.6) / 1.12), 1.7)), corner = cornerAt(u, -gateZ, narrow); if (calm) corner.k = 0;
    layRoad(corner, wind); U.uRoad.value.needsUpdate = true; U.uTurn.value = turned(corner) * 0.34; // the horizon swings by, then drifts home while the camera circles the car
    // Sideways through the phone, with small corrections so a held slide still feels alive
    const d = calm ? { yaw: 0, x: 0, smoke: 0 } : driftAt(u), slide = d.yaw + d.smoke * (Math.sin(time * 5.3) * 0.022 + Math.sin(time * 9.1) * 0.01);
    car.group.rotation.y += slide; car.group.position.x += d.x * (narrow ? 0.25 : 1); drift.update(car.group, d.smoke, dist);

    // Camera
    const m = markAt(u, narrow); let ang = (m.ang * Math.PI) / 180, r = m.r, h = m.h, look = m.look, fov = m.fov + boost * 7, sh = m.shift, px, pz;
    if (intro < RUN) { px = -3.0; pz = mix(-84, -3.4, intro / RUN); h = 0.62; look = [0, 0.7, 0]; fov = 34; sh = [0, 0]; } else {
      if (intro < RUN + SETTLE) { const k = 1 - Math.pow(1 - (intro - RUN) / SETTLE, 3); ang = mix((-138.6 * Math.PI) / 180, ang, k); r = mix(4.53, r, k); h = mix(0.62, h, k); look = look.map((v, i) => mix([0, 0.7, 0][i], v, k)); fov = mix(34, fov, k); sh = sh.map((v) => v * k); }
      px = Math.sin(ang) * r; pz = Math.cos(ang) * r;
    }
    const shake = calm ? 0 : (intro < 2 ? 0.02 : 0.004 + boost * 0.012 + d.smoke * 0.008);
    camera.position.set(px + Math.sin(time * 31) * shake, h + Math.sin(time * 37 + 1) * shake, pz);
    const into = along(45).x / 45; // the eye leads into the corner
    camera.lookAt(look[0] + into * (pz - look[2]) * 0.45, look[1], look[2]); camera.rotateZ(slide * 0.06); camera.fov = fov; // lean with the car
    camera.setViewOffset(W, H, sh[0] * W, sh[1] * H, W, H);

    // The gate comes down the road, opens, and we drive through into evening
    const g = ramp(u, 0.6, 1.72), gz = gateZ, through = gz > pz - 0.4 || u > 1.72;
    gate.visible = u > 0.6 && !through;
    if (gate.visible) {
      const far = Math.max(0, -gz - 14), spot = along(-gz); gate.rotation.y = -spot.h; gate.position.set(spot.x, 5.72 - far * far * 0.00006 + ramp(-gz, 60, 200) * 26, spot.z); gate.rotation.z = ramp(-gz, 40, 170) * 0.1;
      gate.userData.screen.uniforms.uOpen.value = ramp(gz, -19, -3.5); // shut, logo showing, until the car is a few lengths away; clear of the frame as the nose goes in
    }
    const night = ramp(u, 4.5, 5.7); const mood = () => (through ? setMood(U, MOODS.sunset, MOODS.night, night) : setMood(U, MOODS.day, MOODS.sunset, g * 0.12));
    lines.visible = uLines.value > 0.02; const rush = ramp(gz, -45, -5) * (through ? 1 - ramp(u, 1.72, 2.1) : 1) * (u > 0.6 ? 1 : 0);
    uLines.value = calm ? 0 : Math.max(intro < 2.6 ? ramp(intro, 0.35, 1) * (1 - ramp(intro, 1.5, 2.5)) : 0, boost * 0.75, rush * 0.8);

    mood(); car.update(dt, speed, U.uLamp.value, sway, time, slide);
    if (gate.visible && gate.userData.screen.uniforms.uOpen.value > 0) {
      gate.visible = false; const l = lines.visible; lines.visible = false;
      setMood(U, MOODS.sunset, MOODS.night, 0); renderer.setRenderTarget(portal); renderer.render(scene, camera); renderer.setRenderTarget(null);
      gate.visible = true; lines.visible = l; mood();
    }
    renderer.render(scene, camera);
    setOdo(u, dt); setPhones();
    root.classList.toggle('sfx-pass', intro > 0.95 && intro < 2.2); if (intro > 2.1) root.classList.add('titles');
    root.classList.toggle('sfx-gate', u > 0.95 && gz > -75 && gz < -19); root.classList.toggle('sfx-open', gz >= -19 && u < 1.72);
  }

  frame(0.001); progress(1); await new Promise((r) => setTimeout(r, calm ? 0 : 350));
  root.classList.add('ready'); if (intro > 90) root.classList.add('titles'); hint();
  let last = performance.now();
  renderer.setAnimationLoop((now) => { const dt = Math.min(0.05, (now - last) / 1000); last = now; if (!document.hidden && dt > 0) frame(dt); });
  // For checking single frames by hand: reevvv.at(3.4)
  window.reevvv = { frame, renderer, scene, camera, car, U, tops: () => tops, at(v, s = 40) { intro = 99; const i = Math.floor(v); scrollTo(0, tops[i] + (tops[i + 1] - tops[i]) * (v - i)); for (let k = 0; k < s; k++) frame(0.04); }, intro(t) { intro = 0; while (intro < t) frame(1 / 60); } };
}

measure(); leave();
film().catch((e) => {
  console.error(e); root.classList.add('ready', 'titles', 'flat'); hint();
  const still = () => { setOdo(playhead(scrollY)); setPhones(); }; addEventListener('scroll', still, { passive: true }); addEventListener('resize', () => { measure(); still(); }); still();
});
