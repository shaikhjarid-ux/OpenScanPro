/**
 * Pure-JS raster engine used by every service.
 *
 * expo-image-manipulator can crop / resize / rotate but cannot do perspective warps,
 * adaptive filters or compositing, so those are implemented here on top of jpeg-js.
 * Everything runs on-device with zero native dependencies and zero network access.
 */
import { Image } from 'react-native';
import * as FileSystem from 'expo-file-system';
import * as ImageManipulator from 'expo-image-manipulator';
import { encode as jpegEncode, decode as jpegDecode } from 'jpeg-js';
import { fromByteArray, toByteArray } from 'base64-js';
import type { Corners, EraseStroke, FilterPreset, Point } from '../types';

export interface Raster {
  width: number;
  height: number;
  /** RGBA, 4 bytes per pixel. */
  data: Uint8Array;
}

/* ------------------------------------------------------------------ config */

export const QUALITY_EDGE: Record<string, number> = { low: 1600, medium: 2200, high: 2600 };
const cfg = { edge: 2600, jpeg: 92 };

export function setQuality(q: string): void {
  cfg.edge = QUALITY_EDGE[q] ?? 2200;
  cfg.jpeg = q === 'low' ? 80 : q === 'medium' ? 88 : 92;
}
export const processingEdge = (): number => cfg.edge;
export const jpegQuality = (): number => cfg.jpeg;

/* ------------------------------------------------------------------- files */

export const TMP_DIR = `${FileSystem.cacheDirectory}openscan-tmp/`;

export async function ensureDir(dir: string): Promise<void> {
  const info = await FileSystem.getInfoAsync(dir);
  if (!info.exists) {
    await FileSystem.makeDirectoryAsync(dir, { intermediates: true });
  }
}

export const uid = (): string => Date.now().toString(36) + Math.random().toString(36).slice(2, 8);

export function fileToBase64(uri: string): Promise<string> {
  return FileSystem.readAsStringAsync(uri, { encoding: FileSystem.EncodingType.Base64 });
}

export async function base64ToFile(b64: string, uri: string): Promise<string> {
  await FileSystem.writeAsStringAsync(uri, b64, { encoding: FileSystem.EncodingType.Base64 });
  return uri;
}

export function getImageSize(uri: string): Promise<{ width: number; height: number }> {
  return new Promise((resolve, reject) => {
    Image.getSize(
      uri,
      (width, height) => resolve({ width, height }),
      (err) => reject(err),
    );
  });
}

/** Bakes EXIF orientation, converts to JPEG and caps the longest edge. */
export async function normalizeImage(
  uri: string,
  maxEdge = 3200,
): Promise<{ uri: string; width: number; height: number }> {
  let res = await ImageManipulator.manipulateAsync(uri, [], {
    compress: 0.92,
    format: ImageManipulator.SaveFormat.JPEG,
  });
  if (Math.max(res.width, res.height) > maxEdge) {
    res = await ImageManipulator.manipulateAsync(
      res.uri,
      [{ resize: res.width >= res.height ? { width: maxEdge } : { height: maxEdge } }],
      { compress: 0.92, format: ImageManipulator.SaveFormat.JPEG },
    );
  }
  return { uri: res.uri, width: res.width, height: res.height };
}

/* ------------------------------------------------------------ decode/encode */

export async function loadRaster(uri: string, maxEdge: number = cfg.edge): Promise<Raster> {
  const { width, height } = await getImageSize(uri);
  let src = uri;
  const tooBig = Math.max(width, height) > maxEdge;
  if (tooBig || !/\.jpe?g($|\?)/i.test(uri)) {
    const actions: ImageManipulator.Action[] = tooBig
      ? [{ resize: width >= height ? { width: maxEdge } : { height: maxEdge } }]
      : [];
    const res = await ImageManipulator.manipulateAsync(uri, actions, {
      compress: 0.95,
      format: ImageManipulator.SaveFormat.JPEG,
    });
    src = res.uri;
  }
  const b64 = await fileToBase64(src);
  const img = jpegDecode(toByteArray(b64), {
    useTArray: true,
    formatAsRGBA: true,
    maxMemoryUsageInMB: 768,
  });
  return { width: img.width, height: img.height, data: img.data as unknown as Uint8Array };
}

export function encodeRaster(r: Raster, quality: number = cfg.jpeg): string {
  const enc = jpegEncode({ width: r.width, height: r.height, data: r.data }, quality);
  return fromByteArray(enc.data as unknown as Uint8Array);
}

