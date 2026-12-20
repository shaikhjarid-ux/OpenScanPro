/**
 * Offline storage: expo-sqlite for metadata, folders, tags, history and the OCR search index;
 * expo-file-system for the actual page images. Nothing ever leaves the device.
 */
import * as SQLite from 'expo-sqlite';
import * as FileSystem from 'expo-file-system';
import type {
  AssetRecord,
  Corners,
  DocRecord,
  FilterPreset,
  FolderRecord,
  HistoryRecord,
  NewPage,
  PageRecord,
  PageSize,
  SearchHit,
} from '../types';
import { ensureDir, uid } from './pixelEngine';

const ROOT = `${FileSystem.documentDirectory}openscan/`;
const PAGES_DIR = `${ROOT}pages/`;
const ASSETS_DIR = `${ROOT}assets/`;

let dbPromise: Promise<SQLite.SQLiteDatabase> | null = null;

async function open(): Promise<SQLite.SQLiteDatabase> {
  await ensureDir(PAGES_DIR);
  await ensureDir(ASSETS_DIR);
  const db = await SQLite.openDatabaseAsync('openscan.db');
  await db.execAsync(`
    PRAGMA journal_mode = WAL;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS folders (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS documents (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      folder_id INTEGER REFERENCES folders(id) ON DELETE SET NULL,
      page_size TEXT NOT NULL DEFAULT 'a4',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS pages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
      idx INTEGER NOT NULL,
      original_uri TEXT NOT NULL,
      uri TEXT NOT NULL,
      corners TEXT,
      rotation INTEGER NOT NULL DEFAULT 0,
      filter TEXT NOT NULL DEFAULT 'original',
      brightness INTEGER NOT NULL DEFAULT 0,
      contrast INTEGER NOT NULL DEFAULT 0,
      width INTEGER NOT NULL DEFAULT 0,
      height INTEGER NOT NULL DEFAULT 0,
      ocr_text TEXT NOT NULL DEFAULT '',
      ocr_done INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_pages_doc ON pages(doc_id, idx);
    CREATE TABLE IF NOT EXISTS tags (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE
    );
    CREATE TABLE IF NOT EXISTS document_tags (
      doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
      tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (doc_id, tag_id)
    );
    CREATE TABLE IF NOT EXISTS ocr_tokens (
      token TEXT NOT NULL,
      page_id INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE
    );
    CREATE INDEX IF NOT EXISTS idx_ocr_token ON ocr_tokens(token);
    CREATE INDEX IF NOT EXISTS idx_ocr_page ON ocr_tokens(page_id);
    CREATE TABLE IF NOT EXISTS history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_id INTEGER,
      doc_title TEXT NOT NULL,
      action TEXT NOT NULL,
      detail TEXT NOT NULL DEFAULT '',
      at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS assets (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      name TEXT NOT NULL,
      uri TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
  `);
  // Migration: private-folder lock flag (added in phase 2).
  const cols = await db.getAllAsync<{ name: string }>('PRAGMA table_info(folders)');
  if (!cols.some((c) => c.name === 'locked')) {
    await db.execAsync('ALTER TABLE folders ADD COLUMN locked INTEGER NOT NULL DEFAULT 0');
  }
  return db;
}

export function getDb(): Promise<SQLite.SQLiteDatabase> {
  if (!dbPromise) dbPromise = open();
  return dbPromise;
}

export async function initStorage(): Promise<void> {
  await getDb();
}

/* -------------------------------------------------------------------- files */

async function persistFile(uri: string, dir: string, ext = 'jpg'): Promise<string> {
  await ensureDir(dir);
  const dest = `${dir}${uid()}.${ext}`;
  await FileSystem.copyAsync({ from: uri, to: dest });
  return dest;
}

async function deleteFile(uri: string | null | undefined): Promise<void> {
  if (!uri) return;
  try {
    await FileSystem.deleteAsync(uri, { idempotent: true });
  } catch {
    /* ignore */
  }
}

