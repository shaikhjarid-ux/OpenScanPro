import React, { useEffect, useState } from 'react';
import { Alert, FlatList, Image, Pressable, ScrollView, StyleSheet, Switch, Text, TextInput, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { FolderRecord, NewPage, PageSize } from '../types';
import { BusyOverlay, Button, Chip, Empty, IconButton } from '../components/ui';
import { actionSheet, confirmAsync } from '../components/Dialogs';
import { draft, useDraft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import { importFromGallery, scanWithCamera } from '../services/scannerService';

type Props = NativeStackScreenProps<RootParams, 'Draft'>;

const defaultTitle = (): string => {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `Scan ${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}.${p(d.getMinutes())}`;
};

export default function DraftScreen({ navigation }: Props): React.JSX.Element {
  const d = useDraft();
  const [title, setTitle] = useState(defaultTitle());
  const [folders, setFolders] = useState<FolderRecord[]>([]);
  const [folderId, setFolderId] = useState<number | null>(null);
  const [runOcr, setRunOcr] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      setFolders(await storage.listFolders());
      setRunOcr((await storage.getSetting('autoOcr', '1')) === '1');
    })();
  }, []);

  const addMore = (source: 'camera' | 'gallery') => async () => {
    setBusy('Opening…');
    try {
      const res = source === 'camera' ? await scanWithCamera() : await importFromGallery();
      if (res.uris.length) {
        const failed = await draft.addImages(res.uris, { autoCrop: !res.alreadyCropped }, (done, total) =>
          setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
        );
        if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
      }
    } catch (e) {
      Alert.alert('Scan failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const save = async () => {
    if (!d.pages.length) return;
    setBusy('Saving…');
    try {
      const pages: NewPage[] = d.pages.map((p) => ({
        originalUri: p.originalUri,
        uri: p.uri,
        width: p.width,
        height: p.height,
        corners: p.corners,
        rotation: p.rotation,
        filter: p.filter,
        brightness: p.brightness,
        contrast: p.contrast,
      }));
      let docId: number;
      if (d.targetDocId) {
        await storage.addPages(d.targetDocId, pages);
        docId = d.targetDocId;
      } else {
        const pageSize = (await storage.getSetting('pageSize', 'a4')) as PageSize;
        docId = await storage.createDocument({ title, folderId, pageSize, pages });
      }
      if (runOcr) {
        try {
          await ocr.ocrDocument(docId, (done, total) => setBusy(`Recognising text ${done}/${total}…`));
        } catch {
          /* OCR is best-effort; the scan itself is already saved */
        }
      }
      draft.clear();
      navigation.reset({ index: 1, routes: [{ name: 'Tabs' }, { name: 'Document', params: { docId } }] });
    } catch (e) {
      Alert.alert('Could not save', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const discard = async () => {
    if (await confirmAsync('Discard scan?', 'All unsaved pages will be removed.', 'Discard', true)) {
      draft.clear();
      navigation.goBack();
    }
  };

  if (!d.pages.length) {
    return (
      <View style={styles.root}>
        <Empty icon="images-outline" title="No pages yet" hint="Scan with the camera or import from your gallery to start a document." />
        <View style={{ padding: 20 }}>
          <Button title="Scan with camera" icon="camera" onPress={addMore('camera')} />
          <Button title="Import from gallery" icon="images" variant="secondary" onPress={addMore('gallery')} style={{ marginTop: 10 }} />
        </View>
        <BusyOverlay label={busy} />
      </View>
    );
  }

  return (
    <View style={styles.root}>
      <FlatList
        data={d.pages}
        keyExtractor={(p) => p.key}
        numColumns={2}
        contentContainerStyle={{ padding: 12, paddingBottom: 24 }}
        ListHeaderComponent={
          <View style={{ paddingHorizontal: 4, paddingBottom: 12 }}>
            {d.targetDocId ? (
              <Text style={styles.note}>These pages will be added to the existing document.</Text>
            ) : (
              <>
                <Text style={styles.label}>Document name</Text>
                <TextInput style={styles.input} value={title} onChangeText={setTitle} placeholderTextColor={colors.muted} />
                <Text style={[styles.label, { marginTop: 12 }]}>Folder</Text>
                <ScrollView horizontal showsHorizontalScrollIndicator={false}>
                  <Chip label="Unfiled" active={folderId === null} onPress={() => setFolderId(null)} />
                  {folders.map((f) => (
                    <Chip key={f.id} label={f.name} active={folderId === f.id} onPress={() => setFolderId(f.id)} />
                  ))}
                </ScrollView>
              </>
            )}
            <View style={styles.ocrRow}>
              <Text style={[styles.label, { flex: 1, marginBottom: 0 }]}>Recognise text (OCR) after saving</Text>
              <Switch value={runOcr} onValueChange={setRunOcr} trackColor={{ true: colors.primary, false: colors.border }} />
            </View>
          </View>
        }
        renderItem={({ item, index }) => (
          <View style={styles.cell}>
            <Pressable onPress={() => navigation.navigate('PageEdit', { source: 'draft', key: item.key })} style={styles.imgWrap}>
              <Image source={{ uri: item.uri }} style={styles.img} resizeMode="contain" />
              <View style={styles.badge}>
                <Text style={styles.badgeText}>{index + 1}</Text>
              </View>
            </Pressable>
            <View style={styles.cellActions}>
              <IconButton icon="arrow-back" size={18} onPress={() => draft.move(item.key, -1)} />
              <IconButton icon="crop" size={18} onPress={() => navigation.navigate('PageEdit', { source: 'draft', key: item.key })} />
              <IconButton icon="trash" size={18} color={colors.danger} onPress={() => draft.remove(item.key)} />
              <IconButton icon="arrow-forward" size={18} onPress={() => draft.move(item.key, 1)} />
            </View>
          </View>
        )}
      />
      <View style={styles.bottom}>
        <IconButton icon="trash-outline" color={colors.danger} onPress={discard} />
        <Button
          title="Add page"
          icon="add"
          variant="secondary"
          onPress={() =>
            actionSheet('Add pages', [
              { label: 'Scan with camera', onPress: addMore('camera') },
              { label: 'Import from gallery', onPress: addMore('gallery') },
            ])
          }
          style={{ marginHorizontal: 8 }}
        />
        <Button title={`Save ${d.pages.length} page${d.pages.length === 1 ? '' : 's'}`} icon="checkmark" onPress={save} style={{ flex: 1 }} />
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  label: { color: colors.muted, fontSize: 12.5, fontWeight: '700', marginBottom: 6 },
  note: { color: colors.accent, fontSize: 13, marginBottom: 8 },
  input: {
    color: colors.text,
    backgroundColor: colors.surface,
    borderRadius: radius.sm,
    borderWidth: 1,
    borderColor: colors.border,
    paddingHorizontal: 12,
    paddingVertical: 10,
    fontSize: 16,
  },
  ocrRow: { flexDirection: 'row', alignItems: 'center', marginTop: 14 },
  cell: { flex: 1 / 2, padding: 4 },
  imgWrap: { backgroundColor: colors.surface, borderRadius: radius.sm, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  img: { width: '100%', height: 210 },
  badge: {
    position: 'absolute',
    top: 8,
    left: 8,
    backgroundColor: colors.primary,
    minWidth: 24,
    height: 24,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 6,
  },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '800' },
  cellActions: { flexDirection: 'row', justifyContent: 'space-around' },
  bottom: {
    flexDirection: 'row',
    alignItems: 'center',
    padding: 12,
    backgroundColor: colors.surface,
    borderTopWidth: 1,
    borderTopColor: colors.border,
  },
});
