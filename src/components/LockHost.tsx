import React, { useEffect, useState, useSyncExternalStore } from 'react';
import { Modal, StyleSheet, View } from 'react-native';
import * as lock from '../services/lockService';
import { PinPad } from './PinPad';

interface Req {
  mode: 'verify' | 'create';
  title: string;
  subtitle?: string;
  resolve: (v: boolean | string | null) => void;
}

let show: ((r: Req) => void) | null = null;

/**
 * Asks the user to prove who they are (fingerprint / face, then PIN).
 * Resolves true when unlocked, false when cancelled. Resolves true immediately if no PIN exists.
 */
export async function requestUnlock(title: string, subtitle?: string): Promise<boolean> {
  if (!(await lock.hasPin())) return true;
  return new Promise<boolean>((resolve) => {
    if (!show) return resolve(false);
    show({ mode: 'verify', title, subtitle, resolve: (v) => resolve(v === true) });
  });
}

/** Asks for a new 4-digit PIN twice. Resolves the PIN, or null when cancelled. */
export function requestNewPin(title: string, subtitle?: string): Promise<string | null> {
  return new Promise<string | null>((resolve) => {
    if (!show) return resolve(null);
    show({ mode: 'create', title, subtitle, resolve: (v) => resolve(typeof v === 'string' ? v : null) });
  });
}

/** Modal used by requestUnlock / requestNewPin. Mount once near the app root. */
export function LockHost(): React.JSX.Element {
  const [req, setReq] = useState<Req | null>(null);
  useEffect(() => {
    show = (r) => setReq(r);
    return () => {
      show = null;
    };
  }, []);
  const finish = (value: boolean | string | null) => {
    req?.resolve(value);
    setReq(null);
  };
  return (
    <Modal visible={!!req} animationType="fade" onRequestClose={() => finish(null)}>
      {req ? (
        <PinPad
          key={`${req.mode}-${req.title}`}
          mode={req.mode}
          title={req.title}
          subtitle={req.subtitle}
          onDone={(v) => finish(v)}
          onCancel={() => finish(null)}
        />
      ) : (
        <View />
      )}
    </Modal>
  );
}

/** Full-screen lock that covers the whole app while "Lock the whole app" is on. */
export function AppLockGate(): React.JSX.Element | null {
  const locked = useSyncExternalStore(lock.subscribeLock, lock.getAppLocked);
  if (!locked) return null;
  return (
    <View style={StyleSheet.absoluteFill}>
      <PinPad mode="verify" title="OpenScan Pro is locked" subtitle="Use your fingerprint / face or enter your PIN" onDone={() => lock.setAppLocked(false)} />
    </View>
  );
}