/* ----------------------------------------------------------------- settings */

export async function getSetting(key: string, fallback: string): Promise<string> {
  const db = await getDb();
  const row = await db.getFirstAsync<{ value: string }>('SELECT value FROM settings WHERE key = ?', [key]);
  return row ? row.value : fallback;
}

export async function setSetting(key: string, value: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [key, value]);
}

/* ------------------------------------------------------------------ folders */

export async function listFolders(): Promise<FolderRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number; name: string; created_at: number; doc_count: number; locked: number }>(
    `SELECT f.id, f.name, f.created_at, f.locked,
            (SELECT COUNT(*) FROM documents d WHERE d.folder_id = f.id) AS doc_count
     FROM folders f ORDER BY f.name COLLATE NOCASE`,
  );
  return rows.map((r) => ({
    id: r.id,
    name: r.name,
    createdAt: r.created_at,
    docCount: r.doc_count,
    locked: r.locked === 1,
  }));
}

export async function createFolder(name: string): Promise<number> {
  const db = await getDb();
  const clean = name.trim();
  if (!clean) throw new Error('Folder name is empty');
  const existing = await db.getFirstAsync<{ id: number }>('SELECT id FROM folders WHERE name = ?', [clean]);
  if (existing) return existing.id;
  const res = await db.runAsync('INSERT INTO folders (name, created_at) VALUES (?, ?)', [clean, Date.now()]);
  return res.lastInsertRowId;
}

export async function setFolderLocked(id: number, locked: boolean): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE folders SET locked = ? WHERE id = ?', [locked ? 1 : 0, id]);
}

export async function lockedFolderIds(): Promise<number[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number }>('SELECT id FROM folders WHERE locked = 1');
  return rows.map((r) => r.id);
}

/** SQL that hides documents inside locked folders unless that folder was unlocked this session. */
function lockClause(unlocked: number[], params: (string | number)[]): string {
  const ids = unlocked.filter((n) => Number.isInteger(n));
  params.push(...ids);
  const inList = ids.length ? ` OR d.folder_id IN (${ids.map(() => '?').join(',')})` : '';
  return `(d.folder_id IS NULL OR d.folder_id NOT IN (SELECT id FROM folders WHERE locked = 1)${inList})`;
}

export async function renameFolder(id: number, name: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE folders SET name = ? WHERE id = ?', [name.trim(), id]);
}

export async function deleteFolder(id: number): Promise<void> {
  const db = await getDb();
  await db.runAsync('DELETE FROM folders WHERE id = ?', [id]);
}

/* ---------------------------------------------------------------- documents */

interface DocRow {
  id: number;
  title: string;
  folder_id: number | null;
  page_size: string;
  created_at: number;
  updated_at: number;
  page_count: number;
  cover: string | null;
  tags: string | null;
}

const DOC_SELECT = `
  SELECT d.id, d.title, d.folder_id, d.page_size, d.created_at, d.updated_at,
         (SELECT COUNT(*) FROM pages p WHERE p.doc_id = d.id) AS page_count,
         (SELECT p.uri FROM pages p WHERE p.doc_id = d.id ORDER BY p.idx LIMIT 1) AS cover,
         (SELECT group_concat(t.name, ',') FROM document_tags dt JOIN tags t ON t.id = dt.tag_id
            WHERE dt.doc_id = d.id) AS tags
  FROM documents d`;

function mapDoc(r: DocRow): DocRecord {
  return {
    id: r.id,
    title: r.title,
    folderId: r.folder_id,
    pageSize: (r.page_size as PageSize) ?? 'a4',
    createdAt: r.created_at,
    updatedAt: r.updated_at,
    pageCount: r.page_count,
    coverUri: r.cover,
    tags: r.tags ? r.tags.split(',') : [],
  };
}