export function rasterToDataUri(r: Raster, quality = 78): string {
  return `data:image/jpeg;base64,${encodeRaster(r, quality)}`;
}

export async function saveRaster(
  r: Raster,
  prefix = 'img',
  quality: number = cfg.jpeg,
  dir: string = TMP_DIR,
): Promise<string> {
  await ensureDir(dir);
  const uri = `${dir}${prefix}-${uid()}.jpg`;
  return base64ToFile(encodeRaster(r, quality), uri);
}

export function newRaster(width: number, height: number, rgba: [number, number, number, number]): Raster {
  const data = new Uint8Array(width * height * 4);
  if (rgba[0] || rgba[1] || rgba[2] || rgba[3]) {
    for (let i = 0; i < data.length; i += 4) {
      data[i] = rgba[0];
      data[i + 1] = rgba[1];
      data[i + 2] = rgba[2];
      data[i + 3] = rgba[3];
    }
  }
  return { width, height, data };
}

/* ---------------------------------------------------------- perspective warp */

function solveHomography(dst: Point[], src: Point[]): number[] {
  const A: number[][] = [];
  for (let i = 0; i < 4; i++) {
    const { x, y } = dst[i];
    const { x: u, y: v } = src[i];
    A.push([x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
    A.push([0, 0, 0, x, y, 1, -v * x, -v * y, v]);
  }
  for (let c = 0; c < 8; c++) {
    let p = c;
    for (let r = c + 1; r < 8; r++) if (Math.abs(A[r][c]) > Math.abs(A[p][c])) p = r;
    const tmp = A[c];
    A[c] = A[p];
    A[p] = tmp;
    const d = A[c][c];
    if (Math.abs(d) < 1e-12) throw new Error('Crop corners are degenerate - move them apart.');
    for (let k = c; k < 9; k++) A[c][k] /= d;
    for (let r = 0; r < 8; r++) {
      if (r === c) continue;
      const f = A[r][c];
      if (f === 0) continue;
      for (let k = c; k < 9; k++) A[r][k] -= f * A[c][k];
    }
  }
  return [A[0][8], A[1][8], A[2][8], A[3][8], A[4][8], A[5][8], A[6][8], A[7][8], 1];
}

export function warpPerspective(src: Raster, quad: Point[], outW: number, outH: number): Raster {
  const dst: Point[] = [
    { x: 0, y: 0 },
    { x: outW - 1, y: 0 },
    { x: outW - 1, y: outH - 1 },
    { x: 0, y: outH - 1 },
  ];
  const h = solveHomography(dst, quad);
  const out = new Uint8Array(outW * outH * 4);
  const sw = src.width;
  const sh = src.height;
  const sd = src.data;
  let o = 0;
  for (let y = 0; y < outH; y++) {
    const bx = h[1] * y + h[2];
    const by = h[4] * y + h[5];
    const bw = h[7] * y + 1;
    for (let x = 0; x < outW; x++) {
      const w = h[6] * x + bw;
      let sx = (h[0] * x + bx) / w;
      let sy = (h[3] * x + by) / w;
      sx = sx < 0 ? 0 : sx > sw - 1 ? sw - 1 : sx;
      sy = sy < 0 ? 0 : sy > sh - 1 ? sh - 1 : sy;
      const x0 = sx | 0;
      const y0 = sy | 0;
      const x1 = x0 + 1 < sw ? x0 + 1 : x0;
      const y1 = y0 + 1 < sh ? y0 + 1 : y0;
      const fx = sx - x0;
      const fy = sy - y0;
      const i00 = (y0 * sw + x0) * 4;
      const i10 = (y0 * sw + x1) * 4;
      const i01 = (y1 * sw + x0) * 4;
      const i11 = (y1 * sw + x1) * 4;
      const w00 = (1 - fx) * (1 - fy);
      const w10 = fx * (1 - fy);
      const w01 = (1 - fx) * fy;
      const w11 = fx * fy;
      out[o++] = sd[i00] * w00 + sd[i10] * w10 + sd[i01] * w01 + sd[i11] * w11;
      out[o++] = sd[i00 + 1] * w00 + sd[i10 + 1] * w10 + sd[i01 + 1] * w01 + sd[i11 + 1] * w11;
      out[o++] = sd[i00 + 2] * w00 + sd[i10 + 2] * w10 + sd[i01 + 2] * w01 + sd[i11 + 2] * w11;
      out[o++] = 255;
    }
  }
  return { width: outW, height: outH, data: out };
}

/** Warps the (normalised) quad out of `src` into an upright rectangle with the natural aspect ratio. */
export function warpToRect(src: Raster, corners: Corners, maxOut: number): Raster {
  const q: Point[] = corners.map((c) => ({ x: c.x * (src.width - 1), y: c.y * (src.height - 1) }));
  const dist = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y);
  let w = Math.max(dist(q[0], q[1]), dist(q[3], q[2]));
  let h = Math.max(dist(q[0], q[3]), dist(q[1], q[2]));
  const s = Math.min(1, maxOut / Math.max(w, h));
  w = Math.max(2, Math.round(w * s));
  h = Math.max(2, Math.round(h * s));
  return warpPerspective(src, q, w, h);
}

export function rotateRaster(r: Raster, degrees: number): Raster {
  const deg = ((Math.round(degrees / 90) * 90) % 360 + 360) % 360;
  if (deg === 0) return r;
  const { width: w, height: h, data: s } = r;
  const swap = deg !== 180;
  const ow = swap ? h : w;
  const oh = swap ? w : h;
  const out = new Uint8Array(ow * oh * 4);
  for (let y = 0; y < oh; y++) {
    for (let x = 0; x < ow; x++) {
      let sx: number;
      let sy: number;
      if (deg === 90) {
        sx = y;
        sy = h - 1 - x;
      } else if (deg === 180) {
        sx = w - 1 - x;
        sy = h - 1 - y;
      } else {
        sx = w - 1 - y;
        sy = x;
      }
      const si = (sy * w + sx) * 4;
      const di = (y * ow + x) * 4;
      out[di] = s[si];
      out[di + 1] = s[si + 1];
      out[di + 2] = s[si + 2];
      out[di + 3] = s[si + 3];
    }
  }
  return { width: ow, height: oh, data: out };
}

/* ------------------------------------------------------------ edge detection */

function otsu(hist: number[], total: number): number {
  let sum = 0;
  for (let i = 0; i < 256; i++) sum += i * hist[i];
  let sumB = 0;
  let wB = 0;
  let best = 0;
  let threshold = 127;
  for (let t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB === 0) continue;
    const wF = total - wB;
    if (wF === 0) break;
    sumB += t * hist[t];
    const mB = sumB / wB;
    const mF = (sum - sumB) / wF;
    const between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      threshold = t;
    }
  }
  return threshold;
}

