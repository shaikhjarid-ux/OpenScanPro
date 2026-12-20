import React, { useEffect, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Switch, Text, TextInput, View } from 'react-native';
import { colors, radius } from '../theme';
import type { PageSize } from '../types';
import {
  DEFAULT_PDF_OPTIONS,
  QUALITY_LABELS,
  type PdfExportOptions,
  type PdfOrientation,
  type PdfQuality,
} from '../services/pdfService';
import { Button, Chip } from './ui';

interface Props {
  visible: boolean;
  initial: PdfExportOptions;
  onClose: () => void;
  onShare: (o: PdfExportOptions) => void;
  onSave: (o: PdfExportOptions) => void;
}

export function PdfOptionsModal({ visible, initial, onClose, onShare, onSave }: Props): React.JSX.Element {
  const [o, setO] = useState<PdfExportOptions>(initial);
  useEffect(() => {
    if (visible) setO({ ...DEFAULT_PDF_OPTIONS, ...initial });
  }, [visible, initial]);
  const patch = (p: Partial<PdfExportOptions>) => setO((cur) => ({ ...cur, ...p }));

  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={onClose}>
      <Pressable style={styles.backdrop} onPress={onClose}>
        <Pressable style={styles.sheet} onPress={() => undefined}>
          <Text style={styles.title}>PDF export options</Text>
          <ScrollView style={{ maxHeight: 440 }} keyboardShouldPersistTaps="handled">
            <Text style={styles.label}>Page size</Text>
            <View style={styles.row}>
              {(['a4', 'letter', 'auto'] as PageSize[]).map((s) => (
                <Chip key={s} label={s === 'auto' ? 'Auto (fit image)' : s.toUpperCase()} active={o.size === s} onPress={() => patch({ size: s })} />
              ))}
            </View>

            {o.size !== 'auto' ? (
              <>
                <Text style={styles.label}>Orientation</Text>
                <View style={styles.row}>
                  {(['auto', 'portrait', 'landscape'] as PdfOrientation[]).map((s) => (
                    <Chip key={s} label={s === 'auto' ? 'Per page' : s[0].toUpperCase() + s.slice(1)} active={o.orientation === s} onPress={() => patch({ orientation: s })} />
                  ))}
                </View>
              </>
            ) : null}

            <Text style={styles.label}>Quality</Text>
            <View style={styles.row}>
              {(['hd', 'balanced', 'small'] as PdfQuality[]).map((q) => (
                <Chip key={q} label={QUALITY_LABELS[q]} active={o.quality === q} onPress={() => patch({ quality: q })} />
              ))}
            </View>
            <Text style={styles.hint}>
              {o.quality === 'hd' ? 'Original page quality. Largest file.' : o.quality === 'balanced' ? 'Sharp text at a much smaller size.' : 'Lowest size, good enough for email.'}
            </Text>

            <View style={[styles.row, { justifyContent: 'space-between', marginTop: 14 }]}>
              <Text style={[styles.label, { marginVertical: 0 }]}>Page numbers (Page X of Y)</Text>
              <Switch value={o.pageNumbers} onValueChange={(v) => patch({ pageNumbers: v })} trackColor={{ true: colors.primary, false: colors.border }} />
            </View>

            <Text style={styles.label}>Diagonal watermark (optional)</Text>
            <TextInput
              style={styles.input}
              value={o.watermark}
              onChangeText={(t) => patch({ watermark: t })}
              placeholder="e.g. CONFIDENTIAL"
              placeholderTextColor={colors.muted}
              maxLength={40}
            />
          </ScrollView>
          <View style={[styles.row, { marginTop: 14 }]}>
            <Button title="Share" icon="share-outline" onPress={() => onShare(o)} style={{ flex: 1, marginRight: 8 }} />
            <Button title="Save to device" icon="download-outline" variant="secondary" onPress={() => onSave(o)} style={{ flex: 1 }} />
          </View>
        </Pressable>
      </Pressable>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: 'rgba(0,0,0,0.6)', justifyContent: 'flex-end' },
  sheet: { backgroundColor: colors.surface2, borderTopLeftRadius: radius.lg, borderTopRightRadius: radius.lg, padding: 18, paddingBottom: 26 },
  title: { color: colors.text, fontSize: 18, fontWeight: '800', marginBottom: 6 },
  label: { color: colors.muted, fontSize: 12.5, fontWeight: '700', marginTop: 14, marginBottom: 8 },
  hint: { color: colors.muted, fontSize: 12.5, marginTop: 2 },
  row: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center' },
  input: {
    color: colors.text,
    backgroundColor: colors.bg,
    borderRadius: radius.sm,
    borderWidth: 1,
    borderColor: colors.border,
    paddingHorizontal: 12,
    paddingVertical: 10,
    fontSize: 16,
  },
});
