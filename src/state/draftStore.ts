/**
 * In-memory "draft" of freshly scanned pages (batch mode). Pages stay here while the user
 * reviews / edits them, and are persisted to SQLite only when the document is saved.
 */
import { useSyncExternalStore } from 'react';
import type { Corners, FilterPreset } from '../types';
import { autoDetectCorners } from '../services/scannerService';
import { renderPage } from '../services/filterService';
import { isFullFrame, normalizeImage, uid } from '../services/pixelEngine';

export interface DraftPage {
  key: string;
  originalUri: string;
  uri: string;
  width: number;
  height: number;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

interface DraftState {
  pages: DraftPage[];
  /** When set, saving appends to this existing document instead of creating a new one. */
  targetDocId: number | null;
}

let state: DraftState = { pages: [], targetDocId: null };
const listeners = new Set<() => void>();

function commit(next: Partial<DraftState>): void {
  state = { ...state, ...next };
  listeners.forEach((l) => l());
}

const subscribe = (l: () => void): (() => void) => {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
};
const getSnapshot = (): DraftState => state;

export function useDraft(): DraftState {
  return useSyncExternalStore(subscribe, getSnapshot);
}

export const draft = {
  get: getSnapshot,

  setTarget(docId: number | null): void {
    commit({ targetDocId: docId });
  },

  clear(): void {
    commit({ pages: [], targetDocId: null });
  },

  /**
   * Imports raw images as draft pages. `autoCrop` runs edge detection + perspective crop
   * (gallery imports / fallback camera); scanner output is already cropped.
   * Returns how many images failed to import.
   */
  async addImages(
    uris: string[],
    opts: { autoCrop: boolean; filter?: FilterPreset },
    onProgress?: (done: number, total: number) => void,
  ): Promise<number> {
    let failed = 0;
    onProgress?.(0, uris.length);
    for (let i = 0; i < uris.length; i++) {
      try {
        const norm = await normalizeImage(uris[i]);
        let corners: Corners | null = null;
        if (opts.autoCrop) {
          const c = await autoDetectCorners(norm.uri);
          corners = isFullFrame(c) ? null : c;
        }
        const filter = opts.filter ?? 'original';
        const spec = {
          originalUri: norm.uri,
          corners,
          rotation: 0,
          filter,
          brightness: 0,
          contrast: 0,
        };
        const out = await renderPage(spec);
        const page: DraftPage = { key: uid(), ...spec, uri: out.uri, width: out.width, height: out.height };
        commit({ pages: [...state.pages, page] });
      } catch {
        failed++;
      }
      onProgress?.(i + 1, uris.length);
    }
    return failed;
  },

  /** Adds an already-final page image (ID card / book layouts). */
  async addBuiltPage(uri: string): Promise<void> {
    const norm = await normalizeImage(uri);
    const page: DraftPage = {
      key: uid(),
      originalUri: norm.uri,
      uri: norm.uri,
      width: norm.width,
      height: norm.height,
      corners: null,
      rotation: 0,
      filter: 'original',
      brightness: 0,
      contrast: 0,
    };
    commit({ pages: [...state.pages, page] });
  },

  update(key: string, patch: Partial<DraftPage>): void {
    commit({ pages: state.pages.map((p) => (p.key === key ? { ...p, ...patch } : p)) });
  },

  remove(key: string): void {
    commit({ pages: state.pages.filter((p) => p.key !== key) });
  },

  move(key: string, dir: -1 | 1): void {
    const pages = [...state.pages];
    const i = pages.findIndex((p) => p.key === key);
    const j = i + dir;
    if (i < 0 || j < 0 || j >= pages.length) return;
    [pages[i], pages[j]] = [pages[j], pages[i]];
    commit({ pages });
  },
};