export function fullFrameCorners(inset = 0): Corners {
  return [
    { x: inset, y: inset },
    { x: 1 - inset, y: inset },
    { x: 1 - inset, y: 1 - inset },
    { x: inset, y: 1 - inset },
  ];
}

export function isFullFrame(c: Corners | null | undefined, tol = 0.006): boolean {
  if (!c) return true;
  const ref = fullFrameCorners();
  return c.every((p, i) => Math.abs(p.x - ref[i].x) < tol && Math.abs(p.y - ref[i].y) < tol);
}

/**
 * Finds the document quad in a (small) raster: Otsu split, the class that touches the
 * frame border least is the paper, erode noise, then take the four diagonal extremes.
 */
export function detectCornersFromRaster(r: Raster): Corners {
  const { width: w, height: h, data } = r;
  const lum = new Uint8Array(w * h);
  const hist: number[] = new Array(256).fill(0);
  for (let i = 0, p = 0; i < lum.length; i++, p += 4) {
    const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
    lum[i] = l;
    hist[l]++;
  }
  const t = otsu(hist, w * h);

  let borderHi = 0;
  let borderTotal = 0;
  for (let x = 0; x < w; x++) {
    borderTotal += 2;
    if (lum[x] > t) borderHi++;
    if (lum[(h - 1) * w + x] > t) borderHi++;
  }
  for (let y = 1; y < h - 1; y++) {
    borderTotal += 2;
    if (lum[y * w] > t) borderHi++;
    if (lum[y * w + w - 1] > t) borderHi++;
  }
  const docIsBright = borderHi / borderTotal < 0.5;

  const mask = new Uint8Array(w * h);
  for (let i = 0; i < mask.length; i++) mask[i] = (lum[i] > t) === docIsBright ? 1 : 0;

  const e = 2;
  let minSum = Infinity;
  let maxSum = -Infinity;
  let minDiff = Infinity;
  let maxDiff = -Infinity;
  let tl: Point = { x: 0, y: 0 };
  let br: Point = { x: w - 1, y: h - 1 };
  let tr: Point = { x: w - 1, y: 0 };
  let bl: Point = { x: 0, y: h - 1 };
  let count = 0;
  for (let y = e; y < h - e; y++) {
    for (let x = e; x < w - e; x++) {
      const i = y * w + x;
      if (!mask[i] || !mask[i - e] || !mask[i + e] || !mask[i - e * w] || !mask[i + e * w]) continue;
      count++;
      const s = x + y;
      const d = x - y;
      if (s < minSum) {
        minSum = s;
        tl = { x, y };
      }
      if (s > maxSum) {
        maxSum = s;
        br = { x, y };
      }
      if (d > maxDiff) {
        maxDiff = d;
        tr = { x, y };
      }
      if (d < minDiff) {
        minDiff = d;
        bl = { x, y };
      }
    }
  }
  const fallback = fullFrameCorners(0.03);
  if (count < w * h * 0.1) return fallback;

  const quad = [tl, tr, br, bl];
  let area = 0;
  for (let i = 0; i < 4; i++) {
    const a = quad[i];
    const b = quad[(i + 1) % 4];
    area += a.x * b.y - b.x * a.y;
  }
  area = Math.abs(area) / 2;
  if (area < w * h * 0.12) return fallback;

  const cx = (tl.x + tr.x + br.x + bl.x) / 4;
  const cy = (tl.y + tr.y + br.y + bl.y) / 4;
  const pad = 0.006;
  const norm = (p: Point): Point => {
    const nx = p.x / (w - 1);
    const ny = p.y / (h - 1);
    const dx = nx - cx / (w - 1);
    const dy = ny - cy / (h - 1);
    const len = Math.hypot(dx, dy) || 1;
    return {
      x: Math.min(1, Math.max(0, nx + (dx / len) * pad)),
      y: Math.min(1, Math.max(0, ny + (dy / len) * pad)),
    };
  };
  return [norm(tl), norm(tr), norm(br), norm(bl)];
}

