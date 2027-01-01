// Puts the pictures compare.ts made on one page, with everything inside the file:  node page.mjs
import { execFileSync } from "node:child_process";
import { tmpdir } from "node:os";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
const NOTES = { // written by Claude after looking at each set, 2026-12-31
  "accord-45": "Little change. The new blue is a bit more saturated.",
  "accord-0": "Better. The shading is flatter and the glass is now dark, like the style examples. The glass took a fix-up.",
  "f150-2024-45": "Little change; it was already good. The new one has tire lettering, which the prompt should rule out.",
  "f150-2024-0": "Better. The mirrors are now chrome, as in the reference photo, and the glass is dark.",
  "corolla-45": "Slightly worse. The silver came out darker and the headlights slimmer than in the reference photo.",
  "corolla-0": "Better. Flatter shading, and dark glass after a fix-up.",
  "m240i-45": "Little change; it was already right.",
  "m240i-0": "Slightly better. Darker glass and flatter color, though the rear window still shows faintly.",
  "m2cs-45": "Little change. The badge is still not readable.",
  "m2cs-0": "Mixed. The M2 CS badge is right and the glass is dark after a fix-up, but the roof is now too tall and the fix-up didn't lower it.",
  "f150-2018-45": "Little change. It gained side steps nobody asked for and lost the chrome door handles.",
  "f150-2018-0": "Much better. It now has the XLT headlights and chrome bumper, and a fix-up corrected the grille.",
};
const CARS = [["accord", "2023 Honda Accord EX", 1], ["f150-2024", "2024 Ford F-150 XLT", 1], ["corolla", "2025 Toyota Corolla LE", 1], ["m240i", "2023 BMW M240i"], ["m2cs", "2020 BMW M2 CS"], ["f150-2018", "2018 Ford F-150 XLT"]];
/// AVIF, about a tenth of the size and still transparent. The full PNGs stay in out/.
const img = (id) => {
  const small = `${tmpdir()}/${id}.avif`;
  execFileSync("sips", ["-s", "format", "avif", "-s", "formatOptions", "85", `out/${id}.png`, "--out", small], { stdio: "ignore" });
  return `data:image/avif;base64,${readFileSync(small).toString("base64")}`;
};
const read = (id) => JSON.parse(readFileSync(`out/${id}.json`));
/// "now" is the v3 picture, or its fix-up if it had one, with the time and cost of both.
const log = (id) => {
  if (!id.endsWith("-now")) return { ...read(id), file: id };
  const first = id.replace(/now$/, "v3"), fix = first + "fix", a = read(first);
  if (!existsSync(`out/${fix}.json`)) return { ...a, maker: "now", file: first };
  const b = read(fix);
  return { ...b, maker: "now", file: fix, fixed: true, dollars: a.dollars + b.dollars, seconds: a.seconds + b.seconds };
};
const name = { openai: "OpenAI", gemini: "Gemini before", now: "Gemini now" };
const cents = (d) => `${(d * 100).toFixed(1)}¢`;
const logs = CARS.flatMap(([c]) => [45, 0].flatMap((a) => ["openai", "gemini", "now"].map((m) => log(`${c}-${a}-${m}`))));
const avg = (a, m, k) => { const x = logs.filter((l) => l.angle === a && l.maker === m); return x.reduce((s, l) => s + l[k], 0) / x.length; };
const failed = (l) => ["body_style", "door_count", "color", "view", "whole_car", "undistorted"].some((k) => l.checks[k] === "no");
const row = (label, f) => `<tr><th>${label}</th><td>${f("openai")}</td><td>${f("gemini")}</td><td>${f("now")}</td></tr>`;
const figure = (c, a, m, title) => { const l = log(`${c}-${a}-${m}`);
  return `<figure><button aria-label="${name[m]}, ${title}: show larger"><img class="a${a}" src="${img(l.file)}" alt="${title} by ${name[m]}"></button><figcaption><b>${name[m]}</b> ${l.seconds} s, ${cents(l.dollars)}${l.fixed ? " · with a fix-up" : ""}${failed(l) ? " · <em>failed the app's check</em>" : ""}</figcaption></figure>`; };
