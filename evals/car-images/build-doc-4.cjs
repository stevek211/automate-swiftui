// Builds the round four Word document from out/round-4. The notes were written by Claude after looking at every picture.
//   node build-doc-4.cjs <folder with docx installed and the img folder> <output.docx> [car to put first, for checking the layout]
const fs = require("fs"), [,, dir, out, first] = process.argv;
const d = require(dir + "/node_modules/docx");
const { Paragraph, TextRun, ImageRun, Table, TableRow, TableCell, WidthType, BorderStyle, AlignmentType, HeadingLevel } = d;
const CARS = [
  ["2025-toyota-camry-le", "2025 Toyota Camry LE", 0, "Gemini", "Gemini's wheels are closer to the real ones. OpenAI's look like hubcaps.", "Gemini", "OpenAI put the badge in the grille. On the real car it sits on the hood, where Gemini has it."],
  ["2025-honda-civic-sport-touring-hybrid", "2025 Honda Civic Sport Touring Hybrid", 0, "OpenAI", "Both match, but Gemini's shadow is cut off in a straight line. Ignore the color: I asked for a brighter blue than the photo's.", "Gemini", "OpenAI added side vents and missed the wide lower grille. Both should have black mirrors."],
  ["2025-hyundai-elantra-n", "2025 Hyundai Elantra N", 0, "Gemini", "Both match. Gemini's blue is closer; OpenAI's leans purple.", "Tie", "Gemini's front is closer, with the red tab in the middle. But its mirrors should be black, and a rear window shows through the glass."],
  ["2024-nissan-sentra-sv", "2024 Nissan Sentra SV", 0, "OpenAI", "Both match, but Gemini drew plain silver wheels. OpenAI's are closer.", "Gemini", "Gemini has the slatted grille and the right headlights. OpenAI drew a honeycomb grille."],
  ["2024-subaru-impreza-base", "2024 Subaru Impreza Base", 0, "Gemini", "Gemini has the right wheels and the black corner trim.", "Gemini", "OpenAI added fog lights this trim doesn't have."],
  ["2024-tesla-model-3-performance", "2024 Tesla Model 3 Performance", 0, "Tie", "Both match.", "Gemini", "Gemini has the thin, curved corner vents. OpenAI drew large black ones."],
  ["2021-toyota-corolla-le", "2021 Toyota Corolla LE", 0, "OpenAI", "Gemini drew the slatted grille from newer Corollas. OpenAI's honeycomb one is right.", "Gemini", "Gemini's headlights and lower corners match. OpenAI added side vents."],
  ["2024-subaru-crosstrek-onyx", "2024 Subaru Crosstrek Onyx", 0, "Tie", "Both match.", "Gemini", "Gemini's bumper and round fog lights are right. OpenAI's bumper is invented."],
  ["2025-ford-maverick-xlt", "2025 Ford Maverick XLT", 0, "Gemini", "Gemini's headlights are closer. Neither has this truck's black wheels.", "Gemini", "Gemini has the right grille pattern, though its silver bumper trim is wrong. OpenAI's front looks like a different Ford."],
  ["2022-toyota-tundra-sr5", "2022 Toyota Tundra SR5", 0, "Tie", "Both match.", "Gemini", "Gemini has the slatted SR5 grille. OpenAI drew a honeycomb one. Both should have black mirrors, and a rear window shows through Gemini's glass."],
  ["2023-honda-pilot-ex-l", "2023 Honda Pilot EX-L", 0, "Tie", "Both match.", "Gemini", "Both are close. Gemini has the silver trim around the corner vents."],
  ["2023-mazda-cx-50-gt", "2023 Mazda CX-50 GT", 0, "OpenAI", "Both match, but Gemini's shadow is cut off in a straight line. Gemini does have the right silver roof rails.", "Gemini", "Gemini has the black mirrors, silver rails and wide, low stance. OpenAI missed all three."],
  ["2025-jeep-grand-cherokee-laredo", "2025 Jeep Grand Cherokee Laredo", 0, "OpenAI", "OpenAI's wheels are closer, and Gemini's shadow is cut off.", "OpenAI", "Gemini added fog lights this trim doesn't have. OpenAI's mirrors should be black."],
  ["2023-kia-sportage-x-line", "2023 Kia Sportage X-Line", 0, "OpenAI", "Gemini's green is closer, but its shadow is cut off in a straight line.", "Gemini", "Gemini has the right grille and bumper but missed the black roof and mirrors. OpenAI is the other way around."],
  ["2024-hyundai-kona-sel", "2024 Hyundai Kona SEL", 0, "Gemini", "Both match. Gemini has the right wheels.", "Gemini", "Gemini has the silver brackets and headlights in the right places. OpenAI moved both."],
];
const logs = Object.fromEntries(fs.readdirSync("out/round-4").filter((f) => f.endsWith(".json")).map((f) => [f.slice(0, -5), JSON.parse(fs.readFileSync("out/round-4/" + f))]));
const avg = (m, a, k) => { const l = Object.values(logs).filter((j) => j.maker === m && j.angle === a); return l.reduce((s, j) => s + j[k], 0) / l.length; };
const cents = (x) => (x * 100).toFixed(1) + "¢";
const t = (text, o = {}) => new TextRun({ text, ...o }), p = (c, o = {}) => new Paragraph({ children: typeof c === "string" ? [t(c)] : c, spacing: { after: 100 }, ...o });
const none = { style: BorderStyle.NONE, size: 0, color: "FFFFFF" }, line = { style: BorderStyle.SINGLE, size: 4, color: "D0D3D8" };
const cell = (children, w, o = {}) => new TableCell({ children, width: { size: w, type: WidthType.DXA }, margins: { top: 50, bottom: 50, left: 80, right: 80 }, ...o });
const table = (rows, widths, borders) => new Table({ rows, columnWidths: widths, width: { size: widths.reduce((a, b) => a + b), type: WidthType.DXA }, borders });
const open = { top: none, bottom: none, left: none, right: none, insideHorizontal: none, insideVertical: none };
const grid = { top: line, bottom: line, left: none, right: none, insideHorizontal: line, insideVertical: none };
const plain = (rows, widths) => table(rows.map((r, i) => new TableRow({ tableHeader: !i, cantSplit: true, children: r.map((c, j) => cell([p([t(c, { bold: !i || !j })], { spacing: { after: 0 } })], widths[j])) })), widths, grid);
const bullet = (b, rest) => p([t(b + " ", { bold: true }), t(rest)], { numbering: { reference: "dots", level: 0 }, spacing: { after: 80 } });
const pic = (file, alt) => new ImageRun({ type: "jpg", data: fs.readFileSync(`${dir}/img/${file}.jpg`), transformation: { width: 292, height: 187 }, altText: { name: alt, title: alt, description: alt } });
const cap = (name, id) => p([t(name, { bold: true, size: 20 }), ...(id ? [t(`   ${cents(logs[id].dollars)}, ${logs[id].seconds} s`, { size: 18, color: "5F6570" })] : [])], { spacing: { before: 30, after: 0 } });
const H = (text, level, o = {}) => new Paragraph({ text, heading: level, ...o });
const page = ([id, name, sent, hw, hn, gw, gn], i) => {
  const w = [4560, 4560, 4560], img = (f, c, l) => cell([new Paragraph({ children: [pic(f, c)] }), cap(l ?? c, l === undefined ? null : f)], 4560);
  return [
    H(name, HeadingLevel.HEADING_2, { pageBreakBefore: i > 0 || !first }),
    p([t("Drawn from memory: neither maker was given a photo.", { color: "5F6570" })]),
    table([
      new TableRow({ cantSplit: true, children: [img(`${id}-photo`, `Real ${name}`), img(`${id}-45-openai`, `${name}, Home, OpenAI`, "Home, OpenAI"), img(`${id}-45-gemini`, `${name}, Home, Gemini`, "Home, Gemini")] }),
      new TableRow({ cantSplit: true, children: [
        cell([p([t("Home: ", { bold: true }), t(hw === "Tie" ? "tie. " : `${hw} is better. `, { bold: true }), t(hn)]), p([t("Garage: ", { bold: true }), t(gw === "Tie" ? "tie. " : `${gw} is better. `, { bold: true }), t(gn)])], 4560),
        img(`${id}-0-openai`, `${name}, Garage, OpenAI`, "Garage, OpenAI"), img(`${id}-0-gemini`, `${name}, Garage, Gemini`, "Garage, Gemini")] }),
    ], w, open)];
};
const count = (col, who) => CARS.filter((c) => c[col] === who).length;
const row = (label, col) => [label, ...["OpenAI", "Gemini", "Tie"].map((w) => `${count(col, w)} of 15`)];
const off = (m) => { const l = Object.values(logs).filter((j) => j.maker === m && j.angle === 0).map((j) => Math.abs(j.shape / j.real - 1)); return [l.reduce((x, y) => x + y) / l.length, Math.max(...l)].map((x) => (x * 100).toFixed(0) + "%"); };
const summary = [
  H("Car pictures: OpenAI and Gemini on 15 more cars", HeadingLevel.TITLE),
  p([t("December 31, 2026. Every car was drawn from memory, then compared with a photo of the real one.", { color: "5F6570" })]),
  p([t("For cars we have no photos of, Gemini is clearly better in Garage. ", { bold: true }), t("Home is close, and OpenAI costs half as much there.")]),
  H("Which picture was better", HeadingLevel.HEADING_1),
  plain([["", "OpenAI better", "Gemini better", "Tie"], row("Home", 3), row("Garage", 5)], [4680, 3000, 3000, 3000]),
  H("What stood out", HeadingLevel.HEADING_1),
  bullet("The height problem is fixed.", `Gemini was given each car's real size this time. Its Garage cars were off by ${off("gemini")[0]} on average and ${off("gemini")[1]} at most. OpenAI, which wasn't given sizes, was off by ${off("openai")[0]} on average and ${off("openai")[1]} at most.`),
  bullet("OpenAI invents fronts in Garage.", "Most have a wrong grille, bumper, lights or badge. The app's check passed them all."),
  bullet("Some of Gemini's Home shadows are cut off.", "It shows clearly on the Civic, CX-50, Grand Cherokee and Sportage."),
  bullet("Gemini's Garage still takes two steps.", "All 15 needed the glass darkened, and a faint rear window still shows on the Elantra and Tundra."),
  H("Cost and time", HeadingLevel.HEADING_1),
  plain([["Average", "Home", "Garage", "Both"], ...["openai", "gemini"].map((m) => [m === "openai" ? "OpenAI" : "Gemini", ...[45, 0].map((a) => `${cents(avg(m, a, "dollars"))}, ${Math.round(avg(m, a, "seconds"))} s`), cents(avg(m, 45, "dollars") + avg(m, 0, "dollars"))])], [4680, 3000, 3000, 3000]),
  H("What I'd do next", HeadingLevel.HEADING_1),
  p("Use Gemini for the Garage picture when we have no photos of the car. Keep OpenAI for every Home picture, and for cars we have photos of."),
  p([t("Better-picture calls are Claude's judgment on one run. Sizes were looked up by a Google model and not checked against the makers' pages. Real photos: the app's reference set, by Reevvv, plates covered.", { size: 20, color: "5F6570" })]),
];
const cars = first ? [...CARS].sort((a, b) => (b[0] === first) - (a[0] === first)) : CARS;
const h = (size, before, after) => ({ run: { font: "Arial", size, bold: true, color: "1B1E24" }, paragraph: { spacing: { before, after }, keepNext: true } });
const doc = new d.Document({
  title: "Car pictures: OpenAI and Gemini on 15 more cars", creator: "Claude",
  styles: { default: { document: { run: { font: "Arial", size: 22, color: "1B1E24" } }, title: h(40, 0, 80), heading1: h(26, 150, 60), heading2: h(32, 0, 40) } },
  numbering: { config: [{ reference: "dots", levels: [{ level: 0, format: d.LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 360, hanging: 240 } } } }] }] },
  sections: [{ properties: { page: { size: { width: 12240, height: 15840, orientation: d.PageOrientation.LANDSCAPE }, margin: { top: 1080, bottom: 1080, left: 1080, right: 1080 } } }, children: [...(first ? [] : summary), ...cars.flatMap(page)] }],
});
d.Packer.toBuffer(doc).then((b) => fs.writeFileSync(out, b));
console.log(row("Home", 3).join(), "|", row("Garage", 5).join(), "|", off("openai").join(), off("gemini").join());
