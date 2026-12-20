/**
 * PDF generation and manipulation with pdf-lib. Pure JS, offline, and the output carries
 * no watermark, no branding and no hidden pages.
 */
import { PDFDocument, StandardFonts, degrees, rgb } from 'pdf-lib';
import * as ImageManipulator from 'expo-image-manipulator';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import type { PageSize } from '../types';
import * as storage from './storageService';
import { ensureDir, fileToBase64, base64ToFile } from './pixelEngine';

const A4: [number, number] = [595.28, 841.89];
const LETTER: [number, number] = [612, 792];
const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;

export interface PdfPageInput {
  uri: string;
  width: number;
  height: number;
}

export type PdfQuality = 'hd' | 'balanced' | 'small';
export type PdfOrientation = 'auto' | 'portrait' | 'landscape';

export interface PdfExportOptions {
  size: PageSize;
  /** Ignored for size = auto (pages follow each image). */
  orientation: PdfOrientation;
  quality: PdfQuality;
  /** Adds a "Page X of Y" footer to every page. */
  pageNumbers: boolean;
  /** Diagonal text watermark; empty string = none. */
  watermark: string;
}

export const DEFAULT_PDF_OPTIONS: PdfExportOptions = {
  size: 'a4',
  orientation: 'auto',
  quality: 'balanced',
  pageNumbers: false,
  watermark: '',
};

/** Longest-edge cap and JPEG quality per preset. HD embeds the stored page untouched. */
const QUALITY_PRESETS: Record<PdfQuality, { edge: number; q: number } | null> = {
  hd: null,
  balanced: { edge: 1700, q: 0.75 },
  small: { edge: 1200, q: 0.55 },
};

export const QUALITY_LABELS: Record<PdfQuality, string> = {
  hd: 'HD',
  balanced: 'Balanced',
  small: 'Small (email)',
};

export async function loadPdfDefaults(): Promise<PdfExportOptions> {
  try {
    const raw = await storage.getSetting('pdfOptions', '');
    return raw ? { ...DEFAULT_PDF_OPTIONS, ...(JSON.parse(raw) as Partial<PdfExportOptions>) } : { ...DEFAULT_PDF_OPTIONS };
  } catch {
    return { ...DEFAULT_PDF_OPTIONS };
  }
}

export async function savePdfDefaults(o: PdfExportOptions): Promise<void> {
  await storage.setSetting('pdfOptions', JSON.stringify(o));
}

