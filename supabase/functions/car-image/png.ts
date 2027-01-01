// Reads the picture the model returns, checks its transparency, and places the car the same way every time.
// Plain code, no libraries: Edge Functions allow little CPU time, and zlib is built in.

export interface Pixels { width: number; height: number; data: Uint8Array } // RGBA

/// A finished picture: how big, how much of it the car may fill, the line its tires stand on, and how wide a car can
/// be for its height, which catches pictures of something else.
export interface Canvas { width: number; height: number; carWidth: number; carHeight: number; ground: number; shape: [number, number] }
/// 2:1, car 90% of the width. A tall van seen from the front corner is about 1.3 wide; a long low car from the side about 4.
export const CANVAS: Canvas = { width: 1200, height: 600, carWidth: 1080, carHeight: 540, ground: 570, shape: [1.2, 5] };
/// Square, for cars seen from straight ahead, car 85% of the width. Tall ones are a little narrower, to fit the Garage card.
/// A high-roof van is about 1 wide; a low sports car about 1.8.
export const SQUARE: Canvas = { width: 1024, height: 1024, carWidth: 870, carHeight: 800, ground: 980, shape: [0.75, 2.2] };

async function pipe(bytes: Uint8Array, through: CompressionStream | DecompressionStream): Promise<Uint8Array> {
  const stream = new Blob([bytes as BlobPart]).stream().pipeThrough(through as unknown as ReadableWritablePair<Uint8Array, Uint8Array>);
  return new Uint8Array(await new Response(stream as ReadableStream).arrayBuffer());
}

function paeth(a: number, b: number, c: number): number {
  const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
  return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
}

/// Reads 8-bit RGBA PNGs, the kind a transparent picture comes as. Throws on anything else.
export async function decodePNG(file: Uint8Array): Promise<Pixels> {
  const view = new DataView(file.buffer, file.byteOffset, file.byteLength);
  if (file.length < 33 || view.getUint32(0) !== 0x89504e47) throw new Error("not a PNG");
  const width = view.getUint32(16), height = view.getUint32(20);
  if (file[24] !== 8 || file[25] !== 6 || file[28] !== 0) throw new Error("the picture has no transparency");
  if (width * height > 9_000_000) throw new Error("the picture is too big");
  const parts: Uint8Array[] = [];
  for (let at = 8; at + 8 <= file.length;) {
    const length = view.getUint32(at), type = view.getUint32(at + 4);
    if (type === 0x49444154) parts.push(file.subarray(at + 8, at + 8 + length)); // IDAT
    at += length + 12;
  }
  const packed = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  parts.reduce((at, p) => (packed.set(p, at), at + p.length), 0);
  const raw = await pipe(packed, new DecompressionStream("deflate"));

  const row = width * 4;
  if (raw.length < (row + 1) * height) throw new Error("the picture is cut short");
  const data = new Uint8Array(row * height);
  for (let y = 0; y < height; y++) {
    // One loop per filter: Gemini's pictures have 4 million pixels, and this is most of the work.
    const from = y * (row + 1), filter = raw[from], to = y * row, end = to + row;
    const line = raw.subarray(from + 1, from + 1 + row), up = y ? data.subarray(to - row, to) : new Uint8Array(row);
    if (filter === 0) data.set(line, to);
    else if (filter === 2) for (let x = 0; x < row; x++) data[to + x] = line[x] + up[x];
    else {
      for (let x = 0; x < 4; x++) data[to + x] = line[x] + (filter === 1 ? 0 : filter === 3 ? up[x] >> 1 : up[x]);
      if (filter === 1) for (let i = to + 4, x = 4; i < end; i++, x++) data[i] = line[x] + data[i - 4];
      else if (filter === 3) for (let i = to + 4, x = 4; i < end; i++, x++) data[i] = line[x] + ((data[i - 4] + up[x]) >> 1);
      else for (let i = to + 4, x = 4; i < end; i++, x++) data[i] = line[x] + paeth(data[i - 4], up[x], up[x - 4]);
    }
  }
  return { width, height, data };
}

const CRC = Uint32Array.from({ length: 256 }, (_, n) => {
  for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1;
  return n >>> 0;
});

function chunk(type: string, body: Uint8Array): Uint8Array {
  const out = new Uint8Array(body.length + 12), view = new DataView(out.buffer);
  view.setUint32(0, body.length);
  for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
  out.set(body, 8);
  let crc = 0xffffffff;
  for (let i = 4; i < out.length - 4; i++) crc = CRC[(crc ^ out[i]) & 255] ^ (crc >>> 8);
  view.setUint32(out.length - 4, (crc ^ 0xffffffff) >>> 0);
  return out;
}

export async function encodePNG({ width, height, data }: Pixels): Promise<Uint8Array> {
  const row = width * 4, raw = new Uint8Array((row + 1) * height);
  for (let y = 0; y < height; y++) {
    const to = y * (row + 1), from = y * row, up = from - row;
    raw[to] = 4; // Paeth suits photos
    for (let x = 0; x < row; x++) {
      raw[to + 1 + x] = data[from + x] -
        paeth(x >= 4 ? data[from + x - 4] : 0, y ? data[up + x] : 0, x >= 4 && y ? data[up + x - 4] : 0);
    }
  }
  const head = new Uint8Array(13), view = new DataView(head.buffer);
  view.setUint32(0, width);
  view.setUint32(4, height);
  head.set([8, 6, 0, 0, 0], 8);
  const parts = [
    Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10),
    chunk("IHDR", head),
    chunk("IDAT", await pipe(raw, new CompressionStream("deflate"))),
    chunk("IEND", new Uint8Array()),
  ];
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  parts.reduce((at, p) => (out.set(p, at), at + p.length), 0);
  return out;
}

