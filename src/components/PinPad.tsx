import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { colors } from '../theme';
import * as lock from '../services/lockService';

interface Props {
  title: string;
  subtitle?: string;
  /** verify: check against the saved PIN. create: ask twice and return the new PIN. */
  mode: 'verify' | 'create';
  onDone: (result: boolean | string) => void;
  onCancel?: () => void;
}

const KEYS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'bio', '0', 'del'];

export function PinPad({ title, subtitle, mode, onDone, onCancel }: Props): React.JSX.Element {
  const [digits, setDigits] = useState('');
  const [first, setFirst] = useState<string | null>(null);
  const [message, setMessage] = useState<string>('');
  const [bio, setBio] = useState(false);
  const busy = useRef(false);

  const tryBio = useCallback(async () => {
    if (mode !== 'verify') return;
    if (await lock.tryBiometric(title)) onDone(true);
  }, [mode, title, onDone]);

  useEffect(() => {
    (async () => {
      if (mode !== 'verify') return;
      const enabled = (await lock.isBiometricEnabled()) && (await lock.biometricAvailable());
      setBio(enabled);
      if (enabled) tryBio();
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const submit = async (pin: string) => {
    if (busy.current) return;
    busy.current = true;
    try {
      if (mode === 'create') {
        if (first === null) {
          setFirst(pin);
          setDigits('');
          setMessage('Enter the PIN again to confirm');
        } else if (first === pin) {
          onDone(pin);
        } else {
          setFirst(null);
          setDigits('');
          setMessage("PINs didn't match. Start again");
        }
        return;
      }
      const res = await lock.verifyPin(pin);
      if (res.ok) {
        onDone(true);
      } else {
        setDigits('');
        if (res.waitMs) setMessage(`Too many attempts. Try again in ${Math.ceil(res.waitMs / 1000)} s`);
        else setMessage(`Wrong PIN. ${res.attemptsLeft ?? 0} attempt(s) left`);
      }
    } finally {
      busy.current = false;
    }
  };

  const press = (k: string) => {
    if (k === 'bio') {
      tryBio();
      return;
    }
    if (k === 'del') {
      setDigits((d) => d.slice(0, -1));
      return;
    }
    if (digits.length >= 4) return;
    const next = digits + k;
    setDigits(next);
    if (next.length === 4) setTimeout(() => submit(next), 80);
  };

  const heading = mode === 'create' ? (first === null ? title : 'Confirm PIN') : title;

  return (
    <View style={styles.root}>
      <Ionicons name="lock-closed" size={38} color={colors.primary} />
      <Text style={styles.title}>{heading}</Text>
      {subtitle ? <Text style={styles.subtitle}>{subtitle}</Text> : null}
      <View style={styles.dots}>
        {[0, 1, 2, 3].map((i) => (
          <View key={i} style={[styles.dot, i < digits.length && styles.dotOn]} />
        ))}
      </View>
      <Text style={styles.message}>{message}</Text>
      <View style={styles.grid}>
        {KEYS.map((k) => {
          if (k === 'bio' && !bio) return <View key={k} style={styles.key} />;
          return (
            <Pressable key={k} style={({ pressed }) => [styles.key, pressed && { backgroundColor: colors.surface2 }]} onPress={() => press(k)}>
              {k === 'del' ? (
                <Ionicons name="backspace-outline" size={26} color={colors.text} />
              ) : k === 'bio' ? (
                <Ionicons name="finger-print" size={30} color={colors.primary} />
              ) : (
                <Text style={styles.keyText}>{k}</Text>
              )}
            </Pressable>
          );
        })}
      </View>
      {onCancel ? (
        <Pressable onPress={onCancel} style={{ padding: 14 }}>
          <Text style={{ color: colors.muted, fontSize: 15, fontWeight: '600' }}>Cancel</Text>
        </Pressable>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 24 },
  title: { color: colors.text, fontSize: 21, fontWeight: '800', marginTop: 14 },
  subtitle: { color: colors.muted, fontSize: 14, marginTop: 6, textAlign: 'center' },
  dots: { flexDirection: 'row', marginTop: 26 },
  dot: { width: 16, height: 16, borderRadius: 8, borderWidth: 2, borderColor: colors.muted, marginHorizontal: 9 },
  dotOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  message: { color: colors.warn, fontSize: 13.5, minHeight: 22, marginTop: 14, textAlign: 'center' },
  grid: { flexDirection: 'row', flexWrap: 'wrap', width: 270, marginTop: 8 },
  key: { width: 90, height: 74, alignItems: 'center', justifyContent: 'center', borderRadius: 37 },
  keyText: { color: colors.text, fontSize: 28, fontWeight: '600' },
});
