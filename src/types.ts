export interface Point {
  x: number;
  y: number;
}

/** Normalised (0..1) corners of the document inside the source image: TL, TR, BR, BL. */
export type Corners = [Point, Point, Point, Point];

/** Normalised rectangle (0..1) relative to an image. */
export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export type FilterPreset = 'original' | 'magic' | 'bw' | 'gray' | 'lighten' | 'whiteboard';
export type PageSize = 'a4' | 'letter' | 'auto';

export interface PageRecord {
  id: number;
  docId: number;
  idx: number;
  originalUri: string;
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

export interface DocRecord {
  id: number;
  title: string;
  folderId: number | null;
  pageSize: PageSize;
  createdAt: number;
  updatedAt: number;
  pageCount: number;
  coverUri: string | null;
  tags: string[];
}

export interface FolderRecord {
  id: number;
  name: string;
  createdAt: number;
  docCount: number;
  locked: boolean;
}

export interface NewPage {
  /** Source capture (already EXIF-normalised JPEG). */
  originalUri: string;
  /** Rendered result (crop + filter applied). */
  uri: string;
  width: number;
  height: number;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

export interface SearchHit {
  docId: number;
  docTitle: string;
  pageId: number;
  pageNo: number;
  snippet: string;
}

export interface AssetRecord {
  id: number;
  kind: 'signature' | 'stamp';
  name: string;
  uri: string;
  createdAt: number;
}

export interface HistoryRecord {
  id: number;
  docId: number | null;
  docTitle: string;
  action: string;
  detail: string;
  at: number;
}

/** One Smart Erase brush stroke. `r` is the brush radius as a fraction of the image width. */
export interface EraseStroke {
  r: number;
  pts: Point[];
}
