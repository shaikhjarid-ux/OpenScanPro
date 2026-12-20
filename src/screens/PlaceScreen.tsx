import React, { useEffect, useMemo, useRef, useState } from 'react';
import { ActivityIndicator, Alert, Image, PanResponder, StyleSheet, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors } from '../theme';
import type { RootParams } from '../navigation';
import type { AssetRecord, PageRecord } from '../types';
import { BusyOverlay, Button } from '../components/ui';
import { Slider } from '../components/Slider';
import * as storage from '../services/storageService';
import { applyOverlay } from '../services/proToolsService';
import { getImageSize } from '../services/pixelEngine';

type Props = NativeStackScreenProps<RootParams, 'Place'>;
const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

export default function PlaceScreen({ route, navigation }: Props): React.JSX.Element {
  const { pageId, assetId } = route.params;
  const [page, setPage] = useState<PageRecord | null>(null);
  const [asset, setAsset] = useState<AssetRecord | null>(null);
  const [aspect, setAspect] = useState(2);
  const [pos, setPos] = useState({ cx: 0.5, cy: 0.78 });
  const [widthPct, setWidthPct] = useState(35);
  const [box, setBox] = useState({ w: 0, h: 0 });
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const pg = await storage.getPage(pageId);
      const as = await storage.getAsset(assetId);
      if (!pg || !as) {
        navigation.goBack();
        return;
      }
      const size = await getImageSize(as.uri);
      setAspect(size.width / size.height);
      setPage(pg);
      setAsset(as);
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const scale = page && box.w ? Math.min(box.w / page.width, box.h / page.height) : 0;
  const dw = page ? page.width * scale : 0;
  const dh = page ? page.height * scale : 0;
  const ox = (box.w - dw) / 2;
  const oy = (box.h - dh) / 2;
  const ow = dw * (widthPct / 100);
  const oh = ow / aspect;

  const latest = useRef({ dw, dh, pos });
  latest.current = { dw, dh, pos };
  const start = useRef({ cx: 0, cy: 0 });
  const responder = useMemo(
    () =>
      PanResponder.create({
        onStartShouldSetPanResponder: () => true,
        onPanResponderTerminationRequest: () => false,
        onPanResponderGrant: () => {
          start.current = { cx: latest.current.pos.cx, cy: latest.current.pos.cy };
        },
        onPanResponderMove: (_, g) => {
          const { dw: w, dh: h } = latest.current;
          if (!w || !h) return;
          setPos({ cx: clamp01(start.current.cx + g.dx / w), cy: clamp01(start.current.cy + g.dy / h) });
        },
      }),
    [],
  );

  const apply = async () => {
    if (!page || !asset) return;
    setBusy('Placing on page…');
    try {
      const out = await applyOverlay(page.uri, asset.uri, { cx: pos.cx, cy: pos.cy, widthFrac: widthPct / 100 });
      await storage.replacePageImage(page.id, out.uri, { width: out.width, height: out.height }, false);
      navigation.navigate('Document', { docId: page.docId });
    } catch (e) {
      Alert.alert('Could not place', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  if (!page || !asset) {
    return (
      <View style={[styles.root, { alignItems: 'center', justifyContent: 'center' }]}>
        <ActivityIndicator color={colors.primary} />
      </View>
    );
  }

  return (
    <View style={styles.root}>
      <View style={styles.stage} onLayout={(e) => setBox({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}>
        {scale > 0 ? (
          <>
            <Image source={{ uri: page.uri }} style={{ position: 'absolute', left: ox, top: oy, width: dw, height: dh }} resizeMode="stretch" />
            <View
              {...responder.panHandlers}
              style={[styles.overlay, { left: ox + pos.cx * dw - ow / 2, top: oy + pos.cy * dh - oh / 2, width: ow, height: oh }]}
            >
              <Image source={{ uri: asset.uri }} style={{ width: '100%', height: '100%' }} resizeMode="contain" pointerEvents="none" />
            </View>
          </>
        ) : null}
      </View>
      <View style={styles.panel}>
        <Slider label="Size" value={widthPct} min={8} max={90} onChange={setWidthPct} format={(v) => `${v}%`} />
        <View style={{ flexDirection: 'row', marginTop: 8 }}>
          <Button title="Cancel" variant="secondary" onPress={() => navigation.goBack()} style={{ flex: 1, marginRight: 8 }} />
          <Button title="Place on page" icon="checkmark" onPress={apply} style={{ flex: 2 }} />
        </View>
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  stage: { flex: 1, backgroundColor: '#000' },
  overlay: { position: 'absolute', borderWidth: 1.5, borderColor: colors.primary, borderStyle: 'dashed' },
  panel: { backgroundColor: colors.surface, padding: 14, borderTopWidth: 1, borderTopColor: colors.border },
});
