/**
 * Export helpers beyond PDF: one long stitched image of a whole document.
 */
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import * as storage from './storageService';
import { drawImage, loadRaster, newRaster, saveRaster } from './pixelEngine';
import { safeName } from './pdfService';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;
/** Pixel budget for the stitched image: keeps JPEG encoding inside typical phone memory. */
const MAX_PIXELS = 12_000_000;
const MAX_WIDTH = 1600;

/**
 * Stitches every page of a document top-to-bottom into one tall JPEG.
 * The width shrinks automatically for very long documents so the result always fits in memory.
 */
export async function exportLongImage(
  docId: number,
  onProgress?: (done: number, total: number) => void,
): Promise<string> {
  const doc = await storage.getDocument(docId);
  const pages = await storage.listPages(docId);
  if (!doc || !pages.length) throw new Error('There are no pages to stitch.');

  const aspect = (p: { width: number; height: number }) => (p.width > 0 && p.height > 0 ? p.height / p.width : 1.414);
  const heightFor = (w: number) => pages.reduce((sum, p) => sum + Math.round(w * aspect(p)), 0);

  let width = Math.min(MAX_WIDTH, Math.max(...pages.map((p) => p.width || MAX_WIDTH)));
  let height = heightFor(width);
  if (width * height > MAX_PIXELS) {
    width = Math.max(400, Math.floor(width * Math.sqrt(MAX_PIXELS / (width * height))));
    height = heightFor(width);
  }

  const canvas = newRaster(width, height, [255, 255, 255, 255]);
  let y = 0;
  onProgress?.(0, pages.length);
  for (let i = 0; i < pages.length; i++) {
    const h = Math.round(width * aspect(pages[i]));
    const src = await loadRaster(pages[i].uri, Math.max(width, h));
    drawImage(canvas, src, 0, y, width, h);
    y += h;
    onProgress?.(i + 1, pages.length);
  }
  const uri = await saveRaster(canvas, `${safeName(doc.title)}-long`, 90, EXPORT_DIR);
  await storage.logHistory(docId, doc.title, 'export-image', `${pages.length} page(s) stitched, ${width}x${height}px`);
  return uri;
}

export async function shareImage(uri: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType: 'image/jpeg', dialogTitle: 'Share long image' });
}
