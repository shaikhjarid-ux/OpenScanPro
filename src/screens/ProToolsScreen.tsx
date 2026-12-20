import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useNavigation } from '@react-navigation/native';
import { colors } from '../theme';
import { BusyOverlay, Card, ScreenHeader } from '../components/ui';
import * as ocr from '../services/ocrService';

export default function ProToolsScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const [busy, setBusy] = useState<string | null>(null);

  const indexAll = async () => {
    setBusy('Preparing…');
    try {
      const n = await ocr.ocrAllDocuments((done, total) => setBusy(`Recognising text ${done}/${total}…`));
      Alert.alert('Search index ready', n ? `${n} page(s) were recognised and indexed.` : 'Every page is already indexed.');
    } catch (e) {
      Alert.alert('OCR failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  return (
    <View style={styles.root}>
      <ScreenHeader title="Pro Tools" subtitle="Every paid feature, free and offline" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <Text style={styles.section}>LAYOUT</Text>
        <Card icon="card" title="ID card mode" subtitle="Front + back stitched onto one A4 page" onPress={() => nav.navigate('IdCard', { mode: 'id' })} />
        <Card icon="book" title="Book mode" subtitle="Split a two-page spread or stitch pages side by side" tint={colors.accent} onPress={() => nav.navigate('IdCard', { mode: 'book' })} />

        <Text style={styles.section}>SIGN & MARK UP</Text>
        <Card icon="create" title="E-signatures & stamps" subtitle="Draw once, reuse forever. Text stamps and image stamps" tint="#F59E0B" onPress={() => nav.navigate('Assets')} />
        <Card
          icon="eye-off"
          title="Redact & highlight"
          subtitle="Open a document, tap a page, choose Redact / Highlight"
          tint="#EF4444"
          onPress={() => nav.navigate('Docs')}
        />

        <Text style={styles.section}>PDF & TEXT</Text>
        <Card icon="documents" title="PDF tools" subtitle="Merge, split, delete and reorder pages" tint="#A78BFA" onPress={() => nav.navigate('PdfTools')} />
        <Card icon="search" title="Search all scanned text" subtitle="Find words across every document" tint="#34D399" onPress={() => nav.navigate('Search')} />
        <Card icon="text" title="Build the text index" subtitle="Run offline OCR on every page that has not been read yet" tint="#60A5FA" onPress={indexAll} />
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1, marginTop: 12, marginBottom: 10 },
});
