/**
 * Pro tools, rebuilt locally: ID card / book layouts, reusable e-signatures and stamps,
 * redaction + highlight. All pixel work uses pixelEngine, all OCR uses ML Kit on-device.
 */
import * as ImageManipulator from 'expo-image-manipulator';
import TextRecognition from '@react-native-ml-kit/text-recognition';
import UPNG from 'upng-js';
import { fromByteArray, toByteArray } from 'base64-js';
import type { EraseStroke, Rect } from '../types';
import {
  TMP_DIR,
  base64ToFile,
  buildStrokeMask,
  drawImage,
  ensureDir,
  fileToBase64,
  fillRect,
  getImageSize,
  inpaintMask,
  loadRaster,
  multiplyRect,
  newRaster,
  normalizeImage,
  saveRaster,
  strokeRect,
  uid,
  type Raster,
} from './pixelEngine';

/* --------------------------------------------------------- ID card / book mode */

// A4 at 150 dpi
const A4_W = 1240;
const A4_H = 1754;

function containFit(sw: number, sh: number, maxW: number, maxH: number): { w: number; h: number } {
  const s = Math.min(maxW / sw, maxH / sh);
  return { w: sw * s, h: sh * s };
}

/** Front on top, back below, centred on one white A4 portrait page with a thin border. */
export async function buildIdCardPage(frontUri: string, backUri: string): Promise<string> {
  const [front, back] = await Promise.all([loadRaster(frontUri, 1400), loadRaster(backUri, 1400)]);
  const page = newRaster(A4_W, A4_H, [255, 255, 255, 255]);
  const maxW = A4_W * 0.66;
  const maxH = A4_H * 0.36;
  const slots: [Raster, number][] = [
    [front, A4_H * 0.08],
    [back, A4_H * 0.54],
  ];
  for (const [img, top] of slots) {
    const { w, h } = containFit(img.width, img.height, maxW, maxH);
    const x = (A4_W - w) / 2;
    drawImage(page, img, x, top, w, h);
    strokeRect(page, x - 2, top - 2, w + 4, h + 4, 2, [190, 190, 190, 255]);
  }
  return saveRaster(page, 'idcard', 92);
}

/** Two book pages side by side on one landscape A4 sheet. */
export async function buildBookSpreadPage(leftUri: string, rightUri: string): Promise<string> {
  const [left, right] = await Promise.all([loadRaster(leftUri, 1600), loadRaster(rightUri, 1600)]);
  const page = newRaster(A4_H, A4_W, [255, 255, 255, 255]); // landscape
  const margin = A4_H * 0.03;
  const slotW = (A4_H - margin * 3) / 2;
  const slotH = A4_W - margin * 2;
  [left, right].forEach((img, i) => {
    const { w, h } = containFit(img.width, img.height, slotW, slotH);
    drawImage(page, img, margin + i * (slotW + margin) + (slotW - w) / 2, margin + (slotH - h) / 2, w, h);
  });
  return saveRaster(page, 'book', 92);
}

/** Splits a photographed two-page spread down the middle into two page images. */
export async function splitSpread(uri: string): Promise<[string, string]> {
  const n = await normalizeImage(uri);
  const half = Math.floor(n.width / 2);
  const crop = (originX: number, width: number) =>
    ImageManipulator.manipulateAsync(n.uri, [{ crop: { originX, originY: 0, width, height: n.height } }], {
      compress: 0.92,
      format: ImageManipulator.SaveFormat.JPEG,
    });
  const left = await crop(0, half);
  const right = await crop(half, n.width - half);
  return [left.uri, right.uri];
}

/* ------------------------------------------------------- signatures + stamps */

/** Converts the data URI from react-native-signature-canvas into a PNG file. */
export async function saveSignatureDataUri(dataUri: string): Promise<string> {
  await ensureDir(TMP_DIR);
  const b64 = dataUri.replace(/^data:image\/\w+;base64,/, '');
  return base64ToFile(b64, `${TMP_DIR}sig-${uid()}.png`);
}

/** Normalises any picked image into a transparent-capable PNG stamp. */
export async function importStampImage(uri: string): Promise<string> {
  const res = await ImageManipulator.manipulateAsync(uri, [{ resize: { width: 700 } }], {
    format: ImageManipulator.SaveFormat.PNG,
  });
  return res.uri;
}

