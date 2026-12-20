import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import { colors, radius } from '../theme';
import { BusyOverlay, Button, Chip } from '../components/ui';
import * as pdf from '../services/pdfService';

type Mode = 'merge' | 'split' | 'delete' | 'reorder';

const COPY: Record<Mode, { title: string; hint: string; placeholder?: string; action: string }> = {
  merge: { title: 'Merge', hint: 'Pick two or more PDFs. They are joined in the order you pick them.', action: 'Merge PDFs' },
  split: {
    title: 'Split',
    hint: 'Enter ranges like 1-3, 5 to create one PDF per range. Leave empty for one PDF per page.',
    placeholder: '1-3, 5',
    action: 'Split PDF',
  },
  delete: { title: 'Delete pages', hint: 'Enter the pages to remove, e.g. 2, 4-6.', placeholder: '2, 4-6', action: 'Delete pages' },
  reorder: {
    title: 'Reorder',
    hint: 'Enter the new page order, e.g. 3,1,2. Pages you leave out follow in their original order.',
    placeholder: '3, 1, 2',
    action: 'Reorder pages',
  },
};

export default function PdfToolsScreen(): React.JSX.Element {
  const [mode, setMode] = useState<Mode>('merge');
  const [files, setFiles] = useState<{ uri: string; name: string }[]>([]);
  const [pageCount, setPageCount] = useState<number | null>(null);
  const [spec, setSpec] = useState('');
  const [results, setResults] = useState<string[]>([]);
  const [busy, setBusy] = useState<string | null>(null);

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('PDF tools', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const changeMode = (m: Mode) => {
    setMode(m);
    setFiles([]);
    setPageCount(null);
    setSpec('');
    setResults([]);
  };

  const pick = () =>
    run('Opening…', async () => {
      const res = await DocumentPicker.getDocumentAsync({
        type: 'application/pdf',
        multiple: mode === 'merge',
        copyToCacheDirectory: true,
      });
      if (res.canceled) return;
      const picked = res.assets.map((a) => ({ uri: a.uri, name: a.name }));
      setFiles(mode === 'merge' ? [...files, ...picked] : picked);
      setResults([]);
      if (mode !== 'merge') setPageCount(await pdf.pdfPageCount(picked[0].uri));
    });

  const execute = () =>
    run('Working…', async () => {
      if (!files.length) throw new Error('Pick a PDF first.');
      const base = files[0].name.replace(/\.pdf$/i, '');
      if (mode === 'merge') setResults([await pdf.mergePdfs(files.map((f) => f.uri), 'Merged')]);
      else if (mode === 'split') setResults(await pdf.splitPdf(files[0].uri, spec, base));
      else if (mode === 'delete') setResults([await pdf.deletePdfPages(files[0].uri, spec, `${base}-edited`)]);
      else setResults([await pdf.reorderPdf(files[0].uri, spec, `${base}-reordered`)]);
    });

  const copy = COPY[mode];

  return (
    <View style={styles.root}>
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <View style={{ flexDirection: 'row', flexWrap: 'wrap' }}>
          {(Object.keys(COPY) as Mode[]).map((m) => (
            <Chip key={m} label={COPY[m].title} active={mode === m} onPress={() => changeMode(m)} />
          ))}
        </View>
        <Text style={styles.hint}>{copy.hint}</Text>

        <Button title={mode === 'merge' ? 'Add PDF files' : 'Choose a PDF'} icon="document-attach" variant="secondary" onPress={pick} />
        {files.map((f, i) => (
          <Text key={`${f.uri}-${i}`} style={styles.file} numberOfLines={1}>
            {i + 1}. {f.name}
          </Text>
        ))}
        {mode !== 'merge' && pageCount !== null ? <Text style={styles.hint}>{pageCount} pages</Text> : null}

        {mode !== 'merge' ? (
          <TextInput
            style={styles.input}
            value={spec}
            onChangeText={setSpec}
            placeholder={copy.placeholder}
            placeholderTextColor={colors.muted}
            keyboardType="numbers-and-punctuation"
          />
        ) : null}

        <Button title={copy.action} icon="play" onPress={execute} disabled={!files.length} style={{ marginTop: 14 }} />

        {results.length ? (
          <View style={{ marginTop: 24 }}>
            <Text style={styles.section}>RESULT</Text>
            {results.map((uri) => {
              const name = decodeURIComponent(uri.split('/').pop() ?? 'result.pdf');
              return (
                <View key={uri} style={styles.result}>
                  <Text style={styles.file} numberOfLines={1}>
                    {name}
                  </Text>
                  <View style={{ flexDirection: 'row', marginTop: 8 }}>
                    <Button title="Share" icon="share-outline" onPress={() => run('Sharing…', () => pdf.sharePdf(uri))} style={{ flex: 1, marginRight: 8, paddingVertical: 10 }} />
                    <Button
                      title="Save to device"
                      icon="download-outline"
                      variant="secondary"
                      onPress={() =>
                        run('Saving…', async () => {
                          const dest = await pdf.saveToDevice(uri, name);
                          if (dest) Alert.alert('Saved', 'The PDF was saved to the folder you chose.');
                        })
                      }
                      style={{ flex: 1, paddingVertical: 10 }}
                    />
                  </View>
                </View>
              );
            })}
          </View>
        ) : null}
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  hint: { color: colors.muted, fontSize: 13.5, lineHeight: 19, marginVertical: 12 },
  file: { color: colors.text, fontSize: 14, marginTop: 8 },
  input: {
    color: colors.text,
    backgroundColor: colors.surface,
    borderRadius: radius.sm,
    borderWidth: 1,
    borderColor: colors.border,
    paddingHorizontal: 12,
    paddingVertical: 11,
    fontSize: 16,
    marginTop: 14,
  },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1 },
  result: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 12, marginTop: 10 },
});