export async function listDocuments(opts: {
  folder?: 'all' | 'none' | number;
  query?: string;
  /** Locked folders the user has unlocked in this session. Documents in other locked folders stay hidden. */
  unlocked?: number[];
}): Promise<DocRecord[]> {
  const db = await getDb();
  const where: string[] = [];
  const params: (string | number)[] = [];
  where.push(lockClause(opts.unlocked ?? [], params));
  if (typeof opts.folder === 'number') {
    where.push('d.folder_id = ?');
    params.push(opts.folder);
  } else if (opts.folder === 'none') {
    where.push('d.folder_id IS NULL');
  }
  const q = opts.query?.trim();
  if (q) {
    where.push(
      `(d.title LIKE ? OR EXISTS (SELECT 1 FROM document_tags dt JOIN tags t ON t.id = dt.tag_id
         WHERE dt.doc_id = d.id AND t.name LIKE ?))`,
    );
    params.push(`%${q}%`, `%${q}%`);
  }
  const sql = `${DOC_SELECT} ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY d.updated_at DESC`;
  const rows = await db.getAllAsync<DocRow>(sql, params);
  return rows.map(mapDoc);
}

export async function getDocument(id: number): Promise<DocRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<DocRow>(`${DOC_SELECT} WHERE d.id = ?`, [id]);
  return row ? mapDoc(row) : null;
}

interface PageRow {
  id: number;
  doc_id: number;
  idx: number;
  original_uri: string;
  uri: string;
  corners: string | null;
  rotation: number;
  filter: string;
  brightness: number;
  contrast: number;
  width: number;
  height: number;
  ocr_text: string;
  ocr_done: number;
}

function mapPage(r: PageRow): PageRecord {
  return {
    id: r.id,
    docId: r.doc_id,
    idx: r.idx,
    originalUri: r.original_uri,
    uri: r.uri,
    corners: r.corners ? (JSON.parse(r.corners) as Corners) : null,
    rotation: r.rotation,
    filter: r.filter as FilterPreset,
    brightness: r.brightness,
    contrast: r.contrast,
    width: r.width,
    height: r.height,
    ocrText: r.ocr_text,
    ocrDone: r.ocr_done === 1,
  };
}

async function touch(docId: number): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET updated_at = ? WHERE id = ?', [Date.now(), docId]);
}

type PersistedPage = NewPage & { originalPersisted: string; uriPersisted: string };

async function persistPages(pages: NewPage[]): Promise<PersistedPage[]> {
  const out: PersistedPage[] = [];
  for (const p of pages) {
    const originalPersisted = await persistFile(p.originalUri, PAGES_DIR);
    const uriPersisted = p.uri === p.originalUri ? originalPersisted : await persistFile(p.uri, PAGES_DIR);
    out.push({ ...p, originalPersisted, uriPersisted });
  }
  return out;
}

