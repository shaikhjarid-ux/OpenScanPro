import React, { useCallback, useEffect, useState } from 'react';
import { Alert, FlatList, Image, Modal, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { useFocusEffect } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { DocRecord, FolderRecord, PageRecord } from '../types';
import { BusyOverlay, Button, IconButton } from '../components/ui';
import { PdfOptionsModal } from '../components/PdfOptionsModal';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';
import { draft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import * as pdf from '../services/pdfService';
import * as exporter from '../services/exportService';
import { renderPage } from '../services/filterService';
import { importFromGallery, scanWithCamera } from '../services/scannerService';

type Props = NativeStackScreenProps<RootParams, 'Document'>;

export default function DocumentScreen({ route, navigation }: Props): React.JSX.Element {
  const { docId } = route.params;
  const [doc, setDoc] = useState<DocRecord | null>(null);
  const [pages, setPages] = useState<PageRecord[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const [text, setText] = useState<string | null>(null);
  const [pdfOpen, setPdfOpen] = useState(false);
  const [pdfOpts, setPdfOpts] = useState<pdf.PdfExportOptions>(pdf.DEFAULT_PDF_OPTIONS);

  const load = useCallback(async () => {
    const d = await storage.getDocument(docId);
    if (!d) {
      navigation.goBack();
      return;
    }
    setDoc(d);
    setPages(await storage.listPages(docId));
  }, [docId, navigation]);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('Something went wrong', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const docMenu = useCallback(() => {
    if (!doc) return;
    actionSheet(doc.title, [
      {
        label: 'Rename',
        onPress: async () => {
          const t = await promptText('Rename document', doc.title);
          if (t?.trim()) {
            await storage.renameDocument(doc.id, t);
            load();
          }
        },
      },
      {
        label: 'Edit tags',
        onPress: async () => {
          const t = await promptText('Tags (comma separated)', doc.tags.join(', '), 'invoice, 2026');
          if (t !== null) {
            await storage.setDocumentTags(doc.id, t.split(','));
            load();
          }
        },
      },
      {
        label: 'Move to folder',
        onPress: async () => {
          const folders: FolderRecord[] = await storage.listFolders();
          actionSheet('Move to', [
            {
              label: 'Unfiled',
              onPress: async () => {
                await storage.moveDocument(doc.id, null);
                load();
              },
            },
            ...folders.map((f) => ({
              label: f.name,
              onPress: async () => {
                await storage.moveDocument(doc.id, f.id);
                load();
              },
            })),
          ]);
        },
      },
      {
        label: 'Delete document',
        danger: true,
        onPress: async () => {
          if (await confirmAsync('Delete document?', 'All pages will be erased from this device.', 'Delete', true)) {
            await storage.deleteDocument(doc.id);
            navigation.goBack();
          }
        },
      },
    ]);
  }, [doc, load, navigation]);

  useEffect(() => {
    navigation.setOptions({
      title: doc?.title ?? 'Document',
      headerRight: () => <IconButton icon="ellipsis-vertical" onPress={docMenu} />,
    });
  }, [navigation, doc, docMenu]);

  const openPdfOptions = async () => {
    if (!doc) return;
    const saved = await pdf.loadPdfDefaults();
    setPdfOpts({ ...saved, size: doc.pageSize });
    setPdfOpen(true);
  };

  const exportPdf = (mode: 'share' | 'save') => async (o: pdf.PdfExportOptions) => {
    setPdfOpen(false);
    await pdf.savePdfDefaults({ ...o, watermark: '' });
    if (doc && o.size !== doc.pageSize) await storage.setDocumentPageSize(docId, o.size);
    await run('Building PDF…', async () => {
      const uri = await pdf.exportDocumentPdf(docId, o);
      setBusy(null);
      if (mode === 'share') {
        await pdf.sharePdf(uri);
      } else {
        const dest = await pdf.saveToDevice(uri, doc?.title ?? 'Scan');
        if (dest) Alert.alert('Saved', 'The PDF was saved to the folder you chose.');
      }
      load();
    });
  };

  const longImage = () =>
    run('Stitching pages…', async () => {
      const uri = await exporter.exportLongImage(docId, (done, total) => setBusy(`Stitching page ${done}/${total}…`));
      setBusy(null);
      actionSheet('Long image ready', [
        { label: 'Share', onPress: () => void exporter.shareImage(uri) },
        {
          label: 'Save to device',
          onPress: async () => {
            const dest = await pdf.saveToDevice(uri, `${doc?.title ?? 'Scan'}-long`, 'image/jpeg');
            if (dest) Alert.alert('Saved', 'The image was saved to the folder you chose.');
          },
        },
      ]);
    });

  const showText = () =>
    run('Recognising text…', async () => {
      await ocr.ocrDocument(docId, (done, total) => setBusy(`Recognising text ${done}/${total}…`));
      setText(await ocr.getDocumentText(docId));
    });

  const addPages = (source: 'camera' | 'gallery') => async () => {
    const existing = draft.get();
    if (existing.pages.length && existing.targetDocId !== docId) {
      if (!(await confirmAsync('Replace unsaved draft?', 'You have unsaved scanned pages. Starting a new scan discards them.', 'Discard & continue', true))) return;
    }
    await run('Opening…', async () => {
      const res = source === 'camera' ? await scanWithCamera() : await importFromGallery();
      if (!res.uris.length) return;
      if (existing.targetDocId !== docId) {
        draft.clear();
        draft.setTarget(docId);
      }
      const failed = await draft.addImages(res.uris, { autoCrop: !res.alreadyCropped }, (done, total) =>
        setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
      );
      if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
      navigation.navigate('Draft');
    });
  };

  const rotatePage = (pg: PageRecord) =>
    run('Rotating…', async () => {
      const rotation = (pg.rotation + 90) % 360;
      const out = await renderPage({
        originalUri: pg.originalUri,
        corners: pg.corners,
        rotation,
        filter: pg.filter,
        brightness: pg.brightness,
        contrast: pg.contrast,
      });
      await storage.updatePageEdit(pg.id, {
        tempUri: out.uri,
        width: out.width,
        height: out.height,
        corners: pg.corners,
        rotation,
        filter: pg.filter,
        brightness: pg.brightness,
        contrast: pg.contrast,
      });
      await load();
    });

  const pageMenu = (pg: PageRecord) =>
    actionSheet(`Page ${pg.idx + 1}`, [
      { label: 'Crop, filters & rotate', onPress: () => navigation.navigate('PageEdit', { source: 'doc', pageId: pg.id }) },
      { label: 'Rotate 90°', onPress: () => rotatePage(pg) },
      { label: 'Add signature or stamp', onPress: () => navigation.navigate('Assets', { pageId: pg.id }) },
      { label: 'Redact or highlight', onPress: () => navigation.navigate('Redact', { pageId: pg.id }) },
      {
        label: 'Move earlier',
        onPress: async () => {
          await storage.movePage(pg.id, -1);
          load();
        },
      },
      {
        label: 'Move later',
        onPress: async () => {
          await storage.movePage(pg.id, 1);
          load();
        },
      },
      {
        label: 'Delete page',
        danger: true,
        onPress: async () => {
          if (pages.length === 1) {
            if (await confirmAsync('Delete document?', 'This is the only page, so the whole document will be deleted.', 'Delete', true)) {
              await storage.deleteDocument(docId);
              navigation.goBack();
            }
            return;
          }
          if (await confirmAsync('Delete page?', `Page ${pg.idx + 1} will be erased.`, 'Delete', true)) {
            await storage.deletePage(pg.id);
            load();
          }
        },
      },
    ]);

  return (
    <View style={styles.root}>
      <FlatList
        data={pages}
        keyExtractor={(p) => `${p.id}-${p.uri}`}
        numColumns={2}
        contentContainerStyle={{ padding: 12, paddingBottom: 30 }}
        ListHeaderComponent={
          doc ? (
            <View style={{ paddingHorizontal: 4, paddingBottom: 10 }}>
              <Text style={styles.meta}>
                {doc.pageCount} page{doc.pageCount === 1 ? '' : 's'}
                {doc.tags.length ? `  ·  ${doc.tags.map((t) => `#${t}`).join(' ')}` : ''}
              </Text>
              <ScrollView horizontal showsHorizontalScrollIndicator={false} style={{ marginVertical: 10 }}>
                <Button title="Export PDF" icon="document-outline" onPress={openPdfOptions} style={styles.tool} />
                <Button title="Long image" icon="images-outline" variant="secondary" onPress={longImage} style={styles.tool} />
                <Button
                  title="Add pages"
                  icon="add"
                  variant="secondary"
                  onPress={() =>
                    actionSheet('Add pages', [
                      { label: 'Scan with camera', onPress: addPages('camera') },
                      { label: 'Import from gallery', onPress: addPages('gallery') },
                    ])
                  }
                  style={styles.tool}
                />
                <Button title="Text (OCR)" icon="text" variant="secondary" onPress={showText} style={styles.tool} />
              </ScrollView>
              <Text style={[styles.meta, { marginTop: 10 }]}>Tap a page for crop, filters, signature, redaction and more.</Text>
            </View>
          ) : null
        }
        renderItem={({ item }) => (
          <Pressable style={styles.cell} onPress={() => pageMenu(item)}>
            <View style={styles.imgWrap}>
              <Image source={{ uri: item.uri }} style={styles.img} resizeMode="contain" />
              <View style={styles.badge}>
                <Text style={styles.badgeText}>{item.idx + 1}</Text>
              </View>
            </View>
          </Pressable>
        )}
      />

      <Modal visible={text !== null} animationType="slide" onRequestClose={() => setText(null)}>
        <View style={styles.textRoot}>
          <View style={styles.textHead}>
            <Text style={styles.textTitle}>Recognised text</Text>
            <IconButton icon="close" onPress={() => setText(null)} />
          </View>
          <ScrollView contentContainerStyle={{ padding: 16 }}>
            <Text selectable style={styles.textBody}>
              {text && text.replace(/--- Page \d+ ---\n?/g, '').trim() ? text : 'No text was found in this document.'}
            </Text>
          </ScrollView>
          <View style={styles.textBar}>
            <Button
              title="Copy"
              icon="copy-outline"
              variant="secondary"
              onPress={async () => {
                await ocr.copyText(text ?? '');
                Alert.alert('Copied', 'The text is on your clipboard.');
              }}
              style={{ flex: 1, marginRight: 8 }}
            />
            <Button
              title="Export .txt"
              icon="document-text-outline"
              onPress={() => run('Exporting…', async () => void (await ocr.exportTxt(doc?.title ?? 'Scan', text ?? '')))}
              style={{ flex: 1 }}
            />
          </View>
        </View>
      </Modal>
      <PdfOptionsModal
        visible={pdfOpen}
        initial={pdfOpts}
        onClose={() => setPdfOpen(false)}
        onShare={exportPdf('share')}
        onSave={exportPdf('save')}
      />
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  meta: { color: colors.muted, fontSize: 13 },
  tool: { marginRight: 8, paddingVertical: 10, paddingHorizontal: 14 },
  cell: { flex: 1 / 2, padding: 4 },
  imgWrap: { backgroundColor: colors.surface, borderRadius: radius.sm, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  img: { width: '100%', height: 240 },
  badge: {
    position: 'absolute',
    top: 8,
    left: 8,
    backgroundColor: 'rgba(0,0,0,0.65)',
    minWidth: 24,
    height: 24,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 6,
  },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '800' },
  textRoot: { flex: 1, backgroundColor: colors.bg },
  textHead: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 16, paddingTop: 40, paddingBottom: 8 },
  textTitle: { color: colors.text, fontSize: 20, fontWeight: '800' },
  textBody: { color: colors.text, fontSize: 15, lineHeight: 22 },
  textBar: { flexDirection: 'row', padding: 12, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
});
