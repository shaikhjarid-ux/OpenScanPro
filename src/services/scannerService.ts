/**
 * Capture + geometry:
 *  - camera capture with automatic edge detection (Google ML Kit document scanner, on-device)
 *  - fallback: system camera + our own JS edge detector when Play Services are missing
 *  - gallery import
 *  - manual 4-point perspective crop
 *  - batch multi-page scanning
 */
import DocumentScanner, { ScanDocumentResponseStatus } from 'react-native-document-scanner-plugin';
import * as ImagePicker from 'expo-image-picker';
import { Alert } from 'react-native';
import type { Corners } from '../types';
import {
  detectCornersFromRaster,
  fullFrameCorners,
  isFullFrame,
  loadRaster,
  normalizeImage,
  processingEdge,
  saveRaster,
  warpToRect,
} from './pixelEngine';

export interface ScanResult {
  uris: string[];
  /** True when the scanner already cropped / de-skewed the images. */
  alreadyCropped: boolean;
}

export const DEFAULT_CORNERS = (): Corners => fullFrameCorners(0.04);

function confirmAsync(title: string, message: string, yes: string, no: string): Promise<boolean> {
  return new Promise((resolve) => {
    Alert.alert(
      title,
      message,
      [
        { text: no, style: 'cancel', onPress: () => resolve(false) },
        { text: yes, onPress: () => resolve(true) },
      ],
      { cancelable: false },
    );
  });
}

async function captureBatchWithSystemCamera(maxPages: number): Promise<string[]> {
  const perm = await ImagePicker.requestCameraPermissionsAsync();
  if (!perm.granted) throw new Error('Camera permission was denied.');
  const out: string[] = [];
  while (out.length < maxPages) {
    const shot = await ImagePicker.launchCameraAsync({ quality: 1 });
    if (shot.canceled || !shot.assets?.length) break;
    out.push(shot.assets[0].uri);
    const more = await confirmAsync('Page captured', `${out.length} page(s) so far. Scan another page?`, 'Scan next', 'Done');
    if (!more) break;
  }
  return out;
}

/**
 * Opens the native scanner: live auto edge detection, auto-capture, per-page adjust and
 * multi-page batch capture. Returns cropped page images.
 */
export async function scanWithCamera(maxPages = 50): Promise<ScanResult> {
  try {
    const res = await DocumentScanner.scanDocument({
      maxNumDocuments: maxPages,
      croppedImageQuality: 100,
    });
    if (res.status === ScanDocumentResponseStatus.Cancel || !res.scannedImages?.length) {
      return { uris: [], alreadyCropped: true };
    }
    return { uris: res.scannedImages, alreadyCropped: true };
  } catch {
    // ML Kit scanner unavailable (no Google Play services, etc.): use the plain camera and
    // run our own edge detection + perspective crop afterwards.
    return { uris: await captureBatchWithSystemCamera(maxPages), alreadyCropped: false };
  }
}

export async function importFromGallery(limit = 50): Promise<ScanResult> {
  const res = await ImagePicker.launchImageLibraryAsync({
    allowsMultipleSelection: true,
    selectionLimit: limit,
    quality: 1,
  });
  if (res.canceled) return { uris: [], alreadyCropped: false };
  return { uris: res.assets.map((a) => a.uri), alreadyCropped: false };
}

/** Auto-detects the document quad in an image (fast: works on a 360px proxy). */
export async function autoDetectCorners(uri: string): Promise<Corners> {
  const small = await loadRaster(uri, 360);
  return detectCornersFromRaster(small);
}

/** Warps the quad (normalised corners) into an upright rectangle and returns a JPEG file uri. */
export async function perspectiveCrop(uri: string, corners: Corners): Promise<string> {
  const src = await loadRaster(uri, processingEdge() * 2);
  const out = warpToRect(src, corners, processingEdge());
  return saveRaster(out, 'crop');
}

export { isFullFrame };

/**
 * Grabs one finished page (used by ID card / book tools). Camera pages come out cropped by the
 * scanner; gallery pages get auto edge detection + perspective crop.
 */
export async function acquireSinglePage(source: 'camera' | 'gallery'): Promise<string | null> {
  if (source === 'camera') {
    const res = await scanWithCamera(1);
    if (!res.uris.length) return null;
    const first = await normalizeImage(res.uris[0]);
    if (res.alreadyCropped) return first.uri;
    const corners = await autoDetectCorners(first.uri);
    return perspectiveCrop(first.uri, corners);
  }
  const res = await importFromGallery(1);
  if (!res.uris.length) return null;
  const first = await normalizeImage(res.uris[0]);
  const corners = await autoDetectCorners(first.uri);
  return perspectiveCrop(first.uri, corners);
}

/** Picks one raw (uncropped) image, used for splitting a book spread photo. */
export async function acquireRawImage(source: 'camera' | 'gallery'): Promise<string | null> {
  if (source === 'camera') {
    const perm = await ImagePicker.requestCameraPermissionsAsync();
    if (!perm.granted) throw new Error('Camera permission was denied.');
    const shot = await ImagePicker.launchCameraAsync({ quality: 1 });
    if (shot.canceled || !shot.assets?.length) return null;
    return (await normalizeImage(shot.assets[0].uri)).uri;
  }
  const res = await importFromGallery(1);
  if (!res.uris.length) return null;
  return (await normalizeImage(res.uris[0])).uri;
}