async function insertPages(docId: number, startIdx: number, pages: PersistedPage[]): Promise<number[]> {
  const db = await getDb();
  const ids: number[] = [];
  let idx = startIdx;
  for (const p of pages) {
    const res = await db.runAsync(
      `INSERT INTO pages (doc_id, idx, original_uri, uri, corners, rotation, filter, brightness, contrast,
                          width, height, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        docId,
        idx++,
        p.originalPersisted,
        p.uriPersisted,
        p.corners ? JSON.stringify(p.corners) : null,
        p.rotation,
        p.filter,
        p.brightness,
        p.contrast,
        p.width,
        p.height,
        Date.now(),
      ],
    );
    ids.push(res.lastInsertRowId);
  }
  return ids;
}

export async function createDocument(input: {
  title: string;
  folderId: number | null;
  pageSize?: PageSize;
  pages: NewPage[];
}): Promise<number> {
  const db = await getDb();
  const persisted = await persistPages(input.pages);
  const now = Date.now();
  const res = await db.runAsync(
    'INSERT INTO documents (title, folder_id, page_size, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
    [input.title.trim() || 'Untitled scan', input.folderId, input.pageSize ?? 'a4', now, now],
  );
  const docId = res.lastInsertRowId;
  await insertPages(docId, 0, persisted);
  await logHistory(docId, input.title, 'scan', `${input.pages.length} page(s) scanned`);
  return docId;
}

export async function addPages(docId: number, pages: NewPage[]): Promise<number[]> {
  const db = await getDb();
  const persisted = await persistPages(pages);
  const last = await db.getFirstAsync<{ m: number | null }>('SELECT MAX(idx) AS m FROM pages WHERE doc_id = ?', [docId]);
  const ids = await insertPages(docId, (last?.m ?? -1) + 1, persisted);
  await touch(docId);
  const doc = await getDocument(docId);
  await logHistory(docId, doc?.title ?? 'Document', 'add-pages', `${pages.length} page(s) added`);
  return ids;
}

export async function renameDocument(id: number, title: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET title = ?, updated_at = ? WHERE id = ?', [title.trim(), Date.now(), id]);
}

export async function moveDocument(id: number, folderId: number | null): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET folder_id = ?, updated_at = ? WHERE id = ?', [folderId, Date.now(), id]);
}

export async function setDocumentPageSize(id: number, size: PageSize): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET page_size = ? WHERE id = ?', [size, id]);
}

export async function setDocumentTags(id: number, tags: string[]): Promise<void> {
  const db = await getDb();
  const clean = Array.from(new Set(tags.map((t) => t.trim().toLowerCase()).filter(Boolean)));
  await db.runAsync('DELETE FROM document_tags WHERE doc_id = ?', [id]);
  for (const name of clean) {
    await db.runAsync('INSERT OR IGNORE INTO tags (name) VALUES (?)', [name]);
    const t = await db.getFirstAsync<{ id: number }>('SELECT id FROM tags WHERE name = ?', [name]);
    if (t) await db.runAsync('INSERT OR IGNORE INTO document_tags (doc_id, tag_id) VALUES (?, ?)', [id, t.id]);
  }
  await db.runAsync('DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM document_tags)');
  await touch(id);
}

export async function listAllTags(): Promise<string[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ name: string }>('SELECT name FROM tags ORDER BY name');
  return rows.map((r) => r.name);
}

export async function deleteDocument(id: number): Promise<void> {
  const db = await getDb();
  const pages = await listPages(id);
  const doc = await getDocument(id);
  for (const p of pages) {
    await deleteFile(p.uri);
    if (p.originalUri !== p.uri) await deleteFile(p.originalUri);
  }
  await db.runAsync('DELETE FROM documents WHERE id = ?', [id]);
  await db.runAsync('DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM document_tags)');
  await logHistory(null, doc?.title ?? 'Document', 'delete', `${pages.length} page(s) removed`);
}

/* -------------------------------------------------------------------- pages */

export async function listPages(docId: number): Promise<PageRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<PageRow>('SELECT * FROM pages WHERE doc_id = ? ORDER BY idx', [docId]);
  return rows.map(mapPage);
}

export async function getPage(pageId: number): Promise<PageRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<PageRow>('SELECT * FROM pages WHERE id = ?', [pageId]);
  return row ? mapPage(row) : null;
}

export async function updatePageEdit(
  pageId: number,
  patch: {
    tempUri: string;
    width: number;
    height: number;
    corners: Corners | null;
    rotation: number;
    filter: FilterPreset;
    brightness: number;
    contrast: number;
  },
): Promise<void> {
  const db = await getDb();
  const old = await getPage(pageId);
  if (!old) throw new Error('Page not found');
  const uri = await persistFile(patch.tempUri, PAGES_DIR);
  await db.runAsync(
    `UPDATE pages SET uri = ?, corners = ?, rotation = ?, filter = ?, brightness = ?, contrast = ?,
                      width = ?, height = ?, ocr_done = 0 WHERE id = ?`,
    [
      uri,
      patch.corners ? JSON.stringify(patch.corners) : null,
      patch.rotation,
      patch.filter,
      patch.brightness,
      patch.contrast,
      patch.width,
      patch.height,
      pageId,
    ],
  );
  if (old.uri !== old.originalUri) await deleteFile(old.uri);
  await touch(old.docId);
}

/**
 * Bakes a new image into the page (signature, stamp, redaction...). The edit settings are
 * reset because the new pixels already contain them, and the previous files are deleted so
 * redacted content can never be recovered from storage.
 */
export async function replacePageImage(
  pageId: number,
  tempUri: string,
  size: { width: number; height: number },
  clearOcr: boolean,
): Promise<void> {
  const db = await getDb();
  const old = await getPage(pageId);
  if (!old) throw new Error('Page not found');
  const uri = await persistFile(tempUri, PAGES_DIR);
  await db.runAsync(
    `UPDATE pages SET original_uri = ?, uri = ?, corners = NULL, rotation = 0, filter = 'original',
                      brightness = 0, contrast = 0, width = ?, height = ? WHERE id = ?`,
    [uri, uri, size.width, size.height, pageId],
  );
  await deleteFile(old.uri);
  if (old.originalUri !== old.uri) await deleteFile(old.originalUri);
  if (clearOcr) {
    await db.runAsync("UPDATE pages SET ocr_text = '', ocr_done = 0 WHERE id = ?", [pageId]);
    await db.runAsync('DELETE FROM ocr_tokens WHERE page_id = ?', [pageId]);
  }
  await touch(old.docId);
}

export async function deletePage(pageId: number): Promise<void> {
  const db = await getDb();
  const page = await getPage(pageId);
  if (!page) return;
  await deleteFile(page.uri);
  if (page.originalUri !== page.uri) await deleteFile(page.originalUri);
  await db.runAsync('DELETE FROM pages WHERE id = ?', [pageId]);
  await db.runAsync('UPDATE pages SET idx = idx - 1 WHERE doc_id = ? AND idx > ?', [page.docId, page.idx]);
  await touch(page.docId);
}

export async function reorderPages(docId: number, orderedIds: number[]): Promise<void> {
  const db = await getDb();
  await db.withTransactionAsync(async () => {
    for (let i = 0; i < orderedIds.length; i++) {
      await db.runAsync('UPDATE pages SET idx = ? WHERE id = ? AND doc_id = ?', [i, orderedIds[i], docId]);
    }
  });
  await touch(docId);
}

export async function movePage(pageId: number, dir: -1 | 1): Promise<void> {
  const page = await getPage(pageId);
  if (!page) return;
  const pages = await listPages(page.docId);
  const i = pages.findIndex((p) => p.id === pageId);
  const j = i + dir;
  if (j < 0 || j >= pages.length) return;
  const ids = pages.map((p) => p.id);
  [ids[i], ids[j]] = [ids[j], ids[i]];
  await reorderPages(page.docId, ids);
}

/* ---------------------------------------------------------------------- OCR */

export function tokenize(text: string): string[] {
  const parts = text.toLowerCase().split(/[\s.,;:!?()\[\]{}"'<>\/\\|@#$%^&*_+=~`\-]+/);
  return Array.from(new Set(parts.filter((t) => t.length >= 2))).slice(0, 3000);
}