/* ------------------------------------------------------------------ filters */

function sepFilter(a: Float32Array, w: number, h: number, rad: number, mode: 'max' | 'mean'): Float32Array {
  const tmp = new Float32Array(a.length);
  const out = new Float32Array(a.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = mode === 'max' ? -Infinity : 0;
      let n = 0;
      for (let k = -rad; k <= rad; k++) {
        const xx = x + k;
        if (xx < 0 || xx >= w) continue;
        const v = a[y * w + xx];
        if (mode === 'max') {
          if (v > acc) acc = v;
        } else {
          acc += v;
        }
        n++;
      }
      tmp[y * w + x] = mode === 'max' ? acc : acc / n;
    }
  }
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = mode === 'max' ? -Infinity : 0;
      let n = 0;
      for (let k = -rad; k <= rad; k++) {
        const yy = y + k;
        if (yy < 0 || yy >= h) continue;
        const v = tmp[yy * w + x];
        if (mode === 'max') {
          if (v > acc) acc = v;
        } else {
          acc += v;
        }
        n++;
      }
      out[y * w + x] = mode === 'max' ? acc : acc / n;
    }
  }
  return out;
}

interface Illum {
  g: Float32Array;
  gw: number;
  gh: number;
  s: number;
}

/** Estimates the paper brightness field (dilate away the ink, then blur) to remove shadows. */
function illuminationMap(src: Raster): Illum {
  const s = Math.max(1, Math.round(Math.max(src.width, src.height) / 320));
  const gw = Math.max(1, Math.floor(src.width / s));
  const gh = Math.max(1, Math.floor(src.height / s));
  let a = new Float32Array(gw * gh);
  for (let gy = 0; gy < gh; gy++) {
    for (let gx = 0; gx < gw; gx++) {
      const p = ((gy * s + (s >> 1)) * src.width + gx * s + (s >> 1)) * 4;
      a[gy * gw + gx] = (src.data[p] * 77 + src.data[p + 1] * 150 + src.data[p + 2] * 29) / 256;
    }
  }
  a = sepFilter(a, gw, gh, 3, 'max');
  a = sepFilter(a, gw, gh, 6, 'mean');
  return { g: a, gw, gh, s };
}

