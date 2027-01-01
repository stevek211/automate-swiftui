// Builds the round three Word document from out/round-3. The notes were written by Claude after looking at every picture.
//   node build-doc.cjs <folder with docx installed and the img folder> <output.docx> [car to put first, for checking the layout]
const fs = require("fs"), [,, dir, out, first] = process.argv;
const d = require(dir + "/node_modules/docx");
const { Paragraph, TextRun, ImageRun, Table, TableRow, TableCell, WidthType, BorderStyle, AlignmentType, HeadingLevel } = d;
const CARS = [
  ["2023-honda-cr-v-ex-l", "2023 Honda CR-V EX-L", 1, "Tie", "Both match the photo.", "Tie", "Both match. Gemini's blue-gray paint is a little closer; OpenAI's leans purple."],
  ["2024-ford-bronco-outer-banks", "2024 Ford Bronco Outer Banks", 1, "Tie", "OpenAI kept the photo's black mirrors and fender flares. Gemini painted them body color, which I believe is standard on this trim: the photographed car has an off-road package. Gemini's car is smaller in the frame because of its antenna.", "Tie", "Both clearly a Bronco, with the same mirror difference."],
  ["2025-kia-k4-lx", "2025 Kia K4 LX", 1, "Tie", "Both match, down to the wheel covers.", "OpenAI", "Gemini drew it far too tall for a sedan. OpenAI's shape is right."],
  ["2024-hyundai-santa-fe-calligraphy", "2024 Hyundai Santa Fe Calligraphy", 1, "OpenAI", "Both match. OpenAI's green is closer; Gemini's is more yellow.", "OpenAI", "Gemini made the dark hood badge chrome, and its green is too yellow."],
  ["2025-toyota-prius-le", "2025 Toyota Prius LE", 1, "Tie", "Both match.", "OpenAI", "Gemini added a silver frame around the lower grille that the real car doesn't have."],
  ["2024-ford-mustang-gt", "2024 Ford Mustang GT", 0, "Tie", "Both good. The photographed car has a black-trim package, so its wheels and badges differ.", "OpenAI", "Gemini has the better grille, with the two upright bars OpenAI missed, but drew the car far too tall. OpenAI also added a GT badge to the grille."],
  ["2022-chevrolet-silverado-1500-wt", "2022 Chevrolet Silverado 1500 WT", 0, "Tie", "Both have the right grille. Both show a black bumper where this truck has chrome.", "Gemini", "OpenAI drew a different trim's front, with a big gold badge. Gemini has the CHEVROLET lettering and stacked headlights, but not the exact grille."],
  ["2025-toyota-tacoma-sr", "2025 Toyota Tacoma SR", 0, "Gemini", "Gemini's grille is right; OpenAI's honeycomb one is wrong. Both got the wheels wrong, and Gemini added fog lights.", "Gemini", "Same grille mistake from OpenAI, plus the wrong headlights. Gemini's extra fog lights are back."],
  ["2021-toyota-sienna-le", "2021 Toyota Sienna LE", 0, "Tie", "Both match, though both are more orange than the photo. Gemini's faint shadow is cut off at the picture's edge.", "Gemini", "OpenAI's front looks like a different Toyota. Gemini has the chrome wings beside the badge."],
  ["2024-lexus-rx-f-sport-performance", "2024 Lexus RX 500h F Sport Performance", 0, "Gemini", "OpenAI made the roof black; the real one is white.", "Gemini", "Gemini has the grille that blends into the body. OpenAI drew a hard-edged one. Both should have black mirrors."],
];
const logs = Object.fromEntries(fs.readdirSync("out/round-3").filter((f) => f.endsWith(".json")).map((f) => [f.slice(0, -5), JSON.parse(fs.readFileSync("out/round-3/" + f))]));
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
    p([t(sent ? "Drawn with photos: both makers were given two real photos of this car." : "Drawn from memory: neither maker was given a photo.", { color: "5F6570" })]),
    table([
      new TableRow({ cantSplit: true, children: [img(`${id}-photo`, `Real ${name}`), img(`${id}-45-openai`, `${name}, Home, OpenAI`, "Home, OpenAI"), img(`${id}-45-gemini`, `${name}, Home, Gemini`, "Home, Gemini")] }),
      new TableRow({ cantSplit: true, children: [
        cell([p([t("Home: ", { bold: true }), t(hw === "Tie" ? "tie. " : `${hw} is better. `, { bold: true }), t(hn)]), p([t("Garage: ", { bold: true }), t(gw === "Tie" ? "tie. " : `${gw} is better. `, { bold: true }), t(gn)])], 4560),
        img(`${id}-0-openai`, `${name}, Garage, OpenAI`, "Garage, OpenAI"), img(`${id}-0-gemini`, `${name}, Garage, Gemini`, "Garage, Gemini")] }),
    ], w, open)];
};
const count = (sent, who) => CARS.filter((c) => c[2] === sent).flatMap((c) => [c[3], c[5]]).filter((x) => x === who).length;
const row = (label, s) => [label, `${count(s, "OpenAI")} of 10 pictures`, `${count(s, "Gemini")} of 10 pictures`, `${count(s, "Tie")} of 10 pictures`];
const summary = [
  H("Car pictures: OpenAI and Gemini on 10 new cars", HeadingLevel.TITLE),
  p([t("December 31, 2026. One try per picture, each compared with a photo of the real car.", { color: "5F6570" })]),
  p([t("Neither maker wins outright. ", { bold: true }), t("When we have photos of the car, OpenAI is as good or better, and cheaper. When we don't, Gemini knows cars better and gets more fronts right.")]),
  H("Which picture was better", HeadingLevel.HEADING_1),
  plain([["", "OpenAI better", "Gemini better", "Tie"], row("5 cars drawn with photos", 1), row("5 cars drawn from memory", 0)], [4680, 3000, 3000, 3000]),
  H("What stood out", HeadingLevel.HEADING_1),
  bullet("OpenAI gets fronts wrong from memory.", "In Garage, the Silverado, Tacoma, Sienna and Lexus have the wrong grille or front. The app's check passed all four."),
  bullet("Gemini draws low cars too tall in Garage.", "The Mustang's height is 0.90 of its width and the K4's 0.89. The real cars are about 0.73 and 0.77, and OpenAI drew 0.74 and 0.77."),
  bullet("Gemini's Garage usually needs a second step.", "The cabin showed through the glass in 9 of 10, and a paid fix-up darkened it."),
  bullet("The app's check raised false alarms.", "It would have rejected 4 OpenAI and 3 Gemini pictures that aren't broken."),
  H("Cost and time", HeadingLevel.HEADING_1),
  plain([["Average", "Home", "Garage", "Both"], ...["openai", "gemini"].map((m) => [m === "openai" ? "OpenAI" : "Gemini", ...[45, 0].map((a) => `${cents(avg(m, a, "dollars"))}, ${Math.round(avg(m, a, "seconds"))} s`), cents(avg(m, 45, "dollars") + avg(m, 0, "dollars"))])], [4680, 3000, 3000, 3000]),
  H("What I'd do next", HeadingLevel.HEADING_1, { pageBreakBefore: false }),
  p("Tell Gemini each car's real height and width, which brought the M2 CS roof down earlier, and redraw the Mustang and K4. If that works, use Gemini for cars we have no photos of and keep OpenAI for the ones we do."),
  p([t("Better-picture calls are Claude's judgment on a small sample, and the cars drawn with photos aren't the same ones drawn without. Real photos: the app's reference set, by Reevvv, plates covered.", { size: 20, color: "5F6570" })]),
];
const cars = first ? [...CARS].sort((a, b) => (b[0] === first) - (a[0] === first)) : CARS;
const h = (size, before, after) => ({ run: { font: "Arial", size, bold: true, color: "1B1E24" }, paragraph: { spacing: { before, after }, keepNext: true } });
const doc = new d.Document({
  title: "Car pictures: OpenAI and Gemini on 10 new cars", creator: "Claude",
  styles: { default: { document: { run: { font: "Arial", size: 22, color: "1B1E24" } }, title: h(40, 0, 80), heading1: h(26, 150, 60), heading2: h(32, 0, 40) } },
  numbering: { config: [{ reference: "dots", levels: [{ level: 0, format: d.LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 360, hanging: 240 } } } }] }] },
  sections: [{ properties: { page: { size: { width: 12240, height: 15840, orientation: d.PageOrientation.LANDSCAPE }, margin: { top: 1080, bottom: 1080, left: 1080, right: 1080 } } }, children: [...(first ? [] : summary), ...cars.flatMap(page)] }],
});
d.Packer.toBuffer(doc).then((b) => fs.writeFileSync(out, b));
console.log(row("photos", 1).join(), "|", row("memory", 0).join());
