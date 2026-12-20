import React, { useEffect, useMemo, useRef, useState } from 'react';
import { ActivityIndicator, Alert, Image, PanResponder, StyleSheet, Text, View } from 'react-native';
import Svg, { Rect as SvgRect } from 'react-native-svg';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors } from '../theme';
import type { RootParams } from '../navigation';
import type { PageRecord, Rect } from '../types';
import { BusyOverlay, Button, Chip } from '../components/ui';
import { confirmAsync, promptText } from '../components/Dialogs';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import { applyMarks, findTextBoxes } from '../services/proToolsService';

type Props = NativeStackScreenProps<RootParams, 'Redact'>;
const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

export default function RedactScreen({ route, navigation }: Props): React.JSX.Element {
  const { pageId } = route.params;
  const [page, setPage] = useState<PageRecord | null>(null);
  const [mode, setMode] = useState<'redact' | 'highlight'>('redact');
  const [rects, setRects] = useState<Rect[]>([]);
  const [live, setLive] = useState<{ x: number; y: number; w: number; h: number } | null>(null);
  const [box, setBox] = useState({ w: 0, h: 0 });
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const pg = await storage.getPage(pageId);
      if (!pg) navigation.goBack();
      else setPage(pg);
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const scale = page && box.w ? Math.min(box.w / page.width, box.h / page.height) : 0;
  const dw = page ? page.width * scale : 0;
  const dh = page ? page.height * scale : 0;
  const ox = (box.w - dw) / 2;
  const oy = (box.h - dh) / 2;

  const geo = useRef({ dw, dh, ox, oy });
  geo.current = { dw, dh, ox, oy };
  const startPt = useRef({ x: 0, y: 0 });
  const liveRef = useRef<typeof live>(null);

  const responder = useMemo(
    () =>
      PanResponder.create({
        onStartShouldSetPanResponder: () => true,
        onMoveShouldSetPanResponder: () => true,
        onPanResponderTerminationRequest: () => false,
        onPanResponderGrant: (e) => {
          startPt.current = { x: e.nativeEvent.locationX, y: e.nativeEvent.locationY };
          liveRef.current = { x: startPt.current.x, y: startPt.current.y, w: 0, h: 0 };
          setLive(liveRef.current);
        },
        onPanResponderMove: (_, g) => {
          const s = startPt.current;
          liveRef.current = { x: Math.min(s.x, s.x + g.dx), y: Math.min(s.y, s.y + g.dy), w: Math.abs(g.dx), h: Math.abs(g.dy) };
          setLive(liveRef.current);
        },
        onPanResponderRelease: () => {
          const r = liveRef.current;
          const { dw: w, dh: h, ox: x0, oy: y0 } = geo.current;
          liveRef.current = null;
          setLive(null);
          if (!r || !w || !h) return;
          const nx = clamp01((r.x - x0) / w);
          const ny = clamp01((r.y - y0) / h);
          const nx2 = clamp01((r.x + r.w - x0) / w);
          const ny2 = clamp01((r.y + r.h - y0) / h);
          if (nx2 - nx < 0.01 || ny2 - ny < 0.005) return;
          setRects((prev) => [...prev, { x: nx, y: ny, w: nx2 - nx, h: ny2 - ny }]);
        },
      }),
    [],
  );

  const findText = async () => {
    if (!page) return;
    const term = await promptText('Mark every occurrence of…', '', 'word or phrase');
    if (!term?.trim()) return;
    setBusy('Searching the page…');
    try {
      const found = await findTextBoxes(page.uri, term);
      if (!found.length) Alert.alert('Not found', `"${term}" was not found on this page.`);
      else setRects((prev) => [...prev, ...found]);
    } catch (e) {
      Alert.alert('Search failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const apply = async () => {
    if (!page || !rects.length) return;
    if (mode === 'redact') {
      const ok = await confirmAsync(
        'Permanently redact?',
        'Black boxes are burned into the page and the original image is deleted from this device. This cannot be undone.',
        'Redact',
        true,
      );
      if (!ok) return;
    }
    setBusy(mode === 'redact' ? 'Redacting…' : 'Highlighting…');
    try {
      const out = await applyMarks(page.uri, rects, mode);
      await storage.replacePageImage(page.id, out.uri, { width: out.width, height: out.height }, mode === 'redact');
      if (mode === 'redact') {
        setBusy('Refreshing text index…');
        try {
          await ocr.ocrPage(page.id);
        } catch {
          /* best effort */
        }
      }
      navigation.navigate('Document', { docId: page.docId });
    } catch (e) {
      Alert.alert('Could not apply', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  if (!page) {
    return (
      <View style={[styles.root, { alignItems: 'center', justifyContent: 'center' }]}>
        <ActivityIndicator color={colors.primary} />
      </View>
    );
  }

  const fill = mode === 'redact' ? 'rgba(0,0,0,0.88)' : 'rgba(255,230,0,0.45)';
  const stroke = mode === 'redact' ? colors.danger : '#FACC15';

  return (
    <View style={styles.root}>
      <View style={styles.modeRow}>
        <Chip label="Redact (black out)" icon="eye-off" active={mode === 'redact'} onPress={() => setMode('redact')} />
        <Chip label="Highlight" icon="color-fill" active={mode === 'highlight'} onPress={() => setMode('highlight')} />
      </View>
      <View style={styles.stage} onLayout={(e) => setBox({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}>
        {scale > 0 ? (
          <>
            <Image source={{ uri: page.uri }} style={{ position: 'absolute', left: ox, top: oy, width: dw, height: dh }} resizeMode="stretch" />
            <Svg style={StyleSheet.absoluteFill} pointerEvents="none">
              {rects.map((r, i) => (
                <SvgRect key={i} x={ox + r.x * dw} y={oy + r.y * dh} width={r.w * dw} height={r.h * dh} fill={fill} stroke={stroke} strokeWidth={1.5} />
              ))}
              {live ? <SvgRect x={live.x} y={live.y} width={live.w} height={live.h} fill={fill} stroke={stroke} strokeWidth={1.5} strokeDasharray="6 4" /> : null}
            </Svg>
            <View style={StyleSheet.absoluteFill} {...responder.panHandlers} />
          </>
        ) : null}
      </View>
      <View style={styles.panel}>
        <Text style={styles.hint}>
          Drag on the page to draw boxes, or let OCR find text for you. {rects.length ? `${rects.length} mark${rects.length === 1 ? '' : 's'}.` : ''}
        </Text>
        <View style={styles.row}>
          <Button title="Find text" icon="search" variant="secondary" onPress={findText} style={{ flex: 1, marginRight: 8 }} />
          <Button title="Undo" icon="arrow-undo" variant="secondary" disabled={!rects.length} onPress={() => setRects((r) => r.slice(0, -1))} style={{ flex: 1, marginRight: 8 }} />
          <Button title="Clear" variant="secondary" disabled={!rects.length} onPress={() => setRects([])} style={{ flex: 1 }} />
        </View>
        <View style={[styles.row, { marginTop: 8 }]}>
          <Button title="Cancel" variant="secondary" onPress={() => navigation.goBack()} style={{ flex: 1, marginRight: 8 }} />
          <Button
            title={mode === 'redact' ? 'Apply redaction' : 'Apply highlight'}
            icon="checkmark"
            variant={mode === 'redact' ? 'danger' : 'primary'}
            disabled={!rects.length}
            onPress={apply}
            style={{ flex: 2 }}
          />
        </View>
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  modeRow: { flexDirection: 'row', padding: 12, backgroundColor: colors.surface },
  stage: { flex: 1, backgroundColor: '#000' },
  panel: { backgroundColor: colors.surface, padding: 14, borderTopWidth: 1, borderTopColor: colors.border },
  hint: { color: colors.muted, fontSize: 12.5, marginBottom: 10 },
  row: { flexDirection: 'row' },
});
