import React, { useMemo, useRef, useState } from 'react';
import { Image, PanResponder, StyleSheet, View } from 'react-native';
import Svg, { Circle, Polyline } from 'react-native-svg';
import type { EraseStroke, Point } from '../types';

interface Props {
  /** Image to paint on (a data URI or file uri). */
  uri: string;
  imageWidth: number;
  imageHeight: number;
  strokes: EraseStroke[];
  /** Brush radius as a fraction of the image width. */
  brush: number;
  onChange: (s: EraseStroke[]) => void;
}

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

/** Paint surface for the Smart Erase tool. Strokes are stored normalised, so they apply at any resolution. */
export function EraseCanvas({ uri, imageWidth, imageHeight, strokes, brush, onChange }: Props): React.JSX.Element {
  const [box, setBox] = useState({ w: 0, h: 0 });
  const [live, setLive] = useState<EraseStroke | null>(null);
  const scale = box.w && box.h ? Math.min(box.w / imageWidth, box.h / imageHeight) : 0;
  const dw = imageWidth * scale;
  const dh = imageHeight * scale;
  const ox = (box.w - dw) / 2;
  const oy = (box.h - dh) / 2;

  const latest = useRef({ dw, dh, ox, oy, strokes, brush, onChange });
  latest.current = { dw, dh, ox, oy, strokes, brush, onChange };
  const liveRef = useRef<EraseStroke | null>(null);

  const toNorm = (x: number, y: number): Point => {
    const g = latest.current;
    return { x: clamp01((x - g.ox) / g.dw), y: clamp01((y - g.oy) / g.dh) };
  };

  const responder = useMemo(
    () =>
      PanResponder.create({
        onStartShouldSetPanResponder: () => true,
        onMoveShouldSetPanResponder: () => true,
        onPanResponderTerminationRequest: () => false,
        onPanResponderGrant: (e) => {
          if (!latest.current.dw) return;
          liveRef.current = { r: latest.current.brush, pts: [toNorm(e.nativeEvent.locationX, e.nativeEvent.locationY)] };
          setLive(liveRef.current);
        },
        onPanResponderMove: (e) => {
          const cur = liveRef.current;
          if (!cur) return;
          liveRef.current = { r: cur.r, pts: [...cur.pts, toNorm(e.nativeEvent.locationX, e.nativeEvent.locationY)] };
          setLive(liveRef.current);
        },
        onPanResponderRelease: () => {
          const done = liveRef.current;
          liveRef.current = null;
          setLive(null);
          if (done) latest.current.onChange([...latest.current.strokes, done]);
        },
        onPanResponderTerminate: () => {
          liveRef.current = null;
          setLive(null);
        },
      }),
    [],
  );

  const draw = (s: EraseStroke, key: string) => {
    const px = s.pts.map((p) => ({ x: ox + p.x * dw, y: oy + p.y * dh }));
    const width = s.r * dw * 2;
    return (
      <React.Fragment key={key}>
        <Circle cx={px[0].x} cy={px[0].y} r={width / 2} fill="rgba(255,60,120,0.5)" />
        {px.length > 1 ? (
          <Polyline
            points={px.map((p) => `${p.x},${p.y}`).join(' ')}
            fill="none"
            stroke="rgba(255,60,120,0.5)"
            strokeWidth={width}
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        ) : null}
      </React.Fragment>
    );
  };

  return (
    <View
      style={styles.box}
      onLayout={(e) => setBox({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}
    >
      {scale > 0 ? (
        <>
          <Image source={{ uri }} style={{ position: 'absolute', left: ox, top: oy, width: dw, height: dh }} resizeMode="stretch" />
          <Svg style={StyleSheet.absoluteFill} pointerEvents="none">
            {strokes.map((s, i) => draw(s, `s${i}`))}
            {live ? draw(live, 'live') : null}
          </Svg>
          <View style={StyleSheet.absoluteFill} {...responder.panHandlers} />
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  box: { flex: 1, backgroundColor: '#000' },
});
