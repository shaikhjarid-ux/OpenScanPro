/**
 * Private lock: fingerprint / face unlock with a 4-digit PIN fallback.
 * The PIN is stored only as a salted SHA-256 hash in the Android Keystore-backed secure store.
 * Whole-app lock and per-folder locks share the same PIN.
 */
import * as SecureStore from 'expo-secure-store';
import * as Crypto from 'expo-crypto';
import * as LocalAuthentication from 'expo-local-authentication';

const K = {
  hash: 'osp_pin_hash',
  salt: 'osp_pin_salt',
  app: 'osp_lock_app',
  bio: 'osp_lock_bio',
  fails: 'osp_pin_fails',
  until: 'osp_pin_until',
};

/** Leaving the app for longer than this re-locks it (short trips to the scanner / share sheet do not). */
export const AWAY_GRACE_MS = 60_000;
const MAX_FREE_ATTEMPTS = 5;

let appLocked = false;
let appLockOn = false;
let unlocked = new Set<number>();
const listeners = new Set<() => void>();
const emit = () => listeners.forEach((l) => l());

export const subscribeLock = (l: () => void): (() => void) => {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
};
export const getAppLocked = (): boolean => appLocked;
export const setAppLocked = (v: boolean): void => {
  appLocked = v;
  emit();
};

export const getUnlockedFolders = (): number[] => Array.from(unlocked);
export const markFolderUnlocked = (id: number): void => {
  unlocked.add(id);
  emit();
};
export const relockFolder = (id: number): void => {
  unlocked.delete(id);
  emit();
};
export const relockFolders = (): void => {
  unlocked = new Set();
  emit();
};

export async function hasPin(): Promise<boolean> {
  return !!(await SecureStore.getItemAsync(K.hash));
}

export async function isAppLockEnabled(): Promise<boolean> {
  return (await SecureStore.getItemAsync(K.app)) === '1';
}

export async function setAppLockEnabled(on: boolean): Promise<void> {
  await SecureStore.setItemAsync(K.app, on ? '1' : '0');
  appLockOn = on;
}

export async function isBiometricEnabled(): Promise<boolean> {
  return (await SecureStore.getItemAsync(K.bio)) === '1';
}

export async function setBiometricEnabled(on: boolean): Promise<void> {
  await SecureStore.setItemAsync(K.bio, on ? '1' : '0');
}

export async function biometricAvailable(): Promise<boolean> {
  try {
    return (await LocalAuthentication.hasHardwareAsync()) && (await LocalAuthentication.isEnrolledAsync());
  } catch {
    return false;
  }
}

/** Loads the persisted settings and locks the app immediately if app lock is on. */
export async function initLock(): Promise<void> {
  appLockOn = (await isAppLockEnabled()) && (await hasPin());
  appLocked = appLockOn;
  emit();
}

/** Call when the app returns from the background after the grace period. */
export function lockOnResume(): void {
  unlocked = new Set();
  if (appLockOn) appLocked = true;
  emit();
}

const hashPin = (pin: string, salt: string): Promise<string> =>
  Crypto.digestStringAsync(Crypto.CryptoDigestAlgorithm.SHA256, `${salt}:${pin}`);

export async function setPin(pin: string): Promise<void> {
  if (!/^\d{4}$/.test(pin)) throw new Error('The PIN must be exactly 4 digits.');
  const bytes = await Crypto.getRandomBytesAsync(16);
  const salt = Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
  await SecureStore.setItemAsync(K.salt, salt);
  await SecureStore.setItemAsync(K.hash, await hashPin(pin, salt));
  await SecureStore.setItemAsync(K.fails, '0');
  await SecureStore.deleteItemAsync(K.until);
}

export interface PinResult {
  ok: boolean;
  /** Milliseconds the user must wait before trying again (after too many failures). */
  waitMs?: number;
  attemptsLeft?: number;
}

export async function verifyPin(pin: string): Promise<PinResult> {
  const until = Number((await SecureStore.getItemAsync(K.until)) ?? '0');
  if (Date.now() < until) return { ok: false, waitMs: until - Date.now() };
  const salt = await SecureStore.getItemAsync(K.salt);
  const hash = await SecureStore.getItemAsync(K.hash);
  if (!salt || !hash) return { ok: true };
  if ((await hashPin(pin, salt)) === hash) {
    await SecureStore.setItemAsync(K.fails, '0');
    await SecureStore.deleteItemAsync(K.until);
    return { ok: true };
  }
  const fails = Number((await SecureStore.getItemAsync(K.fails)) ?? '0') + 1;
  await SecureStore.setItemAsync(K.fails, String(fails));
  if (fails >= MAX_FREE_ATTEMPTS) {
    // 30 s after the 5th miss, doubling every further 5 misses, capped at 10 minutes.
    const wait = Math.min(600_000, 30_000 * 2 ** (Math.floor(fails / MAX_FREE_ATTEMPTS) - 1));
    await SecureStore.setItemAsync(K.until, String(Date.now() + wait));
    return { ok: false, waitMs: wait };
  }
  return { ok: false, attemptsLeft: MAX_FREE_ATTEMPTS - fails };
}

/** Prompts for fingerprint / face. Resolves false when disabled, unavailable, cancelled or failed. */
export async function tryBiometric(reason: string): Promise<boolean> {
  if (!(await isBiometricEnabled()) || !(await biometricAvailable())) return false;
  try {
    const res = await LocalAuthentication.authenticateAsync({
      promptMessage: reason,
      cancelLabel: 'Use PIN',
      disableDeviceFallback: true,
    });
    return res.success;
  } catch {
    return false;
  }
}
