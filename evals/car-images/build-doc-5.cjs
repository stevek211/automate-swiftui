// Builds the round five Word document from out/round-5. The notes were written by Claude after looking at every picture.
//   node build-doc-5.cjs <folder with docx installed and the img folder> <output.docx> [car to put first, for checking the layout]
const fs = require("fs"), [,, dir, out, first] = process.argv;
const d = require(dir + "/node_modules/docx");
const { Paragraph, TextRun, ImageRun, Table, TableRow, TableCell, WidthType, BorderStyle, AlignmentType, HeadingLevel } = d;
const CARS = [
  ["2026-toyota-rav4-xle-premium", "2026 Toyota RAV4 XLE Premium", 0, "Neither", "Both drew the RAV4 from before the 2026 redesign.", "Neither", "Gemini drew the old RAV4 again, in cream. OpenAI made up a front."],
  ["2026-tesla-model-y", "2026 Tesla Model Y", 0, "Gemini", "Gemini's front is right. OpenAI added tall black slots at the corners, though its dark wheels are closer.", "Gemini", "Gemini has the lower lights in the right place. OpenAI left them out."],
  ["2026-ram-1500-sport", "2026 Ram 1500 Sport", 0, "OpenAI", "OpenAI has the black grille. Gemini drew a fancier trim's bright one. Neither has the black wheels.", "OpenAI", "Gemini drew the grille from before the 2025 update. OpenAI is closer, though its lettering should be black."],
  ["2024-gmc-sierra-1500-elevation", "2024 GMC Sierra 1500 Elevation", 0, "Tie", "Both match, down to the black wheels.", "Tie", "Both are close. OpenAI has the black mirrors; Gemini has the better bumper."],
  ["2025-chevrolet-equinox-lt", "2025 Chevrolet Equinox LT", 0, "Gemini", "Gemini has the right pale green and the bright grille bars. OpenAI is too dark on both.", "Gemini", "Gemini has the chrome bar and striped grille. OpenAI drew a plain black honeycomb."],
  ["2026-nissan-rogue-platinum", "2026 Nissan Rogue Platinum", 0, "Gemini", "Gemini's blue-gray and wheels are right. OpenAI has the black roof and mirrors Gemini missed.", "Gemini", "Gemini's grille is right. OpenAI put a chrome V around it, as on older Rogues."],
  ["2025-hyundai-tucson-xrt", "2025 Hyundai Tucson XRT", 0, "Tie", "Both close. Gemini has the dark badge; OpenAI's is chrome.", "Gemini", "Gemini has the dark badge and the right bumper. Its bar across the roof isn't on the real car."],
  ["2025-ford-explorer-st-line", "2025 Ford Explorer ST-Line", 0, "OpenAI", "Gemini added an ST badge, which belongs to a different trim.", "Gemini", "OpenAI wrote ST-Line on the grille and drew oversized side vents."],
  ["2025-subaru-forester-touring", "2025 Subaru Forester Touring", 0, "Tie", "Both close. Gemini has the right wheels but added bronze trim from another version.", "Gemini", "Gemini's front is right apart from the same bronze trim. OpenAI made up the bumper."],
  ["2026-subaru-outback-wilderness", "2026 Subaru Outback Wilderness", 0, "Neither", "Both drew the Outback from before the 2026 redesign.", "Neither", "Gemini drew the old Outback again. OpenAI's front matches neither version."],
  ["2025-toyota-4runner-trd-sport", "2025 Toyota 4Runner TRD Sport", 0, "Tie", "Both match, including the wheels.", "Tie", "Both have the right grille and hood scoop, and both got the lower bumper wrong."],
  ["2026-hyundai-palisade-xrt-pro", "2026 Hyundai Palisade XRT Pro", 0, "OpenAI", "OpenAI has the red tow hooks that mark this trim. Gemini drew the regular Palisade.", "OpenAI", "Same again: OpenAI has the tow hooks. Neither has the silver lower grille."],
  ["2025-volkswagen-tiguan-sel-r-line", "2025 Volkswagen Tiguan SEL R-Line", 0, "Tie", "Both match except the wheels and the black mirrors.", "Gemini", "Gemini's bumper is right, though its white is creamy. OpenAI changed the bumper."],
  ["2027-kia-telluride-s", "2027 Kia Telluride S", 0, "Neither", "Gemini drew the old Telluride. OpenAI mixed old and new.", "Neither", "Gemini drew the old Telluride. OpenAI has upright lights like the new one, but the rest is made up."],
  ["2024-chevrolet-trax-ls", "2024 Chevrolet Trax LS", 0, "Gemini", "Gemini has the chrome slash beside the grille and white door handles. OpenAI missed both.", "Gemini", "Gemini's front is closer, but the badge should be gold and the mirrors black."],
];
const logs = Object.fromEntries(fs.readdirSync("out/round-5").filter((f) => f.endsWith(".json")).map((f) => [f.slice(0, -5), JSON.parse(fs.readFileSync("out/round-5/" + f))]));
const avg = (m, a, k) => { const l = Object.values(logs).filter((j) => j.maker === m + "-words" && j.angle === a); return l.reduce((s, j) => s + j[k], 0) / l.length; };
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
    p([t("Drawn from words alone: no images were sent.", { color: "5F6570" })]),
    table([
      new TableRow({ cantSplit: true, children: [img(`${id}-photo`, `Real ${name}`), img(`${id}-45-openai-words`, `${name}, Home, OpenAI`, "Home, OpenAI"), img(`${id}-45-gemini-words`, `${name}, Home, Gemini`, "Home, Gemini")] }),
      new TableRow({ cantSplit: true, children: [
        cell([p([t("Home: ", { bold: true }), t(hw === "Tie" ? "tie. " : hw === "Neither" ? "neither is right. " : `${hw} is better. `, { bold: true }), t(hn)]), p([t("Garage: ", { bold: true }), t(gw === "Tie" ? "tie. " : gw === "Neither" ? "neither is right. " : `${gw} is better. `, { bold: true }), t(gn)])], 4560),
        img(`${id}-0-openai-words`, `${name}, Garage, OpenAI`, "Garage, OpenAI"), img(`${id}-0-gemini-words`, `${name}, Garage, Gemini`, "Garage, Gemini")] }),
    ], w, open)];
};
const count = (col, who) => CARS.filter((c) => c[col] === who).length;
const row = (label, col) => [label, ...["OpenAI", "Gemini", "Tie", "Neither"].map((w) => `${count(col, w)} of 15`)];
const off = (m) => { const l = Object.values(logs).filter((j) => j.maker === m + "-words" && j.angle === 0).map((j) => Math.abs(j.shape / j.real - 1)); return [l.reduce((x, y) => x + y) / l.length, Math.max(...l)].map((x) => (x * 100).toFixed(0) + "%"); };
const summary = [
  H("Car pictures from words alone: 15 new cars", HeadingLevel.TITLE),
  p([t("December 31, 2026. No reference images: only year, make, model, trim, color and written instructions.", { color: "5F6570" })]),
  p([t("Both makers know most of these cars, but miss the newest redesigns. ", { bold: true }), t("Where the design was right, Gemini was better in Garage and Home was close.")]),
  H("Which picture was better", HeadingLevel.HEADING_1),
  plain([["", "OpenAI better", "Gemini better", "Tie", "Neither right"], row("Home", 3), row("Garage", 5)], [3680, 2500, 2500, 2500, 2500]),
  H("What stood out", HeadingLevel.HEADING_1),
  bullet("Three redesigned cars came out wrong everywhere.", "The 2026 RAV4, 2026 Outback and 2027 Telluride were drawn as the old model or with a made-up front."),
  bullet("The app's check can't be relied on for this.", "It caught 6 of those 12 wrong pictures, and none of the Telluride. It also flagged 8 pictures of the right design."),
  bullet("The Garage style held up without examples.", "The pictures still look like one set, though the windshield bands vary more."),
  bullet("Proportions were fine.", `Gemini, given each car's height and width in words, was off by ${off("gemini")[0]} on average. OpenAI, which wasn't, was off by ${off("openai")[0]}.`),
  H("Cost and time", HeadingLevel.HEADING_1),
  plain([["Average", "Home", "Garage", "Both"], ...["openai", "gemini"].map((m) => [m === "openai" ? "OpenAI" : "Gemini", ...[45, 0].map((a) => `${cents(avg(m, a, "dollars"))}, ${Math.round(avg(m, a, "seconds"))} s`), cents(avg(m, 45, "dollars") + avg(m, 0, "dollars"))])], [4680, 3000, 3000, 3000]),
  H("What I'd do next", HeadingLevel.HEADING_1),
  p("Send real photos for newly redesigned cars, since words aren't enough for them. For other cars without photos, use Gemini for Garage and OpenAI for Home."),
  p([t("Better-picture calls are Claude's judgment on one run, and there were no sedans in this set. Gemini's Garage glass was darkened by sending its own picture back. Real photos: the app's reference set, by Reevvv, plates covered. They were used only to judge.", { size: 20, color: "5F6570" })]),
];
const cars = first ? [...CARS].sort((a, b) => (b[0] === first) - (a[0] === first)) : CARS;
const h = (size, before, after) => ({ run: { font: "Arial", size, bold: true, color: "1B1E24" }, paragraph: { spacing: { before, after }, keepNext: true } });
const doc = new d.Document({
  title: "Car pictures from words alone: 15 new cars", creator: "Claude",
  styles: { default: { document: { run: { font: "Arial", size: 22, color: "1B1E24" } }, title: h(40, 0, 80), heading1: h(26, 150, 60), heading2: h(32, 0, 40) } },
  numbering: { config: [{ reference: "dots", levels: [{ level: 0, format: d.LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 360, hanging: 240 } } } }] }] },
  sections: [{ properties: { page: { size: { width: 12240, height: 15840, orientation: d.PageOrientation.LANDSCAPE }, margin: { top: 1080, bottom: 1080, left: 1080, right: 1080 } } }, children: [...(first ? [] : summary), ...cars.flatMap(page)] }],
});
d.Packer.toBuffer(doc).then((b) => fs.writeFileSync(out, b));
console.log(row("Home", 3).join(), "|", row("Garage", 5).join(), "|", off("openai").join(), off("gemini").join());
