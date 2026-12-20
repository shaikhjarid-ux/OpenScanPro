import React, { useEffect, useRef, useState } from 'react';
import { ActivityIndicator, Alert, Image, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors } from '../theme';
import type { RootParams } from '../navigation';
import type { Corners, EraseStroke, FilterPreset } from '../types';
import { BusyOverlay, Button, Chip } from '../components/ui';
import { PerspectiveCropper } from '../components/CornerCropper';
import { EraseCanvas } from '../components/EraseCanvas';
import { Slider } from '../components/Slider';
import { draft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import { autoDetectCorners } from '../services/scannerService';
import { smartEraseImage } from '../services/proToolsService';
import { FILTER_PRESETS, adjustRaster, normalizeRotation, renderBaseRaster, renderPage } from '../services/filterService';
import { fullFrameCorners, getImageSize, isFullFrame, rasterToDataUri, type Raster } from '../services/pixelEngine';

type Props = NativeStackScreenProps<RootParams, 'PageEdit'>;
type Tab = 'crop' | 'filter' | 'erase';

interface Spec {
  originalUri: string;
  width: number;
  height: number;
  corners: Corners;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

const TABS: { key: Tab; label: string; icon: React.ComponentProps<typeof Ionicons>['name'] }[] = [
  { key: 'crop', label: 'Crop', icon: 'crop' },
  { key: 'filter', label: 'Filters', icon: 'color-filter' },
  { key: 'erase', label: 'Erase', icon: 'brush' },
];

export default function PageEditScreen({ route, navigation }: Props): React.JSX.Element {
  const p = route.params;
  const [spec, setSpec] = useState<Spec | null>(null);
  const [tab, setTab] = useState<Tab>('crop');
  const [busy, setBusy] = useState<string | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [previewSize, setPreviewSize] = useState({ w: 1, h: 1 });
  const [previewBusy, setPreviewBusy] = useState(false);
  const [strokes, setStrokes] = useState<EraseStroke[]>([]);
  const [brushPct, setBrushPct] = useState(5); // brush diameter as % of page width
  const baseRef = useRef<{ key: string; raster: Raster } | null>(null);

  useEffect(() => {
    (async () => {
      let src: { originalUri: string; corners: Corners | null; rotation: number; filter: FilterPreset; brightness: number; contrast: number } | undefined;
      if (p.source === 'draft') {
        src = draft.get().pages.find((x) => x.key === p.key);
      } else {
        src = (await storage.getPage(p.pageId)) ?? undefined;
      }
      if (!src) {
        navigation.goBack();
        return;
      }
      const size = await getImageSize(src.originalUri);
      setSpec({
        originalUri: src.originalUri,
        width: size.width,
        height: size.height,
        corners: src.corners ?? fullFrameCorners(0),
        rotation: src.rotation,
        filter: src.filter,
        brightness: src.brightness,
        contrast: src.contrast,
      });
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Erase strokes are painted on the processed preview, so they are dropped when crop / filter / rotation change.
  const resultKey = spec ? JSON.stringify([spec.corners, spec.rotation, spec.filter, spec.brightness, spec.contrast]) : '';
  useEffect(() => {
    setStrokes([]);
  }, [resultKey]);

  // Live preview (Filters + Erase tabs): the crop+rotate raster is cached, so slider drags only re-run the cheap filter pass.
  useEffect(() => {
    if (!spec || tab === 'crop') return;
    let cancelled = false;
    const timer = setTimeout(async () => {
      try {
        const key = JSON.stringify([spec.originalUri, spec.corners, spec.rotation]);
        if (!baseRef.current || baseRef.current.key !== key) {
          setPreviewBusy(true);
          const raster = await renderBaseRaster(spec.originalUri, spec.corners, spec.rotation, 900);
          baseRef.current = { key, raster };
        }
        const out = adjustRaster(baseRef.current.raster, spec.filter, spec.brightness, spec.contrast);
        if (!cancelled) {
          setPreviewSize({ w: out.width, h: out.height });
          setPreview(rasterToDataUri(out, 80));
        }
      } catch (e) {
        if (!cancelled) Alert.alert('Preview failed', e instanceof Error ? e.message : String(e));
      } finally {
        if (!cancelled) setPreviewBusy(false);
      }
    }, 150);
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [spec, tab]);

  if (!spec) {
    return (
      <View style={[styles.root, { alignItems: 'center', justifyContent: 'center' }]}>
        <ActivityIndicator color={colors.primary} />
      </View>
    );
  }

  const patch = (next: Partial<Spec>) => setSpec((s) => (s ? { ...s, ...next } : s));

  const detect = async () => {
    setBusy('Detecting edges…');
    try {
      patch({ corners: await autoDetectCorners(spec.originalUri) });
    } catch (e) {
      Alert.alert('Detection failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const apply = async () => {
    setBusy('Rendering page…');
    try {
      const corners = isFullFrame(spec.corners) ? null : spec.corners;
      const out = await renderPage({
        originalUri: spec.originalUri,
        corners,
        rotation: spec.rotation,
        filter: spec.filter,
        brightness: spec.brightness,
        contrast: spec.contrast,
      });

      if (strokes.length) {
        // Smart Erase bakes crop + filters + erase into one final image.
        setBusy('Erasing…');
        const er = await smartEraseImage(out.uri, strokes);
        if (p.source === 'draft') {
          draft.update(p.key, {
            originalUri: er.uri,
            uri: er.uri,
            width: er.width,
            height: er.height,
            corners: null,
            rotation: 0,
            filter: 'original',
            brightness: 0,
            contrast: 0,
          });
        } else {
          await storage.replacePageImage(p.pageId, er.uri, { width: er.width, height: er.height }, false);
        }
      } else {
        const edit = {
          corners,
          rotation: spec.rotation,
          filter: spec.filter,
          brightness: spec.brightness,
          contrast: spec.contrast,
        };
        if (p.source === 'draft') {
          draft.update(p.key, { ...edit, uri: out.uri, width: out.width, height: out.height });
        } else {
          await storage.updatePageEdit(p.pageId, { ...edit, tempUri: out.uri, width: out.width, height: out.height });
        }
      }

      if (p.source === 'doc' && (await storage.getSetting('autoOcr', '1')) === '1') {
        setBusy('Updating text…');
        try {
          await ocr.ocrPage(p.pageId);
        } catch {
          /* best effort */
        }
      }
      navigation.goBack();
    } catch (e) {
      Alert.alert('Could not apply', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  return (
    <View style={styles.root}>
      <View style={styles.tabs}>
        {TABS.map((t) => (
          <Pressable key={t.key} style={[styles.tab, tab === t.key && styles.tabOn]} onPress={() => setTab(t.key)}>
            <Ionicons name={t.icon} size={16} color={tab === t.key ? colors.primary : colors.muted} />
            <Text style={[styles.tabText, tab === t.key && { color: colors.primary }]}>{t.label}</Text>
          </Pressable>
        ))}
      </View>

      {tab === 'crop' ? (
        <>
          <PerspectiveCropper
            uri={spec.originalUri}
            imageWidth={spec.width}
            imageHeight={spec.height}
            corners={spec.corners}
            onChange={(corners) => patch({ corners })}
          />
          <View style={styles.panel}>
            <Text style={styles.hint}>Drag the four handles onto the corners of the page. A magnifier shows exactly where you are.</Text>
            <View style={styles.row}>
              <Button title="Auto-detect" icon="sparkles" variant="secondary" onPress={detect} style={{ flex: 1, marginRight: 8 }} />
              <Button title="Full frame" icon="expand" variant="secondary" onPress={() => patch({ corners: fullFrameCorners(0) })} style={{ flex: 1 }} />
            </View>
          </View>
        </>
      ) : null}

      {tab === 'filter' ? (
        <>
          <View style={styles.previewBox}>
            {preview ? <Image source={{ uri: preview }} style={{ flex: 1 }} resizeMode="contain" /> : null}
            {previewBusy ? <ActivityIndicator style={StyleSheet.absoluteFill} color={colors.primary} /> : null}
          </View>
          <ScrollView style={styles.panelScroll} contentContainerStyle={{ padding: 14 }}>
            <ScrollView horizontal showsHorizontalScrollIndicator={false}>
              {FILTER_PRESETS.map((f) => (
                <Chip key={f.key} label={f.label} active={spec.filter === f.key} onPress={() => patch({ filter: f.key })} />
              ))}
            </ScrollView>
            <Slider label="Brightness" value={spec.brightness} min={-100} max={100} onChange={(v) => patch({ brightness: v })} />
            <Slider label="Contrast" value={spec.contrast} min={-100} max={100} onChange={(v) => patch({ contrast: v })} />
            <View style={[styles.row, { marginTop: 6 }]}>
              <Button title="Rotate left" icon="arrow-undo" variant="secondary" onPress={() => patch({ rotation: normalizeRotation(spec.rotation - 90) })} style={{ flex: 1, marginRight: 8 }} />
              <Button title="Rotate right" icon="arrow-redo" variant="secondary" onPress={() => patch({ rotation: normalizeRotation(spec.rotation + 90) })} style={{ flex: 1 }} />
            </View>
            <Button title="Reset adjustments" variant="ghost" onPress={() => patch({ filter: 'original', brightness: 0, contrast: 0, rotation: 0 })} />
          </ScrollView>
        </>
      ) : null}

      {tab === 'erase' ? (
        <>
          <View style={styles.previewBox}>
            {preview ? (
              <EraseCanvas
                uri={preview}
                imageWidth={previewSize.w}
                imageHeight={previewSize.h}
                strokes={strokes}
                brush={brushPct / 200}
                onChange={setStrokes}
              />
            ) : null}
            {previewBusy ? <ActivityIndicator style={StyleSheet.absoluteFill} color={colors.primary} pointerEvents="none" /> : null}
          </View>
          <View style={styles.panel}>
            <Text style={styles.hint}>
              Paint over fingers, staples or edge shadows. They are filled with the surrounding paper colour when you tap Apply, and your crop and filter are baked in.
            </Text>
            <Slider label="Brush size" value={brushPct} min={1} max={14} onChange={setBrushPct} format={(v) => `${v}%`} />
            <View style={styles.row}>
              <Button title="Undo" icon="arrow-undo" variant="secondary" disabled={!strokes.length} onPress={() => setStrokes((s) => s.slice(0, -1))} style={{ flex: 1, marginRight: 8 }} />
              <Button title="Clear" variant="secondary" disabled={!strokes.length} onPress={() => setStrokes([])} style={{ flex: 1 }} />
            </View>
          </View>
        </>
      ) : null}

      <View style={styles.bottom}>
        <Button title="Cancel" variant="secondary" onPress={() => navigation.goBack()} style={{ flex: 1, marginRight: 8 }} />
        <Button title="Apply" icon="checkmark" onPress={apply} style={{ flex: 2 }} />
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  tabs: { flexDirection: 'row', backgroundColor: colors.surface, borderBottomWidth: 1, borderBottomColor: colors.border },
  tab: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', paddingVertical: 13 },
  tabOn: { borderBottomWidth: 2, borderBottomColor: colors.primary },
  tabText: { color: colors.muted, fontWeight: '700', fontSize: 13.5, marginLeft: 7 },
  panel: { backgroundColor: colors.surface, padding: 14 },
  panelScroll: { backgroundColor: colors.surface, maxHeight: 290 },
  hint: { color: colors.muted, fontSize: 12.5, marginBottom: 10, lineHeight: 18 },
  row: { flexDirection: 'row' },
  previewBox: { flex: 1, backgroundColor: '#000' },
  bottom: { flexDirection: 'row', padding: 12, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
});