function buildLut(brightness: number, contrast: number): Uint8Array {
  const lut = new Uint8Array(256);
  const c = contrast * 1.5;
  const f = (259 * (c + 255)) / (255 * (259 - c));
  const add = brightness * 1.6;
  for (let i = 0; i < 256; i++) {
    const v = f * (i - 128) + 128 + add;
    lut[i] = v < 0 ? 0 : v > 255 ? 255 : v;
  }
  return lut;
}

const LIGHTEN_LUT = (() => {
  const lut = new Uint8Array(256);
  for (let i = 0; i < 256; i++) {
    const v = 255 * Math.pow(i / 255, 0.62) * 1.04 + 6;
    lut[i] = v > 255 ? 255 : v;
  }
  return lut;
})();

const c255 = (v: number): number => (v < 0 ? 0 : v > 255 ? 255 : v);

/** Smoothstep on the paper/ink ratio: <0.5 -> ink, >0.93 -> clean white board. */
const wbCurve = (ratio: number): number => {
  let t = (ratio - 0.5) / 0.43;
  t = t < 0 ? 0 : t > 1 ? 1 : t;
  return 255 * t * t * (3 - 2 * t);
};

/** Returns a new raster with the preset + brightness/contrast (-100..100) applied. */
export function applyFilter(src: Raster, preset: FilterPreset, brightness = 0, contrast = 0): Raster {
  const out = new Uint8Array(src.data);
  if (preset === 'original' && !brightness && !contrast) {
    return { width: src.width, height: src.height, data: out };
  }
  const lut = buildLut(brightness, contrast);
  const w = src.width;
  const needIllum = preset === 'magic' || preset === 'bw' || preset === 'whiteboard';
  const illum = needIllum ? illuminationMap(src) : null;
  const xi = new Int32Array(w);
  if (illum) for (let x = 0; x < w; x++) xi[x] = Math.min(illum.gw - 1, (x / illum.s) | 0);

  for (let y = 0; y < src.height; y++) {
    const rowBase = illum ? Math.min(illum.gh - 1, (y / illum.s) | 0) * illum.gw : 0;
    let p = y * w * 4;
    for (let x = 0; x < w; x++, p += 4) {
      let r = out[p];
      let g = out[p + 1];
      let b = out[p + 2];
      if (preset === 'gray') {
        const l = r * 0.299 + g * 0.587 + b * 0.114;
        r = g = b = l;
      } else if (preset === 'lighten') {
        r = LIGHTEN_LUT[r];
        g = LIGHTEN_LUT[g];
        b = LIGHTEN_LUT[b];
      } else if (illum) {
        const ill = illum.g[rowBase + xi[x]];
        if (preset === 'magic') {
          const gain = Math.min(2.4, 240 / Math.max(ill, 60));
          r = (r * gain - 22) * 1.18;
          g = (g * gain - 22) * 1.18;
          b = (b * gain - 22) * 1.18;
          r = c255(r);
          g = c255(g);
          b = c255(b);
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          r = l + (r - l) * 1.25;
          g = l + (g - l) * 1.25;
          b = l + (b - l) * 1.25;
        } else if (preset === 'whiteboard') {
          // Divide by the local board brightness: glare hot-spots and uneven lighting both
          // collapse to white, while marker ink keeps its hue. Then snap + saturate.
          const k = 1 / Math.max(ill, 50);
          r = wbCurve(r * k);
          g = wbCurve(g * k);
          b = wbCurve(b * k);
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          r = c255(l + (r - l) * 1.35);
          g = c255(l + (g - l) * 1.35);
          b = c255(l + (b - l) * 1.35);
        } else {
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          const ratio = l / Math.max(ill, 40);
          let t = (ratio - 0.55) / 0.3;
          t = t < 0 ? 0 : t > 1 ? 1 : t;
          const v = 255 * t * t * (3 - 2 * t);
          r = g = b = v;
        }
      }
      out[p] = lut[c255(r) | 0];
      out[p + 1] = lut[c255(g) | 0];
      out[p + 2] = lut[c255(b) | 0];
    }
  }
  return { width: src.width, height: src.height, data: out };
}

/* ---------------------------------------------------------------- compositing */

