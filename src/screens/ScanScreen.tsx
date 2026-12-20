import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useNavigation } from '@react-navigation/native';
import { colors, radius } from '../theme';
import { BusyOverlay, Button, Card, ScreenHeader } from '../components/ui';
import { importFromGallery, scanWithCamera } from '../services/scannerService';
import { draft, useDraft } from '../state/draftStore';

export default function ScanScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const d = useDraft();
  const [busy, setBusy] = useState<string | null>(null);

  const ingest = async (uris: string[], autoCrop: boolean) => {
    if (!uris.length) return;
    const failed = await draft.addImages(uris, { autoCrop }, (done, total) =>
      setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
    );
    if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
    nav.navigate('Draft');
  };

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('Scan failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const camera = () =>
    run('Opening scanner…', async () => {
      const res = await scanWithCamera();
      setBusy('Processing pages…');
      await ingest(res.uris, !res.alreadyCropped);
    });

  const gallery = () =>
    run('Opening gallery…', async () => {
      const res = await importFromGallery();
      setBusy('Detecting edges…');
      await ingest(res.uris, true);
    });

  return (
    <View style={styles.root}>
      <ScreenHeader title="Scan" subtitle="Auto edge detection · batch · 100% on-device" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <View style={styles.hero}>
          <View style={styles.heroIcon}>
            <Ionicons name="scan" size={46} color={colors.primary} />
          </View>
          <Text style={styles.heroTitle}>Scan documents</Text>
          <Text style={styles.heroText}>
            Point the camera at a page. Edges are detected automatically and you can keep adding pages to the same document.
          </Text>
          <Button title="Scan with camera" icon="camera" onPress={camera} style={{ alignSelf: 'stretch', marginTop: 16 }} />
          <Button title="Import from gallery" icon="images" variant="secondary" onPress={gallery} style={{ alignSelf: 'stretch', marginTop: 10 }} />
        </View>

        {d.pages.length ? (
          <Card
            icon="albums"
            tint={colors.accent}
            title={`Continue draft (${d.pages.length} page${d.pages.length === 1 ? '' : 's'})`}
            subtitle="Review, edit and save the pages you already scanned"
            onPress={() => nav.navigate('Draft')}
          />
        ) : null}

        <Text style={styles.section}>Quick layouts</Text>
        <Card
          icon="card"
          title="ID card"
          subtitle="Front and back on a single A4 page"
          onPress={() => nav.navigate('IdCard', { mode: 'id' })}
        />
        <Card
          icon="book"
          title="Book mode"
          subtitle="Split a spread into pages, or put two pages side by side"
          onPress={() => nav.navigate('IdCard', { mode: 'book' })}
        />
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  hero: {
    backgroundColor: colors.surface,
    borderRadius: radius.lg,
    borderWidth: 1,
    borderColor: colors.border,
    padding: 20,
    alignItems: 'center',
    marginBottom: 16,
  },
  heroIcon: {
    width: 84,
    height: 84,
    borderRadius: 42,
    backgroundColor: colors.primarySoft,
    alignItems: 'center',
    justifyContent: 'center',
  },
  heroTitle: { color: colors.text, fontSize: 20, fontWeight: '800', marginTop: 14 },
  heroText: { color: colors.muted, fontSize: 14, textAlign: 'center', marginTop: 6, lineHeight: 20 },
  section: { color: colors.muted, fontSize: 13, fontWeight: '700', marginVertical: 10, letterSpacing: 0.5 },
});