export async function setPageOcr(pageId: number, text: string): Promise<void> {
  const db = await getDb();
  const page = await getPage(pageId);
  if (!page) return;
  await db.withTransactionAsync(async () => {
    await db.runAsync('UPDATE pages SET ocr_text = ?, ocr_done = 1 WHERE id = ?', [text, pageId]);
    await db.runAsync('DELETE FROM ocr_tokens WHERE page_id = ?', [pageId]);
    for (const token of tokenize(text)) {
      await db.runAsync('INSERT INTO ocr_tokens (token, page_id) VALUES (?, ?)', [token, pageId]);
    }
  });
}

export async function pagesNeedingOcr(docId?: number): Promise<{ id: number; docId: number; uri: string }[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number; doc_id: number; uri: string }>(
    `SELECT id, doc_id, uri FROM pages WHERE ocr_done = 0 ${docId ? 'AND doc_id = ?' : ''} ORDER BY doc_id, idx`,
    docId ? [docId] : [],
  );
  return rows.map((r) => ({ id: r.id, docId: r.doc_id, uri: r.uri }));
}

export async function searchOcr(query: string, unlocked: number[] = []): Promise<SearchHit[]> {
  const tokens = tokenize(query);
  if (!tokens.length) return [];
  const db = await getDb();
  const lockParams: (string | number)[] = [];
  const lockSql = lockClause(unlocked, lockParams);
  const sql = `
    SELECT p.id AS page_id, p.doc_id, p.idx, p.ocr_text, d.title
    FROM pages p JOIN documents d ON d.id = p.doc_id
    WHERE ${lockSql} AND ${tokens.map(() => 'EXISTS (SELECT 1 FROM ocr_tokens t WHERE t.page_id = p.id AND t.token LIKE ?)').join(' AND ')}
    ORDER BY d.updated_at DESC, p.idx LIMIT 100`;
  const rows = await db.getAllAsync<{
    page_id: number;
    doc_id: number;
    idx: number;
    ocr_text: string;
    title: string;
  }>(
    sql,
    [...lockParams, ...tokens.map((t) => `${t.replace(/[%_]/g, '')}%`)],
  );
  return rows.map((r) => {
    const lower = r.ocr_text.toLowerCase();
    const at = Math.max(0, lower.indexOf(tokens[0]));
    const start = Math.max(0, at - 40);
    const snippet = (start > 0 ? '…' : '') + r.ocr_text.slice(start, at + 90).replace(/\s+/g, ' ') + '…';
    return { docId: r.doc_id, docTitle: r.title, pageId: r.page_id, pageNo: r.idx + 1, snippet };
  });
}