export function safeName(name: string, fallback = 'Scan'): string {
  return name.replace(/[\\/:*?"<>|#&'()]+/g, '').trim() || fallback;
}

async function writePdf(pdf: PDFDocument, name: string): Promise<string> {
  await ensureDir(EXPORT_DIR);
  const b64 = await pdf.saveAsBase64();
  return base64ToFile(b64, `${EXPORT_DIR}${safeName(name)}.pdf`);
}

/** Downscales / recompresses a page for the Balanced and Small presets (native, fast). */
async function prepareImage(p: PdfPageInput, quality: PdfQuality): Promise<string> {
  const preset = QUALITY_PRESETS[quality];
  if (!preset) return fileToBase64(p.uri);
  const longest = Math.max(p.width, p.height);
  const actions: ImageManipulator.Action[] =
    longest > preset.edge ? [{ resize: p.width >= p.height ? { width: preset.edge } : { height: preset.edge } }] : [];
  const res = await ImageManipulator.manipulateAsync(p.uri, actions, {
    compress: preset.q,
    format: ImageManipulator.SaveFormat.JPEG,
  });
  return fileToBase64(res.uri);
}

/** Standard PDF fonts only cover Latin-1, so anything else is dropped from the watermark. */
const latinOnly = (t: string): string => t.replace(/[^\x20-\x7E\u00A0-\u00FF]/g, '').trim().slice(0, 40);

/**
 * Builds a multi-page PDF: A4 / Letter / Auto, portrait / landscape, quality preset,
 * optional "Page X of Y" footers and a diagonal text watermark. Adds nothing else.
 */
export async function buildPdf(
  pages: PdfPageInput[],
  title: string,
  options: Partial<PdfExportOptions> = {},
): Promise<string> {
  if (!pages.length) throw new Error('There are no pages to export.');
  const opts: PdfExportOptions = { ...DEFAULT_PDF_OPTIONS, ...options };
  const watermark = latinOnly(opts.watermark);
  if (opts.watermark.trim() && !watermark) throw new Error('The watermark may only contain Latin letters, digits and punctuation.');

  const pdf = await PDFDocument.create();
  pdf.setTitle(title);
  pdf.setProducer('OpenScan Pro');
  pdf.setCreator('OpenScan Pro');
  const font = await pdf.embedFont(StandardFonts.Helvetica);
  const footerBand = opts.pageNumbers ? 22 : 0;

  for (let i = 0; i < pages.length; i++) {
    const p = pages[i];
    const b64 = await prepareImage(p, opts.quality);
    let img;
    try {
      img = await pdf.embedJpg(b64);
    } catch {
      img = await pdf.embedPng(b64);
    }
    const iw = img.width;
    const ih = img.height;
    let pw: number;
    let ph: number;
    if (opts.size === 'auto') {
      pw = A4[0];
      ph = (A4[0] * ih) / iw + footerBand;
    } else {
      const base = opts.size === 'a4' ? A4 : LETTER;
      const landscape = opts.orientation === 'auto' ? iw > ih : opts.orientation === 'landscape';
      pw = landscape ? base[1] : base[0];
      ph = landscape ? base[0] : base[1];
    }
    const margin = opts.size === 'auto' ? 0 : 12;
    const availH = ph - margin * 2 - footerBand;
    const s = Math.min((pw - margin * 2) / iw, availH / ih);
    const dw = iw * s;
    const dh = ih * s;
    const page = pdf.addPage([pw, ph]);
    page.drawImage(img, { x: (pw - dw) / 2, y: footerBand + margin + (availH - dh) / 2, width: dw, height: dh });

    if (watermark) {
      const unit = font.widthOfTextAtSize(watermark, 1) || 1;
      const size = Math.min(110, Math.max(14, (0.62 * Math.hypot(pw, ph)) / unit));
      const tw = unit * size;
      const theta = Math.atan2(ph, pw); // follows the page diagonal
      const half = size * 0.35;
      page.drawText(watermark, {
        x: pw / 2 - (tw / 2) * Math.cos(theta) + half * Math.sin(theta),
        y: ph / 2 - (tw / 2) * Math.sin(theta) - half * Math.cos(theta),
        size,
        font,
        color: rgb(0.45, 0.45, 0.45),
        opacity: 0.28,
        rotate: degrees((theta * 180) / Math.PI),
      });
    }
    if (opts.pageNumbers) {
      const label = `Page ${i + 1} of ${pages.length}`;
      const lw = font.widthOfTextAtSize(label, 9);
      page.drawText(label, { x: (pw - lw) / 2, y: 8, size: 9, font, color: rgb(0.35, 0.35, 0.35) });
    }
  }
  return writePdf(pdf, title);
}

export async function exportDocumentPdf(docId: number, options: Partial<PdfExportOptions> = {}): Promise<string> {
  const doc = await storage.getDocument(docId);
  if (!doc) throw new Error('Document not found');
  const pages = await storage.listPages(docId);
  const opts: PdfExportOptions = { ...DEFAULT_PDF_OPTIONS, size: doc.pageSize, ...options };
  const uri = await buildPdf(
    pages.map((p) => ({ uri: p.uri, width: p.width, height: p.height })),
    doc.title,
    opts,
  );
  const extras = [opts.pageNumbers ? 'page numbers' : '', opts.watermark.trim() ? 'watermark' : ''].filter(Boolean).join(', ');
  await storage.logHistory(
    docId,
    doc.title,
    'export-pdf',
    `${pages.length} page(s), ${opts.size.toUpperCase()}, ${QUALITY_LABELS[opts.quality]}${extras ? ', ' + extras : ''}`,
  );
  return uri;
}

export async function sharePdf(uri: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType: 'application/pdf', UTI: 'com.adobe.pdf', dialogTitle: 'Share PDF' });
}