writeFileSync("out/comparison-round-1.html", `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Car pictures: improving Gemini</title>
<style>
:root{--bg:#fff;--card:#f2f2f4;--ink:#17181a;--soft:#5d6168;--line:#dcdde1}
.dark{--bg:#121315;--card:#212327;--ink:#f2f2f3;--soft:#a5a9b0;--line:#34373c}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:1600px;margin:auto;padding:32px 24px 80px}h1{font-size:30px;line-height:1.2;margin:0 0 8px}h2{font-size:22px;margin:56px 0 0}p{max-width:72ch;margin:8px 0}
.soft,figcaption{color:var(--soft)}figcaption b{color:var(--ink);margin-right:6px}em{font-style:normal;color:#c2410c}.dark em{color:#fb923c}
nav{position:sticky;top:0;z-index:2;background:var(--bg);border-bottom:1px solid var(--line);padding:12px 0;margin:20px 0;display:flex;gap:20px;flex-wrap:wrap}
table{border-collapse:collapse;margin:20px 0}th,td{text-align:left;padding:8px 28px 8px 0;border-bottom:1px solid var(--line);font-weight:400}thead th{font-weight:600}td{font-variant-numeric:tabular-nums}
.pair{display:grid;grid-template-columns:repeat(3,1fr);gap:16px;margin:20px 0 8px}figure{margin:0;min-width:0}
figure button{all:unset;box-sizing:border-box;cursor:zoom-in;display:grid;place-items:center;width:100%;background:var(--card);border-radius:12px;overflow:hidden}figure button:focus-visible{outline:3px solid #2563eb}
figure img{display:block;width:100%}figure img.a0{max-width:560px}figcaption{margin-top:8px;font-size:14px}
.phone figure img.a45{width:390px;max-width:100%}.phone figure img.a0{width:150px}.phone figure button{padding:16px}
dialog{border:0;padding:0;background:var(--card);max-width:98vw;max-height:98vh;cursor:zoom-out}dialog img{display:block;max-width:98vw;max-height:98vh}dialog::backdrop{background:#000b}
@media(max-width:640px){main{padding:24px 12px}.pair{gap:8px}.phone .pair{grid-template-columns:1fr}.phone figure button{padding:0}}
</style><main>
<h1>Car pictures: improving Gemini</h1>
<p>Six cars. The first two columns use the app's prompts; the third uses a prompt written for Gemini, facts about each car, and a fix-up on four Garage pictures. Click a picture to enlarge it.</p>
<table><thead><tr><th>Average per picture</th><th>OpenAI<br><span class="soft">gpt-image-2.6-sunburst, high</span></th><th>Gemini before<br><span class="soft">nano-banana-3, OpenAI's prompt</span></th><th>Gemini now<br><span class="soft">own prompt, car facts, fix-ups</span></th></tr></thead><tbody>
${row("Home, cost", (m) => cents(avg(45, m, "dollars")))}${row("Garage, cost", (m) => cents(avg(0, m, "dollars")))}${row("Both, for one car", (m) => cents(avg(45, m, "dollars") + avg(0, m, "dollars")))}
${row("Home, time", (m) => `${Math.round(avg(45, m, "seconds"))} s`)}${row("Garage, time", (m) => `${Math.round(avg(0, m, "seconds"))} s`)}${row("Failed the app's check", (m) => `${logs.filter((l) => l.maker === m && failed(l)).length} of 12`)}</tbody></table>
<p class="soft">Gemini's costs are worked out from its token counts and Google's listed prices. The notes compare Gemini before and now, and are Claude's opinion. Where there is no reference photo, they rest on general knowledge of the car.</p>
<nav><label><input type="checkbox" id="phone"> About the size on a phone</label><label><input type="checkbox" id="dark"> Dark background</label></nav>
${CARS.map(([c, title, photos]) => `<section><h2>${title}</h2><p class="soft">${photos ? "Made with two reference photos" : "No reference photos, drawn from the model's memory"}</p>
${[45, 0].map((a) => `<div class="pair">${figure(c, a, "openai", title)}${figure(c, a, "gemini", title)}${figure(c, a, "now", title)}</div><p><b>${a ? "Home" : "Garage"}.</b> ${NOTES[`${c}-${a}`]}</p>`).join("")}</section>`).join("")}
</main><dialog><img alt=""></dialog><script>
for(const k of ["phone","dark"])document.getElementById(k).onchange=e=>document.body.classList.toggle(k,e.target.checked);
const d=document.querySelector("dialog");document.querySelectorAll("figure button").forEach(b=>b.onclick=()=>{d.firstChild.src=b.firstChild.src;d.firstChild.alt=b.firstChild.alt;d.showModal()});d.onclick=()=>d.close();
</script></html>`);