export async function getDocumentText(docId: number): Promise<string> {
  const pages = await listPages(docId);
  return pages
    .map((p) => `--- Page ${p.idx + 1} ---\n${p.ocrText.trim()}`)
    .join('\n\n');
}

/* ------------------------------------------------------------------ history */

export async function logHistory(docId: number | null, title: string, action: string, detail = ''): Promise<void> {
  const db = await getDb();
  await db.runAsync('INSERT INTO history (doc_id, doc_title, action, detail, at) VALUES (?, ?, ?, ?, ?)', [
    docId,
    title,
    action,
    detail,
    Date.now(),
  ]);
}

export async function listHistory(limit = 30): Promise<HistoryRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{
    id: number;
    doc_id: number | null;
    doc_title: string;
    action: string;
    detail: string;
    at: number;
  }>('SELECT * FROM history ORDER BY at DESC LIMIT ?', [limit]);
  return rows.map((r) => ({
    id: r.id,
    docId: r.doc_id,
    docTitle: r.doc_title,
    action: r.action,
    detail: r.detail,
    at: r.at,
  }));
}

export async function clearHistory(): Promise<void> {
  const db = await getDb();
  await db.runAsync('DELETE FROM history');
}

/* ------------------------------------------------------------------- assets */

interface AssetRow {
  id: number;
  kind: string;
  name: string;
  uri: string;
  created_at: number;
}

const mapAsset = (r: AssetRow): AssetRecord => ({
  id: r.id,
  kind: r.kind as AssetRecord['kind'],
  name: r.name,
  uri: r.uri,
  createdAt: r.created_at,
});

export async function saveAsset(kind: AssetRecord['kind'], name: string, tempUri: string): Promise<number> {
  const db = await getDb();
  const uri = await persistFile(tempUri, ASSETS_DIR, 'png');
  const res = await db.runAsync('INSERT INTO assets (kind, name, uri, created_at) VALUES (?, ?, ?, ?)', [
    kind,
    name.trim() || kind,
    uri,
    Date.now(),
  ]);
  return res.lastInsertRowId;
}