/** Saves a file into a folder the user picks (Android Storage Access Framework). Returns the saved uri or null. */
export async function saveToDevice(uri: string, name: string, mime = 'application/pdf'): Promise<string | null> {
  const saf = FileSystem.StorageAccessFramework;
  const perm = await saf.requestDirectoryPermissionsAsync();
  if (!perm.granted) return null;
  const dest = await saf.createFileAsync(perm.directoryUri, safeName(name).replace(/\.pdf$/i, ''), mime);
  await saf.writeAsStringAsync(dest, await fileToBase64(uri), { encoding: FileSystem.EncodingType.Base64 });
  return dest;
}

/* ------------------------------------------------------- merge / split / edit */

async function loadPdf(uri: string): Promise<PDFDocument> {
  return PDFDocument.load(await fileToBase64(uri), { updateMetadata: false });
}

export async function pdfPageCount(uri: string): Promise<number> {
  return (await loadPdf(uri)).getPageCount();
}

/** Parses "1-3, 5" into zero-based groups [[0,1,2],[4]]. */
export function parseRanges(spec: string, total: number): number[][] {
  const groups: number[][] = [];
  for (const raw of spec.split(',')) {
    const part = raw.trim();
    if (!part) continue;
    const m = /^(\d+)(?:\s*-\s*(\d+))?$/.exec(part);
    if (!m) throw new Error(`"${part}" is not a valid page or range.`);
    const a = parseInt(m[1], 10);
    const b = m[2] ? parseInt(m[2], 10) : a;
    if (a < 1 || b < a || b > total) throw new Error(`"${part}" is outside 1-${total}.`);
    const g: number[] = [];
    for (let i = a; i <= b; i++) g.push(i - 1);
    groups.push(g);
  }
  if (!groups.length) throw new Error('Enter at least one page.');
  return groups;
}

async function extract(src: PDFDocument, indices: number[], name: string): Promise<string> {
  const out = await PDFDocument.create();
  out.setProducer('OpenScan Pro');
  const copied = await out.copyPages(src, indices);
  copied.forEach((p) => out.addPage(p));
  return writePdf(out, name);
}

export async function mergePdfs(uris: string[], name = 'Merged'): Promise<string> {
  if (uris.length < 2) throw new Error('Pick at least two PDFs to merge.');
  const out = await PDFDocument.create();
  out.setProducer('OpenScan Pro');
  for (const uri of uris) {
    const src = await loadPdf(uri);
    const pages = await out.copyPages(src, src.getPageIndices());
    pages.forEach((p) => out.addPage(p));
  }
  return writePdf(out, name);
}

/** Splits into one file per comma-separated range. Empty spec = one file per page. */
export async function splitPdf(uri: string, spec: string, baseName = 'Split'): Promise<string[]> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const groups = spec.trim()
    ? parseRanges(spec, total)
    : src.getPageIndices().map((i) => [i]);
  const outs: string[] = [];
  for (let i = 0; i < groups.length; i++) {
    const g = groups[i];
    const label = g.length === 1 ? `p${g[0] + 1}` : `p${g[0] + 1}-${g[g.length - 1] + 1}`;
    outs.push(await extract(src, g, `${baseName}-${label}`));
  }
  return outs;
}

export async function deletePdfPages(uri: string, spec: string, baseName = 'Edited'): Promise<string> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const remove = new Set(parseRanges(spec, total).flat());
  const keep = src.getPageIndices().filter((i) => !remove.has(i));
  if (!keep.length) throw new Error('You cannot delete every page.');
  return extract(src, keep, baseName);
}

/** New order given as page numbers, e.g. "3,1,2". Pages you leave out are appended in original order. */
export async function reorderPdf(uri: string, spec: string, baseName = 'Reordered'): Promise<string> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const given = parseRanges(spec, total).flat();
  const seen = new Set<number>();
  const order: number[] = [];
  for (const i of given) {
    if (!seen.has(i)) {
      seen.add(i);
      order.push(i);
    }
  }
  for (const i of src.getPageIndices()) if (!seen.has(i)) order.push(i);
  return extract(src, order, baseName);
}
