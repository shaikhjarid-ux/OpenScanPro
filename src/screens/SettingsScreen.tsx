import React, { useCallback, useState } from 'react';
import { Alert, ScrollView, StyleSheet, Switch, Text, View } from 'react-native';
import * as FileSystem from 'expo-file-system';
import { useFocusEffect } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { HistoryRecord, PageSize } from '../types';
import { BusyOverlay, Button, Chip, ScreenHeader, formatDate } from '../components/ui';
import * as storage from '../services/storageService';
import { setQuality } from '../services/pixelEngine';
import { actionSheet, confirmAsync } from '../components/Dialogs';
import { requestNewPin, requestUnlock } from '../components/LockHost';
import * as lock from '../services/lockService';
import * as backup from '../services/backupService';
import * as pdf from '../services/pdfService';

const fmtBytes = (n: number): string =>
  n > 1_000_000 ? `${(n / 1_000_000).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1000))} KB`;

export default function SettingsScreen(): React.JSX.Element {
  const [pageSize, setPageSize] = useState<PageSize>('a4');
  const [autoOcr, setAutoOcr] = useState(true);
  const [quality, setQualityState] = useState('high');
  const [usage, setUsage] = useState<number | null>(null);
  const [history, setHistory] = useState<HistoryRecord[]>([]);
  const [appLock, setAppLock] = useState(false);
  const [bioOn, setBioOn] = useState(false);
  const [bioAvail, setBioAvail] = useState(false);
  const [pinSet, setPinSet] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    setPageSize((await storage.getSetting('pageSize', 'a4')) as PageSize);
    setAutoOcr((await storage.getSetting('autoOcr', '1')) === '1');
    setQualityState(await storage.getSetting('quality', 'high'));
    setHistory(await storage.listHistory(25));
    setUsage(await storage.getStorageUsage());
    setAppLock(await lock.isAppLockEnabled());
    setBioOn(await lock.isBiometricEnabled());
    setBioAvail(await lock.biometricAvailable());
    setPinSet(await lock.hasPin());
  }, []);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const choosePageSize = async (s: PageSize) => {
    setPageSize(s);
    await storage.setSetting('pageSize', s);
  };
  const toggleOcr = async (v: boolean) => {
    setAutoOcr(v);
    await storage.setSetting('autoOcr', v ? '1' : '0');
  };
  const chooseQuality = async (q: string) => {
    setQualityState(q);
    setQuality(q);
    await storage.setSetting('quality', q);
  };
  const clearCache = async () => {
    await FileSystem.deleteAsync(`${FileSystem.cacheDirectory}openscan-tmp/`, { idempotent: true });
    await FileSystem.deleteAsync(`${FileSystem.cacheDirectory}openscan-exports/`, { idempotent: true });
    Alert.alert('Cache cleared', 'Temporary files were removed. Your documents are untouched.');
  };
  const ensurePin = async (): Promise<boolean> => {
    if (await lock.hasPin()) return true;
    const pin = await requestNewPin('Create a PIN', '4 digits. Used when fingerprint / face is unavailable');
    if (!pin) return false;
    await lock.setPin(pin);
    return true;
  };

  const toggleAppLock = async (on: boolean) => {
    if (on) {
      if (!(await ensurePin())) return;
      await lock.setAppLockEnabled(true);
    } else {
      if (!(await requestUnlock('Turn off app lock'))) return;
      await lock.setAppLockEnabled(false);
    }
    load();
  };

  const toggleBio = async (on: boolean) => {
    if (on) {
      if (!(await ensurePin())) return;
      await lock.setBiometricEnabled(true);
      if (!(await lock.tryBiometric('Confirm fingerprint / face unlock'))) {
        await lock.setBiometricEnabled(false);
        Alert.alert('Not enabled', 'Biometric confirmation failed or was cancelled.');
      }
    } else {
      await lock.setBiometricEnabled(false);
    }
    load();
  };

  const changePin = async () => {
    if (!(await requestUnlock('Enter current PIN'))) return;
    const pin = await requestNewPin('Choose a new PIN');
    if (!pin) return;
    await lock.setPin(pin);
    Alert.alert('PIN changed', 'Your new PIN is active.');
    load();
  };

  const makeBackup = async () => {
    // A backup contains private folders too, so make the user unlock any that are still locked.
    const lockedIds = await storage.lockedFolderIds();
    const open = lock.getUnlockedFolders();
    if (lockedIds.some((id) => !open.includes(id))) {
      if (!(await requestUnlock('Backup includes private folders'))) return;
    }
    setBusy('Preparing backup…');
    try {
      const uri = await backup.createBackup((done, total) => setBusy(`Adding files ${done}/${total}…`));
      setBusy(null);
      actionSheet('Backup ready', [
        { label: 'Share…', onPress: () => void backup.shareFile(uri, 'application/zip') },
        {
          label: 'Save to a folder on this device',
          onPress: async () => {
            const dest = await pdf.saveToDevice(uri, uri.split('/').pop()?.replace(/\.zip$/i, '') ?? 'OpenScan-Backup', 'application/zip');
            if (dest) Alert.alert('Saved', 'The backup was saved to the folder you chose.');
          },
        },
      ]);
    } catch (e) {
      Alert.alert('Backup failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const restoreBackup = async () => {
    try {
      const uri = await backup.pickBackupFile();
      if (!uri) return;
      if (!(await confirmAsync('Restore backup?', 'Documents from the backup are added to this device. Ones you already have (same name and date) are skipped.', 'Restore'))) return;
      setBusy('Restoring…');
      const res = await backup.restoreBackup(uri, (done, total) => setBusy(`Restoring document ${done}/${total}…`));
      Alert.alert('Restore complete', `${res.restored} document(s) restored, ${res.skipped} already present.`);
      load();
    } catch (e) {
      Alert.alert('Restore failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const wipeHistory = async () => {
    if (await confirmAsync('Clear scan history?', 'Documents are not affected.', 'Clear', true)) {
      await storage.clearHistory();
      load();
    }
  };

  return (
    <View style={styles.root}>
      <ScreenHeader title="Settings" subtitle="Everything is stored on this device" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 60 }}>
        <Text style={styles.section}>NEW DOCUMENT DEFAULTS</Text>
        <View style={styles.box}>
          <Text style={styles.label}>PDF page size</Text>
          <View style={styles.row}>
            {(['a4', 'letter', 'auto'] as PageSize[]).map((s) => (
              <Chip key={s} label={s === 'auto' ? 'Auto' : s.toUpperCase()} active={pageSize === s} onPress={() => choosePageSize(s)} />
            ))}
          </View>
          <Text style={[styles.label, { marginTop: 16 }]}>Scan processing quality</Text>
          <View style={styles.row}>
            {['low', 'medium', 'high'].map((q) => (
              <Chip key={q} label={q[0].toUpperCase() + q.slice(1)} active={quality === q} onPress={() => chooseQuality(q)} />
            ))}
          </View>
          <Text style={styles.hint}>Higher quality keeps more detail but takes longer and uses more memory.</Text>
          <View style={[styles.row, { justifyContent: 'space-between', marginTop: 16 }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Run OCR when saving</Text>
              <Text style={styles.hint}>Makes scans searchable right away</Text>
            </View>
            <Switch value={autoOcr} onValueChange={toggleOcr} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
        </View>

        <Text style={styles.section}>PRIVACY LOCK</Text>
        <View style={styles.box}>
          <View style={[styles.row, { justifyContent: 'space-between' }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Lock the whole app</Text>
              <Text style={styles.hint}>Ask for fingerprint / face or PIN when opening and after 1 minute away</Text>
            </View>
            <Switch value={appLock} onValueChange={toggleAppLock} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
          <View style={[styles.row, { justifyContent: 'space-between', marginTop: 16 }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Fingerprint / face unlock</Text>
              <Text style={styles.hint}>{bioAvail ? 'PIN is always the fallback' : 'No biometrics enrolled on this device'}</Text>
            </View>
            <Switch value={bioOn} disabled={!bioAvail} onValueChange={toggleBio} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
          <Text style={[styles.hint, { marginTop: 14 }]}>Lock a single folder: press and hold it on the Docs screen.</Text>
          {pinSet ? <Button title="Change PIN" variant="secondary" onPress={changePin} style={{ marginTop: 12 }} /> : null}
        </View>

        <Text style={styles.section}>VAULT BACKUP</Text>
        <View style={styles.box}>
          <Text style={styles.hint}>Save every document, tag, signature and the text index into one .zip file. No cloud involved. The archive is not encrypted, so store it somewhere private.</Text>
          <Button title="Back up vault (.zip)" icon="archive" onPress={makeBackup} style={{ marginTop: 12 }} />
          <Button title="Restore from backup" icon="download" variant="secondary" onPress={restoreBackup} style={{ marginTop: 10 }} />
        </View>

        <Text style={styles.section}>STORAGE</Text>
        <View style={styles.box}>
          <Text style={styles.label}>Documents use {usage === null ? '…' : fmtBytes(usage)}</Text>
          <Button title="Clear temporary files" variant="secondary" onPress={clearCache} style={{ marginTop: 12 }} />
        </View>

        <Text style={styles.section}>SCAN HISTORY</Text>
        <View style={styles.box}>
          {history.length === 0 ? <Text style={styles.hint}>Nothing yet.</Text> : null}
          {history.map((h) => (
            <View key={h.id} style={styles.histRow}>
              <Text style={styles.histTitle} numberOfLines={1}>
                {h.action.toUpperCase()} · {h.docTitle}
              </Text>
              <Text style={styles.hint}>
                {h.detail ? `${h.detail} · ` : ''}
                {formatDate(h.at)}
              </Text>
            </View>
          ))}
          {history.length ? <Button title="Clear history" variant="ghost" onPress={wipeHistory} /> : null}
        </View>

        <Text style={styles.section}>ABOUT</Text>
        <View style={styles.box}>
          <Text style={styles.label}>OpenScan Pro 1.0.0</Text>
          <Text style={styles.hint}>
            Open source. No ads, no watermarks, no accounts, no cloud. Scanning, OCR, PDF building and signatures all run offline on your phone.
          </Text>
        </View>
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1, marginTop: 14, marginBottom: 10 },
  box: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 16 },
  label: { color: colors.text, fontSize: 15, fontWeight: '600', marginBottom: 8 },
  hint: { color: colors.muted, fontSize: 12.5, lineHeight: 18 },
  row: { flexDirection: 'row', alignItems: 'center', flexWrap: 'wrap' },
  histRow: { paddingVertical: 8, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: colors.border },
  histTitle: { color: colors.text, fontSize: 13, fontWeight: '600', marginBottom: 2 },
});
