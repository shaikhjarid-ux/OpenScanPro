/**
 * Offline OCR (Google ML Kit text recognition, bundled model - no network).
 * Recognised text is stored per page and indexed in SQLite for cross-document search.
 */
import TextRecognition from '@react-native-ml-kit/text-recognition';
import * as Clipboard from 'expo-clipboard';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import type { SearchHit } from '../types';
import * as storage from './storageService';
import { getUnlockedFolders } from './lockService';
import { ensureDir } from './pixelEngine';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;

export interface OcrBox {
  text: string;
  frame: { left: number; top: number; width: number; height: number };
}

export async function recognizeImage(uri: string): Promise<{ text: string; boxes: OcrBox[] }> {
  const res = await TextRecognition.recognize(uri);
  const boxes: OcrBox[] = [];
  for (const block of res.blocks ?? []) {
    for (const line of block.lines ?? []) {
      if (line.frame) boxes.push({ text: line.text, frame: line.frame as OcrBox['frame'] });
    }
  }
  return { text: res.text ?? '', boxes };
}

export async function ocrPage(pageId: number): Promise<string> {
  const page = await storage.getPage(pageId);
  if (!page) return '';
  const { text } = await recognizeImage(page.uri);
  await storage.setPageOcr(pageId, text);
  return text;
}

/** OCRs every page of a document that has not been recognised yet (or all pages when `force`). */
export async function ocrDocument(
  docId: number,
  onProgress?: (done: number, total: number) => void,
  force = false,
): Promise<number> {
  const pages = force
    ? (await storage.listPages(docId)).map((p) => ({ id: p.id, docId: p.docId, uri: p.uri }))
    : await storage.pagesNeedingOcr(docId);
  let done = 0;
  onProgress?.(0, pages.length);
  for (const p of pages) {
    try {
      const { text } = await recognizeImage(p.uri);
      await storage.setPageOcr(p.id, text);
    } catch {
      /* skip unreadable page, keep going */
    }
    done++;
    onProgress?.(done, pages.length);
  }
  if (pages.length) {
    const doc = await storage.getDocument(docId);
    await storage.logHistory(docId, doc?.title ?? 'Document', 'ocr', `${pages.length} page(s) recognised`);
  }
  return pages.length;
}

/** Builds the search index for every document that is missing OCR text. */
export async function ocrAllDocuments(onProgress?: (done: number, total: number) => void): Promise<number> {
  const pages = await storage.pagesNeedingOcr();
  let done = 0;
  onProgress?.(0, pages.length);
  for (const p of pages) {
    try {
      const { text } = await recognizeImage(p.uri);
      await storage.setPageOcr(p.id, text);
    } catch {
      /* ignore */
    }
    done++;
    onProgress?.(done, pages.length);
  }
  return pages.length;
}

export function searchAllDocuments(query: string): Promise<SearchHit[]> {
  return storage.searchOcr(query, getUnlockedFolders());
}

export async function copyText(text: string): Promise<void> {
  await Clipboard.setStringAsync(text);
}

export async function getDocumentText(docId: number): Promise<string> {
  return storage.getDocumentText(docId);
}

/** Writes a .txt file and opens the share sheet. Returns the file uri. */
export async function exportTxt(title: string, text: string): Promise<string> {
  await ensureDir(EXPORT_DIR);
  const safe = title.replace(/[\\/:*?"<>|#&'()]+/g, '').trim() || 'Scan';
  const uri = `${EXPORT_DIR}${safe}.txt`;
  await FileSystem.writeAsStringAsync(uri, text, { encoding: FileSystem.EncodingType.UTF8 });
  if (await Sharing.isAvailableAsync()) {
    await Sharing.shareAsync(uri, { mimeType: 'text/plain', dialogTitle: 'Export text' });
  }
  return uri;
}