// 5x7 bitmap font, rows top-to-bottom, '1' = ink.
const FONT: Record<string, string> = {
  A: '01110,10001,10001,11111,10001,10001,10001',
  B: '11110,10001,10001,11110,10001,10001,11110',
  C: '01110,10001,10000,10000,10000,10001,01110',
  D: '11100,10010,10001,10001,10001,10010,11100',
  E: '11111,10000,10000,11110,10000,10000,11111',
  F: '11111,10000,10000,11110,10000,10000,10000',
  G: '01110,10001,10000,10111,10001,10001,01111',
  H: '10001,10001,10001,11111,10001,10001,10001',
  I: '01110,00100,00100,00100,00100,00100,01110',
  J: '00111,00010,00010,00010,00010,10010,01100',
  K: '10001,10010,10100,11000,10100,10010,10001',
  L: '10000,10000,10000,10000,10000,10000,11111',
  M: '10001,11011,10101,10101,10001,10001,10001',
  N: '10001,11001,10101,10011,10001,10001,10001',
  O: '01110,10001,10001,10001,10001,10001,01110',
  P: '11110,10001,10001,11110,10000,10000,10000',
  Q: '01110,10001,10001,10001,10101,10010,01101',
  R: '11110,10001,10001,11110,10100,10010,10001',
  S: '01111,10000,10000,01110,00001,00001,11110',
  T: '11111,00100,00100,00100,00100,00100,00100',
  U: '10001,10001,10001,10001,10001,10001,01110',
  V: '10001,10001,10001,10001,10001,01010,00100',
  W: '10001,10001,10001,10101,10101,11011,10001',
  X: '10001,10001,01010,00100,01010,10001,10001',
  Y: '10001,10001,01010,00100,00100,00100,00100',
  Z: '11111,00001,00010,00100,01000,10000,11111',
  '0': '01110,10001,10011,10101,11001,10001,01110',
  '1': '00100,01100,00100,00100,00100,00100,01110',
  '2': '01110,10001,00001,00010,00100,01000,11111',
  '3': '11110,00001,00001,01110,00001,00001,11110',
  '4': '00010,00110,01010,10010,11111,00010,00010',
  '5': '11111,10000,11110,00001,00001,10001,01110',
  '6': '00110,01000,10000,11110,10001,10001,01110',
  '7': '11111,00001,00010,00100,01000,01000,01000',
  '8': '01110,10001,10001,01110,10001,10001,01110',
  '9': '01110,10001,10001,01111,00001,00010,01100',
  '-': '00000,00000,00000,11111,00000,00000,00000',
  '.': '00000,00000,00000,00000,00000,01100,01100',
  ':': '00000,01100,01100,00000,01100,01100,00000',
  '/': '00001,00010,00010,00100,01000,01000,10000',
  '!': '00100,00100,00100,00100,00100,00000,00100',
  ' ': '00000,00000,00000,00000,00000,00000,00000',
};

function hexToRgb(hex: string): [number, number, number] {
  const h = hex.replace('#', '');
  return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)];
}

async function rasterToPngFile(r: Raster, prefix: string): Promise<string> {
  await ensureDir(TMP_DIR);
  const buf: ArrayBuffer = UPNG.encode([r.data.buffer], r.width, r.height, 0);
  return base64ToFile(fromByteArray(new Uint8Array(buf)), `${TMP_DIR}${prefix}-${uid()}.png`);
}

/** Renders a bordered text stamp (e.g. PAID, APPROVED, a date) to a transparent PNG. */
export async function createTextStamp(text: string, colorHex: string): Promise<string> {
  const t = text.toUpperCase().slice(0, 20);
  const k = 8; // pixels per font dot
  const glyphW = 5 * k;
  const gap = k;
  const pad = 4 * k;
  const bw = k; // border thickness
  const textW = t.length * (glyphW + gap) - gap;
  const textH = 7 * k;
  const W = textW + pad * 2 + bw * 4;
  const H = textH + pad * 2 + bw * 4;
  const [R, G, B] = hexToRgb(colorHex);
  const ink: [number, number, number, number] = [R, G, B, 255];
  const r = newRaster(W, H, [0, 0, 0, 0]);
  strokeRect(r, 0, 0, W, H, bw, ink);
  strokeRect(r, bw * 2, bw * 2, W - bw * 4, H - bw * 4, Math.max(2, bw / 2), ink);
  let cx = bw * 2 + pad;
  const cy = bw * 2 + pad;
  for (const ch of t) {
    const rows = (FONT[ch] ?? FONT[' ']).split(',');
    for (let ry = 0; ry < 7; ry++) {
      for (let rx = 0; rx < 5; rx++) {
        if (rows[ry][rx] === '1') fillRect(r, cx + rx * k, cy + ry * k, k, k, ink);
      }
    }
    cx += glyphW + gap;
  }
  return rasterToPngFile(r, 'stamp');
}