export async function listAssets(kind?: AssetRecord['kind']): Promise<AssetRecord[]> {
  const db = await getDb();
  const rows = kind
    ? await db.getAllAsync<AssetRow>('SELECT * FROM assets WHERE kind = ? ORDER BY created_at DESC', [kind])
    : await db.getAllAsync<AssetRow>('SELECT * FROM assets ORDER BY created_at DESC');
  return rows.map(mapAsset);
}

export async function getAsset(id: number): Promise<AssetRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<AssetRow>('SELECT * FROM assets WHERE id = ?', [id]);
  return row ? mapAsset(row) : null;
}

export async function deleteAsset(id: number): Promise<void> {
  const db = await getDb();
  const a = await getAsset(id);
  if (a) await deleteFile(a.uri);
  await db.runAsync('DELETE FROM assets WHERE id = ?', [id]);
}

/* --------------------------------------------------------------------- misc */

export async function getStorageUsage(): Promise<number> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ uri: string }>(
    'SELECT uri FROM pages UNION SELECT original_uri FROM pages UNION SELECT uri FROM assets',
  );
  let total = 0;
  for (const r of rows) {
    const info = await FileSystem.getInfoAsync(r.uri);
    if (info.exists && 'size' in info && typeof info.size === 'number') total += info.size;
  }
  return total;
}

/* -------------------------------------------------------------- vault backup */

export interface VaultPage {
  original: string;
  uri: string;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
  width: number;
  height: number;
  ocrText: string;
  ocrDone: boolean;
}
export interface VaultDoc {
  title: string;
  folder: string | null;
  pageSize: PageSize;
  createdAt: number;
  updatedAt: number;
  tags: string[];
  pages: VaultPage[];
}
export interface VaultDump {
  version: 1;
  folders: { name: string; createdAt: number }[];
  documents: VaultDoc[];
  assets: { kind: AssetRecord['kind']; name: string; file: string; createdAt: number }[];
}

/** Everything needed for a backup: metadata (JSON) plus the list of image files to archive. */
export async function vaultDump(): Promise<{ dump: VaultDump; files: { zipPath: string; uri: string }[] }> {
  const db = await getDb();
  const files = new Map<string, string>();
  const toZip = (uri: string, dir: 'pages' | 'assets'): string => {
    const zipPath = `files/${dir}/${uri.split('/').pop() ?? uid()}`;
    files.set(zipPath, uri);
    return zipPath;
  };
  const folders = await db.getAllAsync<{ name: string; created_at: number }>('SELECT name, created_at FROM folders');
  const docRows = await db.getAllAsync<DocRow & { folder_name: string | null }>(
    `${DOC_SELECT.replace('FROM documents d', ', (SELECT name FROM folders f WHERE f.id = d.folder_id) AS folder_name FROM documents d')} ORDER BY d.id`,
  );
  const documents: VaultDoc[] = [];
  for (const d of docRows) {
    const pages = await listPages(d.id);
    documents.push({
      title: d.title,
      folder: d.folder_name,
      pageSize: (d.page_size as PageSize) ?? 'a4',
      createdAt: d.created_at,
      updatedAt: d.updated_at,
      tags: d.tags ? d.tags.split(',') : [],
      pages: pages.map((p) => ({
        original: toZip(p.originalUri, 'pages'),
        uri: p.uri === p.originalUri ? toZip(p.originalUri, 'pages') : toZip(p.uri, 'pages'),
        corners: p.corners,
        rotation: p.rotation,
        filter: p.filter,
        brightness: p.brightness,
        contrast: p.contrast,
        width: p.width,
        height: p.height,
        ocrText: p.ocrText,
        ocrDone: p.ocrDone,
      })),
    });
  }
  const assets = (await listAssets()).map((a) => ({
    kind: a.kind,
    name: a.name,
    file: toZip(a.uri, 'assets'),
    createdAt: a.createdAt,
  }));
  return {
    dump: { version: 1, folders: folders.map((f) => ({ name: f.name, createdAt: f.created_at })), documents, assets },
    files: Array.from(files.entries()).map(([zipPath, uri]) => ({ zipPath, uri })),
  };
}