/** Alpha-blends `src` (scaled to dw x dh) onto `dest` at (dx, dy). Premultiplied bilinear sampling. */
export function drawImage(dest: Raster, src: Raster, dx: number, dy: number, dw: number, dh: number): void {
  const x0 = Math.max(0, Math.floor(dx));
  const y0 = Math.max(0, Math.floor(dy));
  const x1 = Math.min(dest.width, Math.ceil(dx + dw));
  const y1 = Math.min(dest.height, Math.ceil(dy + dh));
  const kx = src.width / dw;
  const ky = src.height / dh;
  const sd = src.data;
  const dd = dest.data;
  for (let y = y0; y < y1; y++) {
    let v = (y + 0.5 - dy) * ky - 0.5;
    v = v < 0 ? 0 : v > src.height - 1 ? src.height - 1 : v;
    const sy0 = v | 0;
    const sy1 = sy0 + 1 < src.height ? sy0 + 1 : sy0;
    const fy = v - sy0;
    for (let x = x0; x < x1; x++) {
      let u = (x + 0.5 - dx) * kx - 0.5;
      u = u < 0 ? 0 : u > src.width - 1 ? src.width - 1 : u;
      const sx0 = u | 0;
      const sx1 = sx0 + 1 < src.width ? sx0 + 1 : sx0;
      const fx = u - sx0;
      const idx = [
        (sy0 * src.width + sx0) * 4,
        (sy0 * src.width + sx1) * 4,
        (sy1 * src.width + sx0) * 4,
        (sy1 * src.width + sx1) * 4,
      ];
      const wt = [(1 - fx) * (1 - fy), fx * (1 - fy), (1 - fx) * fy, fx * fy];
      let A = 0;
      let R = 0;
      let G = 0;
      let B = 0;
      for (let k = 0; k < 4; k++) {
        const a = (sd[idx[k] + 3] / 255) * wt[k];
        A += a;
        R += sd[idx[k]] * a;
        G += sd[idx[k] + 1] * a;
        B += sd[idx[k] + 2] * a;
      }
      if (A <= 0.001) continue;
      const di = (y * dest.width + x) * 4;
      const inv = 1 - A;
      dd[di] = dd[di] * inv + R;
      dd[di + 1] = dd[di + 1] * inv + G;
      dd[di + 2] = dd[di + 2] * inv + B;
      dd[di + 3] = Math.min(255, dd[di + 3] * inv + 255 * A);
    }
  }
}

export function fillRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  rgba: [number, number, number, number],
): void {
  const x0 = Math.max(0, Math.round(x));
  const y0 = Math.max(0, Math.round(y));
  const x1 = Math.min(r.width, Math.round(x + w));
  const y1 = Math.min(r.height, Math.round(y + h));
  for (let yy = y0; yy < y1; yy++) {
    for (let xx = x0; xx < x1; xx++) {
      const i = (yy * r.width + xx) * 4;
      r.data[i] = rgba[0];
      r.data[i + 1] = rgba[1];
      r.data[i + 2] = rgba[2];
      r.data[i + 3] = rgba[3];
    }
  }
}

export function strokeRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  t: number,
  rgba: [number, number, number, number],
): void {
  fillRect(r, x, y, w, t, rgba);
  fillRect(r, x, y + h - t, w, t, rgba);
  fillRect(r, x, y, t, h, rgba);
  fillRect(r, x + w - t, y, t, h, rgba);
}

/** Multiplies a region by a colour (a real highlighter: dark ink stays readable). */
export function multiplyRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  rgb: [number, number, number],
): void {
  const x0 = Math.max(0, Math.round(x));
  const y0 = Math.max(0, Math.round(y));
  const x1 = Math.min(r.width, Math.round(x + w));
  const y1 = Math.min(r.height, Math.round(y + h));
  for (let yy = y0; yy < y1; yy++) {
    for (let xx = x0; xx < x1; xx++) {
      const i = (yy * r.width + xx) * 4;
      r.data[i] = (r.data[i] * rgb[0]) / 255;
      r.data[i + 1] = (r.data[i + 1] * rgb[1]) / 255;
      r.data[i + 2] = (r.data[i + 2] * rgb[2]) / 255;
    }
  }
}

/* ------------------------------------------------------------- smart erase */