async function loadPngRaster(uri: string): Promise<Raster> {
  const u8 = toByteArray(await fileToBase64(uri));
  const buf = u8.buffer.slice(u8.byteOffset, u8.byteOffset + u8.byteLength);
  const png = UPNG.decode(buf);
  const rgba = new Uint8Array(UPNG.toRGBA8(png)[0]);
  return { width: png.width, height: png.height, data: rgba };
}

/**
 * Composites a signature / stamp PNG onto a page. (cx, cy) is the overlay centre and
 * widthFrac its width, both relative to the page.
 */
export async function applyOverlay(
  pageUri: string,
  assetUri: string,
  placement: { cx: number; cy: number; widthFrac: number },
): Promise<{ uri: string; width: number; height: number }> {
  const [page, overlay] = await Promise.all([loadRaster(pageUri, 3000), loadPngRaster(assetUri)]);
  const w = page.width * placement.widthFrac;
  const h = (w * overlay.height) / overlay.width;
  drawImage(page, overlay, placement.cx * page.width - w / 2, placement.cy * page.height - h / 2, w, h);
  const uri = await saveRaster(page, 'signed', 92);
  return { uri, width: page.width, height: page.height };
}

/* ---------------------------------------------------- redaction + highlighting */

/**
 * Permanently burns marks into the pixels. 'redact' paints solid black, 'highlight' multiplies
 * a yellow so the text underneath stays readable.
 */
export async function applyMarks(
  pageUri: string,
  rects: Rect[],
  mode: 'redact' | 'highlight',
): Promise<{ uri: string; width: number; height: number }> {
  const page = await loadRaster(pageUri, 3000);
  for (const r of rects) {
    const x = r.x * page.width;
    const y = r.y * page.height;
    const w = r.w * page.width;
    const h = r.h * page.height;
    if (mode === 'redact') fillRect(page, x, y, w, h, [0, 0, 0, 255]);
    else multiplyRect(page, x, y, w, h, [255, 238, 70]);
  }
  const uri = await saveRaster(page, mode === 'redact' ? 'redacted' : 'highlight', 92);
  return { uri, width: page.width, height: page.height };
}

/** Uses on-device OCR to find every occurrence of a word / phrase and return normalised boxes. */
export async function findTextBoxes(pageUri: string, term: string): Promise<Rect[]> {
  const needle = term.trim().toLowerCase();
  if (!needle) return [];
  const { width, height } = await getImageSize(pageUri);
  const res = await TextRecognition.recognize(pageUri);
  const out: Rect[] = [];
  const wholeLine = /\s/.test(needle);
  for (const block of res.blocks ?? []) {
    for (const line of block.lines ?? []) {
      const candidates = wholeLine ? [line] : line.elements ?? [];
      for (const c of candidates) {
        if (c.text.toLowerCase().includes(needle) && c.frame) {
          const padX = c.frame.width * 0.04;
          const padY = c.frame.height * 0.12;
          out.push({
            x: Math.max(0, (c.frame.left - padX) / width),
            y: Math.max(0, (c.frame.top - padY) / height),
            w: Math.min(1, (c.frame.width + padX * 2) / width),
            h: Math.min(1, (c.frame.height + padY * 2) / height),
          });
        }
      }
    }
  }
  return out;
}

/* ------------------------------------------------------------- smart eraser */

/** Paints over fingers, staples and edge shadows with the surrounding paper colour. */
export async function smartEraseImage(
  pageUri: string,
  strokes: EraseStroke[],
): Promise<{ uri: string; width: number; height: number }> {
  const page = await loadRaster(pageUri, 3000);
  inpaintMask(page, buildStrokeMask(page.width, page.height, strokes));
  const uri = await saveRaster(page, 'erased', 92);
  return { uri, width: page.width, height: page.height };
}