export interface Box { left: number; top: number; width: number; height: number }

/// The solid part of the picture (the car, not its soft shadow), or what is wrong with it.
export function findCar({ width, height, data }: Pixels, [narrowest, widest] = CANVAS.shape): Box | { problem: string } {
  const columns = new Uint32Array(width), rows = new Uint32Array(height);
  let clear = 0;
  for (let y = 0, i = 3; y < height; y++) {
    for (let x = 0; x < width; x++, i += 4) {
      if (data[i] < 10) clear++;
      else if (data[i] >= 200) columns[x]++, rows[y]++;
    }
  }
  if (clear < width * height * 0.15) return { problem: "the background is not transparent" };
  const solid = (n: number) => n >= 3; // ignores stray specks
  const left = columns.findIndex(solid), right = columns.findLastIndex(solid);
  const top = rows.findIndex(solid), bottom = rows.findLastIndex(solid);
  if (left < 0 || top < 0) return { problem: "the picture is empty" };
  const box = { left, top, width: right - left + 1, height: bottom - top + 1 };
  if (left < 2 || top < 2 || right > width - 3 || bottom > height - 3) return { problem: "the car is cut off at the edge" };
  if (box.width < width * 0.5) return { problem: "the car is too small in the picture" };
  if (box.width / box.height < narrowest || box.width / box.height > widest) return { problem: "the shape is not a car" };
  return box;
}

/// Whether a placed studio photo has its soft ground shadow: dark, partly see-through pixels low in the picture.
/// In 18 real pictures, those without one had up to 1,200 (the car's own edges) and those with one at least 9,800.
export function hasShadow({ width, height, data }: Pixels): boolean {
  let soft = 0;
  for (let i = Math.floor(height * 0.8) * width * 4; i < data.length; i += 4) {
    if (data[i + 3] >= 10 && data[i + 3] < 200 && Math.max(data[i], data[i + 1], data[i + 2]) < 60) soft++;
  }
  return soft >= width * height / 180; // 4,000 on the standard canvas
}

/// Scales and moves the car onto the standard canvas, keeping its shadow.
export function placeCar(from: Pixels, car: Box, canvas = CANVAS): Pixels {
  const { width, height } = canvas;
  const scale = Math.min(canvas.carWidth / car.width, canvas.carHeight / car.height);
  const offsetX = car.left + car.width / 2 - width / 2 / scale;
  const offsetY = car.top + car.height - canvas.ground / scale;
  const data = new Uint8Array(width * height * 4);
  for (let y = 0; y < height; y++) {
    const y0 = Math.floor(offsetY + y / scale), y1 = Math.max(y0 + 1, Math.floor(offsetY + (y + 1) / scale));
    if (y1 <= 0 || y0 >= from.height) continue;
    for (let x = 0; x < width; x++) {
      const x0 = Math.floor(offsetX + x / scale), x1 = Math.max(x0 + 1, Math.floor(offsetX + (x + 1) / scale));
      let r = 0, g = 0, b = 0, a = 0;
      for (let sy = Math.max(y0, 0); sy < Math.min(y1, from.height); sy++) {
        for (let sx = Math.max(x0, 0); sx < Math.min(x1, from.width); sx++) {
          const i = (sy * from.width + sx) * 4, alpha = from.data[i + 3];
          r += from.data[i] * alpha, g += from.data[i + 1] * alpha, b += from.data[i + 2] * alpha, a += alpha;
        }
      }
      if (a < 4 * (y1 - y0) * (x1 - x0)) continue; // empty, or a faint smudge the model left in the background
      const to = (y * width + x) * 4;
      data[to] = r / a, data[to + 1] = g / a, data[to + 2] = b / a, data[to + 3] = a / ((y1 - y0) * (x1 - x0));
    }
  }
  return { width, height, data };
}

/// Fades a soft shadow out before the edge of the picture. Gemini's can be wider than the picture, and would end in a straight line.
export function fadeEdges({ width, height, data }: Pixels): Pixels {
  const out = data.slice(), side = 50, bottom = 25;
  for (let y = 0, i = 3; y < height; y++) {
    for (let x = 0; x < width; x++, i += 4) {
      const near = Math.min(x / side, (width - 1 - x) / side, (height - 1 - y) / bottom);
      if (near < 1 && out[i] < 200) out[i] *= near; // the car itself is solid
    }
  }
  return { width, height, data: out };
}

/// On light gray, for the checking model: some models see transparent as black.
export function onGray({ width, height, data }: Pixels): Pixels {
  const out = new Uint8Array(data.length);
  for (let i = 0; i < data.length; i += 4) {
    const a = data[i + 3] / 255;
    for (let c = 0; c < 3; c++) out[i + c] = data[i + c] * a + 225 * (1 - a);
    out[i + 3] = 255;
  }
  return { width, height, data: out };
}
