import React, { useMemo, useRef, useState } from 'react';
import { Image, LayoutChangeEvent, PanResponder, StyleSheet, View } from 'react-native';
import Svg, { Line, Polygon } from 'react-native-svg';
import type { Corners } from '../types';
import { colors } from '../theme';

interface Props {
  uri: string;
  imageWidth: number;
  imageHeight: number;
  corners: Corners;
  onChange: (c: Corners) => void;
}

const TOUCH = 52;
const LOUPE = 120;
const ZOOM = 3;
const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);
const clamp = (v: number, lo: number, hi: number) => (v < lo ? lo : v > hi ? hi : v);

/**
 * Manual 4-point perspective crop. While a corner is dragged, a circular loupe floats above
 * the finger showing a 3x magnified view with the crop edges, so the thumb never hides the corner.
 */
export function PerspectiveCropper({ uri, imageWidth, imageHeight, corners, onChange }: Props): React.JSX.Element {
  const [box, setBox] = useState({ w: 0, h: 0 });
  const [active, setActive] = useState<number | null>(null);
  const scale = box.w && box.h ? Math.min(box.w / imageWidth, box.h / imageHeight) : 0;
  const dw = imageWidth * scale;
  const dh = imageHeight * scale;
  const ox = (box.w - dw) / 2;
  const oy = (box.h - dh) / 2;

  const latest = useRef({ corners, onChange, dw, dh });
  latest.current = { corners, onChange, dw, dh };

  const responders = useMemo(
    () =>
      [0, 1, 2, 3].map((i) => {
        let start = { x: 0, y: 0 };
        return PanResponder.create({
          onStartShouldSetPanResponder: () => true,
          onPanResponderTerminationRequest: () => false,
          onPanResponderGrant: () => {
            const c = latest.current.corners[i];
            start = { x: c.x, y: c.y };
            setActive(i);
          },
          onPanResponderMove: (_, g) => {
            const cur = latest.current;
            if (!cur.dw || !cur.dh) return;
            const next = cur.corners.map((c) => ({ ...c })) as Corners;
            next[i] = { x: clamp01(start.x + g.dx / cur.dw), y: clamp01(start.y + g.dy / cur.dh) };
            cur.onChange(next);
          },
          onPanResponderRelease: () => setActive(null),
          onPanResponderTerminate: () => setActive(null),
        });
      }),
    [],
  );

  const pts = corners.map((c) => `${ox + c.x * dw},${oy + c.y * dh}`).join(' ');

  // Loupe geometry (only while dragging).
  let loupe: React.JSX.Element | null = null;
  if (active !== null && scale > 0) {
    const c = corners[active];
    const hx = ox + c.x * dw;
    const hy = oy + c.y * dh;
    let left = clamp(hx - LOUPE / 2, 6, Math.max(6, box.w - LOUPE - 6));
    let top = hy - TOUCH / 2 - LOUPE - 14;
    if (top < 6) {
      // Corner is near the top edge: park the loupe beside the finger instead of under it.
      left = hx < box.w / 2 ? Math.min(box.w - LOUPE - 6, hx + TOUCH) : Math.max(6, hx - TOUCH - LOUPE);
      top = clamp(hy - LOUPE / 2, 6, Math.max(6, box.h - LOUPE - 6));
    }
    const lc = LOUPE / 2;
    const quad = corners.map((p) => `${lc + (p.x - c.x) * dw * ZOOM},${lc + (p.y - c.y) * dh * ZOOM}`).join(' ');
    loupe = (
      <View pointerEvents="none" style={[styles.loupe, { left, top }]}>
        <Image
          source={{ uri }}
          resizeMode="stretch"
          style={{
            position: 'absolute',
            width: dw * ZOOM,
            height: dh * ZOOM,
            left: lc - c.x * dw * ZOOM,
            top: lc - c.y * dh * ZOOM,
          }}
        />
        <Svg width={LOUPE} height={LOUPE} style={StyleSheet.absoluteFill}>
          <Polygon points={quad} fill="none" stroke={colors.primary} strokeWidth={2} />
          <Line x1={lc - 12} y1={lc} x2={lc + 12} y2={lc} stroke="#fff" strokeWidth={1.5} />
          <Line x1={lc} y1={lc - 12} x2={lc} y2={lc + 12} stroke="#fff" strokeWidth={1.5} />
        </Svg>
      </View>
    );
  }

  return (
    <View
      style={styles.box}
      onLayout={(e: LayoutChangeEvent) => setBox({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}
    >
      {scale > 0 ? (
        <>
          <Image source={{ uri }} style={{ position: 'absolute', left: ox, top: oy, width: dw, height: dh }} resizeMode="stretch" />
          <Svg style={StyleSheet.absoluteFill} pointerEvents="none">
            <Polygon points={pts} fill="rgba(76,141,255,0.20)" stroke={colors.primary} strokeWidth={2.5} />
          </Svg>
          {corners.map((c, i) => (
            <View
              key={i}
              {...responders[i].panHandlers}
              style={[styles.touch, { left: ox + c.x * dw - TOUCH / 2, top: oy + c.y * dh - TOUCH / 2 }]}
            >
              <View style={[styles.dot, active === i && { backgroundColor: colors.primary }]} />
            </View>
          ))}
          {loupe}
        </>
      ) : null}
    </View>
  );
}

/** Backwards-compatible name used by the editor. */
export const CornerCropper = PerspectiveCropper;

const styles = StyleSheet.create({
  box: { flex: 1, backgroundColor: '#000' },
  touch: { position: 'absolute', width: TOUCH, height: TOUCH, alignItems: 'center', justifyContent: 'center' },
  dot: {
    width: 26,
    height: 26,
    borderRadius: 13,
    backgroundColor: 'rgba(255,255,255,0.35)',
    borderWidth: 3,
    borderColor: colors.primary,
  },
  loupe: {
    position: 'absolute',
    width: LOUPE,
    height: LOUPE,
    borderRadius: LOUPE / 2,
    overflow: 'hidden',
    backgroundColor: '#000',
    borderWidth: 3,
    borderColor: colors.primary,
    elevation: 12,
  },
});
