import React, { useMemo, useRef, useState } from 'react';
import { PanResponder, StyleSheet, Text, View } from 'react-native';
import { colors } from '../theme';

interface Props {
  label?: string;
  value: number;
  min: number;
  max: number;
  onChange: (v: number) => void;
  onEnd?: (v: number) => void;
  format?: (v: number) => string;
}

export function Slider({ label, value, min, max, onChange, onEnd, format }: Props): React.JSX.Element {
  const [width, setWidth] = useState(1);
  const latest = useRef({ width, min, max, onChange, onEnd, value });
  latest.current = { width, min, max, onChange, onEnd, value };
  const startVal = useRef(value);

  const responder = useMemo(
    () =>
      PanResponder.create({
        onStartShouldSetPanResponder: () => true,
        onMoveShouldSetPanResponder: () => true,
        onPanResponderTerminationRequest: () => false,
        onPanResponderGrant: (e) => {
          const { width: w, min: lo, max: hi, onChange: change } = latest.current;
          const v = lo + Math.min(1, Math.max(0, e.nativeEvent.locationX / w)) * (hi - lo);
          startVal.current = v;
          change(Math.round(v));
        },
        onPanResponderMove: (_, g) => {
          const { width: w, min: lo, max: hi, onChange: change } = latest.current;
          const v = Math.min(hi, Math.max(lo, startVal.current + (g.dx / w) * (hi - lo)));
          change(Math.round(v));
        },
        onPanResponderRelease: () => latest.current.onEnd?.(latest.current.value),
      }),
    [],
  );

  const pct = (value - min) / (max - min);
  return (
    <View style={{ marginVertical: 6 }}>
      {label ? (
        <View style={styles.labelRow}>
          <Text style={styles.label}>{label}</Text>
          <Text style={styles.value}>{format ? format(value) : String(value)}</Text>
        </View>
      ) : null}
      <View style={styles.hit} onLayout={(e) => setWidth(Math.max(1, e.nativeEvent.layout.width))} {...responder.panHandlers}>
        <View style={styles.track} pointerEvents="none">
          <View style={[styles.fill, { width: `${pct * 100}%` }]} />
        </View>
        <View style={[styles.thumb, { left: `${pct * 100}%` }]} pointerEvents="none" />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  labelRow: { flexDirection: 'row', justifyContent: 'space-between' },
  label: { color: colors.muted, fontSize: 13, fontWeight: '600' },
  value: { color: colors.text, fontSize: 13, fontWeight: '700' },
  hit: { height: 36, justifyContent: 'center' },
  track: { height: 4, borderRadius: 2, backgroundColor: colors.border, overflow: 'hidden' },
  fill: { height: 4, backgroundColor: colors.primary },
  thumb: {
    position: 'absolute',
    width: 22,
    height: 22,
    borderRadius: 11,
    marginLeft: -11,
    backgroundColor: '#fff',
    borderWidth: 3,
    borderColor: colors.primary,
  },
});
