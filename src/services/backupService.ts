/**
 * Offline vault backup / restore as a single .zip (images + SQLite metadata, tags, OCR text, signatures).
 * No cloud, no account. NOTE: the archive is not encrypted; keep it somewhere private.
 */
import JSZip from 'jszip';
import * as DocumentPicker from 'expo-document-picker';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import * as storage from './storageService';
import type { VaultDump } from './storageService';
import { base64ToFile, ensureDir, fileToBase64 } from './pixelEngine';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;
/** The archive is assembled in memory, so very large vaults must be exported another way. */
const MAX_VAULT_BYTES = 300 * 1024 * 1024;
const FORMAT = 'openscan-backup';

const stamp = (): string => {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}`;
};

export async function createBackup(onProgress?: (done: number, total: number) => void): Promise<string> {
  const usage = await storage.getStorageUsage();
  if (usage > MAX_VAULT_BYTES) {
    throw new Error(
      `Your vault is ${(usage / 1048576).toFixed(0)} MB. In-app ZIP backup supports up to ${MAX_VAULT_BYTES / 1048576} MB because the archive is built in memory. Export large documents as PDF instead.`,
    );
  }
  const { dump, files } = await storage.vaultDump();
  const zip = new JSZip();
  zip.file(
    'manifest.json',
    JSON.stringify({
      format: FORMAT,
      version: 1,
      createdAt: Date.now(),
      documents: dump.documents.length,
      files: files.length,
    }),
  );
  zip.file('vault.json', JSON.stringify(dump));
  let done = 0;
  onProgress?.(0, files.length);
  for (const f of files) {
    zip.file(f.zipPath, await fileToBase64(f.uri), { base64: true });
    onProgress?.(++done, files.length);
  }
  // Page images are already JPEG, so storing them uncompressed is faster and no larger.
  const b64 = await zip.generateAsync({ type: 'base64', compression: 'STORE' });
  await ensureDir(EXPORT_DIR);
  const uri = await base64ToFile(b64, `${EXPORT_DIR}OpenScan-Backup-${stamp()}.zip`);
  await storage.logHistory(null, 'Vault', 'backup', `${dump.documents.length} document(s), ${files.length} file(s)`);
  return uri;
}

export async function pickBackupFile(): Promise<string | null> {
  const res = await DocumentPicker.getDocumentAsync({
    type: ['application/zip', 'application/x-zip-compressed', 'application/octet-stream'],
    copyToCacheDirectory: true,
  });
  return res.canceled ? null : res.assets[0].uri;
}

export async function restoreBackup(
  zipUri: string,
  onProgress?: (done: number, total: number) => void,
): Promise<{ restored: number; skipped: number }> {
  const zip = await JSZip.loadAsync(await fileToBase64(zipUri), { base64: true });
  const manifestFile = zip.file('manifest.json');
  const vaultFile = zip.file('vault.json');
  if (!manifestFile || !vaultFile) throw new Error('This file is not an OpenScan Pro backup.');
  const manifest = JSON.parse(await manifestFile.async('string')) as { format?: string; version?: number };
  if (manifest.format !== FORMAT) throw new Error('This file is not an OpenScan Pro backup.');
  if ((manifest.version ?? 1) > 1) throw new Error('This backup was made by a newer version of OpenScan Pro.');
  const dump = JSON.parse(await vaultFile.async('string')) as VaultDump;
  return storage.vaultRestore(
    dump,
    async (zipPath) => {
      const f = zip.file(zipPath);
      return f ? f.async('base64') : null;
    },
    onProgress,
  );
}

export async function shareFile(uri: string, mimeType: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType, dialogTitle: 'Share' });
}