/** Rasterises brush strokes into a 0/1 mask the size of the image. */
export function buildStrokeMask(w: number, h: number, strokes: EraseStroke[]): Uint8Array {
  const mask = new Uint8Array(w * h);
  const stamp = (cx: number, cy: number, rad: number) => {
    const x0 = Math.max(0, Math.floor(cx - rad));
    const x1 = Math.min(w - 1, Math.ceil(cx + rad));
    const y0 = Math.max(0, Math.floor(cy - rad));
    const y1 = Math.min(h - 1, Math.ceil(cy + rad));
    const r2 = rad * rad;
    for (let y = y0; y <= y1; y++) {
      for (let x = x0; x <= x1; x++) {
        const dx = x - cx;
        const dy = y - cy;
        if (dx * dx + dy * dy <= r2) mask[y * w + x] = 1;
      }
    }
  };
  for (const s of strokes) {
    const rad = Math.max(1.5, s.r * w) + 1.5; // small safety margin to swallow soft edges
    const pts = s.pts.map((p) => ({ x: p.x * w, y: p.y * h }));
    if (pts.length === 1) stamp(pts[0].x, pts[0].y, rad);
    for (let i = 1; i < pts.length; i++) {
      const a = pts[i - 1];
      const b = pts[i];
      const steps = Math.max(1, Math.ceil(Math.hypot(b.x - a.x, b.y - a.y) / (rad / 2)));
      for (let k = 0; k <= steps; k++) {
        const t = k / steps;
        stamp(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, rad);
      }
    }
  }
  return mask;
}

/**
 * Fills the masked pixels from the outside in (onion-peel inpainting). Each new pixel averages the
 * brightest nearby known pixels, so the hole is filled with the surrounding paper colour instead of
 * dragging in dark text or a shadow edge.
 */
export function inpaintMask(r: Raster, mask: Uint8Array): void {
  const { width: w, height: h, data } = r;
  const total = w * h;
  const known = new Uint8Array(total);
  let masked = 0;
  for (let i = 0; i < total; i++) {
    if (mask[i]) masked++;
    else known[i] = 1;
  }
  if (masked === 0 || masked === total) return;

  const queued = new Uint8Array(total);
  let frontier: number[] = [];
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = y * w + x;
      if (known[i]) continue;
      if (
        (x > 0 && known[i - 1]) ||
        (x < w - 1 && known[i + 1]) ||
        (y > 0 && known[i - w]) ||
        (y < h - 1 && known[i + w])
      ) {
        frontier.push(i);
        queued[i] = 1;
      }
    }
  }

  const R = 2;
  while (frontier.length) {
    const fills = new Uint8Array(frontier.length * 3);
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const x = idx % w;
      const y = (idx / w) | 0;
      let maxL = -1;
      for (let dy = -R; dy <= R; dy++) {
        const ny = y + dy;
        if (ny < 0 || ny >= h) continue;
        for (let dx = -R; dx <= R; dx++) {
          const nx = x + dx;
          if (nx < 0 || nx >= w) continue;
          const j = ny * w + nx;
          if (!known[j]) continue;
          const p = j * 4;
          const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
          if (l > maxL) maxL = l;
        }
      }
      let sr = 0;
      let sg = 0;
      let sb = 0;
      let c = 0;
      for (let dy = -R; dy <= R; dy++) {
        const ny = y + dy;
        if (ny < 0 || ny >= h) continue;
        for (let dx = -R; dx <= R; dx++) {
          const nx = x + dx;
          if (nx < 0 || nx >= w) continue;
          const j = ny * w + nx;
          if (!known[j]) continue;
          const p = j * 4;
          const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
          if (l < maxL - 40) continue;
          sr += data[p];
          sg += data[p + 1];
          sb += data[p + 2];
          c++;
        }
      }
      if (c > 0) {
        fills[n * 3] = sr / c;
        fills[n * 3 + 1] = sg / c;
        fills[n * 3 + 2] = sb / c;
      } else {
        fills[n * 3] = fills[n * 3 + 1] = fills[n * 3 + 2] = 255;
      }
    }
    const next: number[] = [];
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const p = idx * 4;
      data[p] = fills[n * 3];
      data[p + 1] = fills[n * 3 + 1];
      data[p + 2] = fills[n * 3 + 2];
      data[p + 3] = 255;
      known[idx] = 1;
    }
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const x = idx % w;
      const y = (idx / w) | 0;
      const cand = [x > 0 ? idx - 1 : -1, x < w - 1 ? idx + 1 : -1, y > 0 ? idx - w : -1, y < h - 1 ? idx + w : -1];
      for (const j of cand) {
        if (j >= 0 && !known[j] && !queued[j]) {
          queued[j] = 1;
          next.push(j);
        }
      }
    }
    frontier = next;
  }
}
