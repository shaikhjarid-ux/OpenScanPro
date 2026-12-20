/**
 * Filters + page rendering.
 * A page is stored non-destructively as: original image + corners + rotation + filter + sliders.
 * `renderPage` turns that spec into the final JPEG used for thumbnails, OCR and PDF export.
 */
import * as ImageManipulator from 'expo-image-manipulator';
import type { Corners, FilterPreset } from '../types';
import {
  applyFilter,
  isFullFrame,
  jpegQuality,
  loadRaster,
  processingEdge,
  rotateRaster,
  saveRaster,
  warpToRect,
  type Raster,
} from './pixelEngine';

export const FILTER_PRESETS: { key: FilterPreset; label: string; hint: string }[] = [
  { key: 'original', label: 'Original', hint: 'No processing' },
  { key: 'magic', label: 'Magic Color', hint: 'Removes shadows, boosts colour' },
  { key: 'bw', label: 'Crisp B&W', hint: 'High-contrast text' },
  { key: 'gray', label: 'Grayscale', hint: 'Neutral grey' },
  { key: 'lighten', label: 'Lighten', hint: 'Brightens faded pages' },
  { key: 'whiteboard', label: 'Whiteboard / PPT', hint: 'Kills glare, vivid marker colours' },
];

export interface RenderSpec {
  originalUri: string;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

export const normalizeRotation = (deg: number): number => ((Math.round(deg / 90) * 90) % 360 + 360) % 360;

/** Crop + rotate to a raster (the expensive, cacheable part of a preview). */
export async function renderBaseRaster(
  originalUri: string,
  corners: Corners | null,
  rotation: number,
  edge: number,
): Promise<Raster> {
  const cropping = !!corners && !isFullFrame(corners);
  const src = await loadRaster(originalUri, cropping ? edge * 2 : edge);
  const cropped = cropping && corners ? warpToRect(src, corners, edge) : src;
  return rotateRaster(cropped, rotation);
}

export const adjustRaster = (base: Raster, filter: FilterPreset, brightness: number, contrast: number): Raster =>
  applyFilter(base, filter, brightness, contrast);

/** Full-quality render to a JPEG file in the cache directory. */
export async function renderPage(
  spec: RenderSpec,
  edge: number = processingEdge(),
): Promise<{ uri: string; width: number; height: number }> {
  const rotation = normalizeRotation(spec.rotation);
  const identity = spec.filter === 'original' && !spec.brightness && !spec.contrast;
  if (identity && isFullFrame(spec.corners)) {
    // Fast native path: no pixel work needed.
    const actions: ImageManipulator.Action[] = rotation ? [{ rotate: rotation }] : [];
    const res = await ImageManipulator.manipulateAsync(spec.originalUri, actions, {
      compress: jpegQuality() / 100,
      format: ImageManipulator.SaveFormat.JPEG,
    });
    return { uri: res.uri, width: res.width, height: res.height };
  }
  const base = await renderBaseRaster(spec.originalUri, spec.corners, rotation, edge);
  const out = adjustRaster(base, spec.filter, spec.brightness, spec.contrast);
  const uri = await saveRaster(out, 'page');
  return { uri, width: out.width, height: out.height };
}