/**
 * Merges a backup into the current vault. Documents that already exist (same title and creation time)
 * are skipped, so restoring twice never duplicates. Folder locks are intentionally not restored.
 */
export async function vaultRestore(
  dump: VaultDump,
  readFile: (zipPath: string) => Promise<string | null>,
  onProgress?: (done: number, total: number) => void,
): Promise<{ restored: number; skipped: number }> {
  const db = await getDb();
  const written = new Map<string, string>();
  const restoreFile = async (zipPath: string, dir: string): Promise<string> => {
    const have = written.get(zipPath);
    if (have) return have;
    const b64 = await readFile(zipPath);
    if (!b64) throw new Error(`The backup is missing ${zipPath}`);
    await ensureDir(dir);
    const ext = (zipPath.split('.').pop() ?? 'jpg').toLowerCase();
    const dest = `${dir}${uid()}.${ext}`;
    await FileSystem.writeAsStringAsync(dest, b64, { encoding: FileSystem.EncodingType.Base64 });
    written.set(zipPath, dest);
    return dest;
  };

  for (const f of dump.folders) await createFolder(f.name);
  let restored = 0;
  let skipped = 0;
  const total = dump.documents.length;
  onProgress?.(0, total);
  for (let i = 0; i < total; i++) {
    const d = dump.documents[i];
    const dup = await db.getFirstAsync<{ id: number }>('SELECT id FROM documents WHERE title = ? AND created_at = ?', [
      d.title,
      d.createdAt,
    ]);
    if (dup) {
      skipped++;
      onProgress?.(i + 1, total);
      continue;
    }
    let folderId: number | null = null;
    if (d.folder) {
      const f = await db.getFirstAsync<{ id: number }>('SELECT id FROM folders WHERE name = ?', [d.folder]);
      folderId = f ? f.id : null;
    }
    const res = await db.runAsync(
      'INSERT INTO documents (title, folder_id, page_size, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
      [d.title, folderId, d.pageSize, d.createdAt, d.updatedAt],
    );
    const docId = res.lastInsertRowId;
    for (let idx = 0; idx < d.pages.length; idx++) {
      const p = d.pages[idx];
      const original = await restoreFile(p.original, PAGES_DIR);
      const uri = await restoreFile(p.uri, PAGES_DIR);
      const pr = await db.runAsync(
        `INSERT INTO pages (doc_id, idx, original_uri, uri, corners, rotation, filter, brightness, contrast,
                            width, height, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          docId,
          idx,
          original,
          uri,
          p.corners ? JSON.stringify(p.corners) : null,
          p.rotation,
          p.filter,
          p.brightness,
          p.contrast,
          p.width,
          p.height,
          Date.now(),
        ],
      );
      if (p.ocrDone) await setPageOcr(pr.lastInsertRowId, p.ocrText);
    }
    if (d.tags.length) await setDocumentTags(docId, d.tags);
    // setDocumentTags touches updated_at; put the original value back.
    await db.runAsync('UPDATE documents SET updated_at = ? WHERE id = ?', [d.updatedAt, docId]);
    restored++;
    onProgress?.(i + 1, total);
  }
  for (const a of dump.assets) {
    const uri = await restoreFile(a.file, ASSETS_DIR);
    await db.runAsync('INSERT INTO assets (kind, name, uri, created_at) VALUES (?, ?, ?, ?)', [a.kind, a.name, uri, a.createdAt]);
  }
  await logHistory(null, 'Vault', 'restore', `${restored} restored, ${skipped} already present`);
  return { restored, skipped };
}
