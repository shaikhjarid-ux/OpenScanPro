#!/usr/bin/env bash
# OpenScan Pro - phase 2 upgrade.
# Run INSIDE the openscan-pro/ folder created by setup.sh:   bash ../setup_pro.sh
# Adds: corner loupe, Whiteboard/PPT filter, Smart Erase, long-image export, ZIP vault backup/restore,
#       PDF page numbers / watermark / orientation / quality presets, fingerprint + PIN locks.
# Files it touches are overwritten with the phase-2 versions (use git diff to review).
set -euo pipefail

if [ ! -f package.json ] || [ ! -f src/services/pixelEngine.ts ]; then
  echo "Run this script inside the openscan-pro/ folder created by setup.sh." >&2
  exit 1
fi
echo "Applying OpenScan Pro phase 2 in $(pwd) ..."

mkdir -p '.github/workflows'
cat << 'EOF' > '.github/workflows/build-apk.yml'
name: Build Android APK

on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  build-apk:
    runs-on: ubuntu-latest
    timeout-minutes: 60
    env:
      GRADLE_OPTS: -Dorg.gradle.jvmargs=-Xmx4g -Dorg.gradle.daemon=false
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Set up Node 20
        uses: actions/setup-node@v4
        with:
          node-version: 20

      - name: Set up Java 17
        uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: 17

      - name: Set up Android SDK
        uses: android-actions/setup-android@v3

      - name: Install SDK platform and build tools
        run: |
          yes | sdkmanager --licenses > /dev/null || true
          sdkmanager --install "platform-tools" "platforms;android-35" "build-tools;35.0.0"

      - name: Install JS dependencies
        run: npm install

      - name: Check Expo SDK compatibility (non-blocking)
        continue-on-error: true
        run: npx expo-doctor

      - name: Type-check (non-blocking)
        continue-on-error: true
        run: npx tsc --noEmit

      - name: Generate native Android project (Expo prebuild)
        run: npx expo prebuild --platform android --no-install --clean

      - name: Bundle JS inside the debug APK
        # By default a debug build expects a Metro dev server. Marking no variant as
        # debuggable makes Gradle embed the JS bundle so the APK runs standalone.
        run: printf '\nreact {\n    debuggableVariants = []\n}\n' >> android/app/build.gradle

      - name: Build debug APK
        working-directory: android
        run: |
          chmod +x ./gradlew
          ./gradlew assembleDebug --no-daemon --stacktrace

      - name: Upload APK artifact
        uses: actions/upload-artifact@v4
        with:
          name: OpenScanPro-debug-apk
          path: android/app/build/outputs/apk/debug/app-debug.apk
          if-no-files-found: error
EOF

cat << 'EOF' > 'App.tsx'
import React, { useEffect, useState } from 'react';
import { ActivityIndicator, AppState, View } from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { DarkTheme, NavigationContainer, createNavigationContainerRef } from '@react-navigation/native';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { colors } from './src/theme';
import type { RootParams, TabParams } from './src/navigation';
import * as storage from './src/services/storageService';
import { setQuality } from './src/services/pixelEngine';
import { DialogHost } from './src/components/Dialogs';
import { TabBar } from './src/components/TabBar';
import { AppLockGate, LockHost } from './src/components/LockHost';
import * as lock from './src/services/lockService';
import DocsScreen from './src/screens/DocsScreen';
import ScanScreen from './src/screens/ScanScreen';
import ProToolsScreen from './src/screens/ProToolsScreen';
import SettingsScreen from './src/screens/SettingsScreen';
import DocumentScreen from './src/screens/DocumentScreen';
import DraftScreen from './src/screens/DraftScreen';
import PageEditScreen from './src/screens/PageEditScreen';
import SearchScreen from './src/screens/SearchScreen';
import AssetsScreen from './src/screens/AssetsScreen';
import PlaceScreen from './src/screens/PlaceScreen';
import RedactScreen from './src/screens/RedactScreen';
import IdCardScreen from './src/screens/IdCardScreen';
import PdfToolsScreen from './src/screens/PdfToolsScreen';

const Stack = createNativeStackNavigator<RootParams>();
const Tab = createBottomTabNavigator<TabParams>();
const navRef = createNavigationContainerRef<RootParams>();

const navTheme = {
  ...DarkTheme,
  colors: {
    ...DarkTheme.colors,
    background: colors.bg,
    card: colors.surface,
    text: colors.text,
    border: colors.border,
    primary: colors.primary,
  },
};

function Tabs(): React.JSX.Element {
  return (
    <Tab.Navigator
      tabBar={(props) => <TabBar {...props} />}
      screenOptions={{ headerShown: false }}
      initialRouteName="Docs"
    >
      <Tab.Screen name="Docs" component={DocsScreen} />
      <Tab.Screen name="Scan" component={ScanScreen} />
      <Tab.Screen name="ProTools" component={ProToolsScreen} />
      <Tab.Screen name="Settings" component={SettingsScreen} />
    </Tab.Navigator>
  );
}

export default function App(): React.JSX.Element {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    (async () => {
      await storage.initStorage();
      setQuality(await storage.getSetting('quality', 'high'));
      await lock.initLock();
      setReady(true);
    })();
  }, []);

  // Re-lock private folders (and the app, if enabled) after the app has been away for a while.
  useEffect(() => {
    let leftAt = 0;
    const sub = AppState.addEventListener('change', (state) => {
      if (state === 'background') {
        leftAt = Date.now();
      } else if (state === 'active' && leftAt) {
        const away = Date.now() - leftAt;
        leftAt = 0;
        if (away > lock.AWAY_GRACE_MS) {
          if (lock.getUnlockedFolders().length && navRef.isReady()) navRef.reset({ index: 0, routes: [{ name: 'Tabs' }] });
          lock.lockOnResume();
        }
      }
    });
    return () => sub.remove();
  }, []);

  if (!ready) {
    return (
      <View style={{ flex: 1, backgroundColor: colors.bg, alignItems: 'center', justifyContent: 'center' }}>
        <ActivityIndicator color={colors.primary} size="large" />
      </View>
    );
  }

  return (
    <GestureHandlerRootView style={{ flex: 1, backgroundColor: colors.bg }}>
      <SafeAreaProvider>
        <StatusBar style="light" />
        <NavigationContainer theme={navTheme} ref={navRef}>
          <Stack.Navigator
            screenOptions={{
              headerStyle: { backgroundColor: colors.surface },
              headerTintColor: colors.text,
              contentStyle: { backgroundColor: colors.bg },
            }}
          >
            <Stack.Screen name="Tabs" component={Tabs} options={{ headerShown: false }} />
            <Stack.Screen name="Document" component={DocumentScreen} options={{ title: 'Document' }} />
            <Stack.Screen name="Draft" component={DraftScreen} options={{ title: 'Review scan' }} />
            <Stack.Screen name="PageEdit" component={PageEditScreen} options={{ title: 'Edit page' }} />
            <Stack.Screen name="Search" component={SearchScreen} options={{ title: 'Search all text' }} />
            <Stack.Screen name="Assets" component={AssetsScreen} options={{ title: 'Signatures & stamps' }} />
            <Stack.Screen name="Place" component={PlaceScreen} options={{ title: 'Place on page' }} />
            <Stack.Screen name="Redact" component={RedactScreen} options={{ title: 'Redact / highlight' }} />
            <Stack.Screen name="IdCard" component={IdCardScreen} options={{ title: 'Layout tool' }} />
            <Stack.Screen name="PdfTools" component={PdfToolsScreen} options={{ title: 'PDF tools' }} />
          </Stack.Navigator>
        </NavigationContainer>
        <DialogHost />
        <LockHost />
        <AppLockGate />
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
EOF

cat << 'EOF' > 'app.json'
{
  "expo": {
    "name": "OpenScan Pro",
    "slug": "openscan-pro",
    "version": "1.0.0",
    "orientation": "portrait",
    "userInterfaceStyle": "dark",
    "backgroundColor": "#0B0D10",
    "newArchEnabled": false,
    "android": {
      "package": "org.openscan.pro",
      "versionCode": 1,
      "permissions": [
        "android.permission.CAMERA"
      ]
    },
    "plugins": [
      [
        "expo-image-picker",
        {
          "photosPermission": "OpenScan Pro imports photos from your gallery so you can turn them into scans.",
          "cameraPermission": "OpenScan Pro uses the camera to scan documents."
        }
      ],
      [
        "expo-local-authentication",
        {
          "faceIDPermission": "OpenScan Pro uses biometrics to unlock your private documents."
        }
      ],
      "expo-secure-store",
      [
        "expo-build-properties",
        {
          "android": {
            "minSdkVersion": 24
          }
        }
      ]
    ]
  }
}
EOF

cat << 'EOF' > 'package.json'
{
  "name": "openscan-pro",
  "version": "1.0.0",
  "private": true,
  "main": "index.ts",
  "scripts": {
    "start": "expo start",
    "android": "expo run:android",
    "prebuild": "expo prebuild --platform android",
    "typecheck": "tsc --noEmit"
  },
  "dependencies": {
    "@expo/vector-icons": "^14.0.4",
    "@react-native-ml-kit/text-recognition": "^1.5.2",
    "@react-navigation/bottom-tabs": "^6.6.1",
    "@react-navigation/native": "^6.1.18",
    "@react-navigation/native-stack": "^6.11.0",
    "base64-js": "^1.5.1",
    "buffer": "^6.0.3",
    "expo": "~52.0.46",
    "expo-build-properties": "~0.13.2",
    "expo-clipboard": "~7.0.1",
    "expo-crypto": "~14.0.2",
    "expo-document-picker": "~13.0.3",
    "expo-file-system": "~18.0.12",
    "expo-image-manipulator": "~13.0.6",
    "expo-image-picker": "~16.0.6",
    "expo-local-authentication": "~15.0.2",
    "expo-secure-store": "~14.0.1",
    "expo-sharing": "~13.0.1",
    "expo-sqlite": "~15.1.4",
    "expo-status-bar": "~2.0.1",
    "jpeg-js": "^0.4.4",
    "jszip": "^3.10.1",
    "pdf-lib": "^1.17.1",
    "react": "18.3.1",
    "react-native": "0.76.9",
    "react-native-document-scanner-plugin": "^2.0.2",
    "react-native-gesture-handler": "~2.20.2",
    "react-native-safe-area-context": "4.12.0",
    "react-native-screens": "~4.4.0",
    "react-native-signature-canvas": "^4.7.4",
    "react-native-svg": "15.8.0",
    "react-native-webview": "13.12.5",
    "upng-js": "^2.1.0"
  },
  "devDependencies": {
    "@babel/core": "^7.25.2",
    "@types/react": "~18.3.12",
    "typescript": "~5.3.3"
  }
}
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/CornerCropper.tsx'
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
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/EraseCanvas.tsx'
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
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/LockHost.tsx'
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
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/PdfOptionsModal.tsx'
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
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/PinPad.tsx'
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
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/DocsScreen.tsx'
import React, { useCallback, useEffect, useState } from 'react';
import { AppState, FlatList, Image, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useFocusEffect, useNavigation } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { DocRecord, FolderRecord } from '../types';
import * as storage from '../services/storageService';
import { Chip, Empty, IconButton, ScreenHeader, formatDate } from '../components/ui';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';
import { requestNewPin, requestUnlock } from '../components/LockHost';
import * as lock from '../services/lockService';

export default function DocsScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const [docs, setDocs] = useState<DocRecord[]>([]);
  const [folders, setFolders] = useState<FolderRecord[]>([]);
  const [folder, setFolder] = useState<'all' | 'none' | number>('all');
  const [query, setQuery] = useState('');

  const load = useCallback(async () => {
    const all = await storage.listFolders();
    const unlocked = lock.getUnlockedFolders();
    // A locked folder that is no longer unlocked (e.g. after re-lock) falls back to "All".
    if (typeof folder === 'number' && all.some((f) => f.id === folder && f.locked) && !unlocked.includes(folder)) {
      setFolder('all');
      return;
    }
    setFolders(all);
    setDocs(await storage.listDocuments({ folder, query, unlocked }));
  }, [folder, query]);

  // Refresh when returning to the app so re-locked folders disappear immediately.
  useEffect(() => {
    const sub = AppState.addEventListener('change', (s) => {
      if (s === 'active') load();
    });
    return () => sub.remove();
  }, [load]);

  const openFolder = async (f: FolderRecord) => {
    if (f.locked && !lock.getUnlockedFolders().includes(f.id)) {
      const ok = await requestUnlock(`Unlock "${f.name}"`, 'Private folder');
      if (!ok) return;
      lock.markFolderUnlocked(f.id);
    }
    setFolder(f.id);
  };

  const toggleFolderLock = async (f: FolderRecord) => {
    if (f.locked) {
      if (!(await requestUnlock('Remove folder lock', `"${f.name}" will no longer need a PIN`))) return;
      await storage.setFolderLocked(f.id, false);
      lock.relockFolder(f.id);
    } else {
      if (!(await lock.hasPin())) {
        const pin = await requestNewPin('Create a PIN', 'This PIN also unlocks other private folders and the app lock');
        if (!pin) return;
        await lock.setPin(pin);
      }
      await storage.setFolderLocked(f.id, true);
      lock.relockFolder(f.id);
      if (folder === f.id) setFolder('all');
    }
    load();
  };

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const newFolder = async () => {
    const name = await promptText('New folder', '', 'e.g. Receipts');
    if (name?.trim()) {
      const id = await storage.createFolder(name);
      setFolder(id);
    }
  };

  const folderMenu = (f: FolderRecord) => {
    actionSheet(f.name, [
      {
        label: f.locked ? 'Remove lock' : 'Lock with fingerprint / PIN',
        onPress: () => toggleFolderLock(f),
      },
      {
        label: 'Rename folder',
        onPress: async () => {
          const name = await promptText('Rename folder', f.name);
          if (name?.trim()) {
            await storage.renameFolder(f.id, name);
            load();
          }
        },
      },
      {
        label: 'Delete folder (documents are kept)',
        danger: true,
        onPress: async () => {
          if (await confirmAsync('Delete folder?', `"${f.name}" will be removed. Its documents move to Unfiled.`, 'Delete', true)) {
            await storage.deleteFolder(f.id);
            if (folder === f.id) setFolder('all');
            else load();
          }
        },
      },
    ]);
  };

  const docMenu = (d: DocRecord) => {
    actionSheet(d.title, [
      {
        label: 'Rename',
        onPress: async () => {
          const t = await promptText('Rename document', d.title);
          if (t?.trim()) {
            await storage.renameDocument(d.id, t);
            load();
          }
        },
      },
      {
        label: 'Move to folder',
        onPress: () =>
          actionSheet('Move to', [
            {
              label: 'Unfiled',
              onPress: async () => {
                await storage.moveDocument(d.id, null);
                load();
              },
            },
            ...folders.map((f) => ({
              label: f.name,
              onPress: async () => {
                await storage.moveDocument(d.id, f.id);
                load();
              },
            })),
          ]),
      },
      {
        label: 'Edit tags',
        onPress: async () => {
          const t = await promptText('Tags (comma separated)', d.tags.join(', '), 'invoice, 2026, tax');
          if (t !== null) {
            await storage.setDocumentTags(d.id, t.split(','));
            load();
          }
        },
      },
      {
        label: 'Delete document',
        danger: true,
        onPress: async () => {
          if (await confirmAsync('Delete document?', `"${d.title}" and its ${d.pageCount} page(s) will be erased from this device.`, 'Delete', true)) {
            await storage.deleteDocument(d.id);
            load();
          }
        },
      },
    ]);
  };

  return (
    <View style={styles.root}>
      <ScreenHeader
        title="OpenScan Pro"
        subtitle="Free, offline, no ads, no watermarks"
        right={<IconButton icon="search" onPress={() => nav.navigate('Search')} />}
      />
      <View style={styles.searchBox}>
        <Ionicons name="search" size={18} color={colors.muted} />
        <TextInput
          style={styles.searchInput}
          placeholder="Search titles and tags"
          placeholderTextColor={colors.muted}
          value={query}
          onChangeText={setQuery}
          returnKeyType="search"
        />
        {query ? <IconButton icon="close-circle" size={18} color={colors.muted} onPress={() => setQuery('')} /> : null}
      </View>
      <View style={{ height: 46 }}>
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ paddingHorizontal: 16, alignItems: 'center' }}>
          <Chip label="All" active={folder === 'all'} onPress={() => setFolder('all')} icon="albums-outline" />
          <Chip label="Unfiled" active={folder === 'none'} onPress={() => setFolder('none')} icon="file-tray-outline" />
          {folders.map((f) => (
            <Chip
              key={f.id}
              label={f.locked ? f.name : `${f.name} (${f.docCount})`}
              active={folder === f.id}
              onPress={() => openFolder(f)}
              onLongPress={() => folderMenu(f)}
              icon={f.locked ? 'lock-closed' : 'folder-outline'}
            />
          ))}
          <Chip label="New folder" onPress={newFolder} icon="add" />
        </ScrollView>
      </View>

      <FlatList
        data={docs}
        keyExtractor={(d) => String(d.id)}
        contentContainerStyle={{ padding: 16, paddingBottom: 40 }}
        ListEmptyComponent={
          <Empty
            icon="document-text-outline"
            title={query ? 'No matches' : 'No documents yet'}
            hint={query ? 'Try another title or tag, or use the search icon to search inside scanned text.' : 'Tap the Scan button below to capture your first document. Everything stays on this device.'}
          />
        }
        renderItem={({ item }) => (
          <Pressable
            style={({ pressed }) => [styles.card, pressed && { opacity: 0.8 }]}
            onPress={() => nav.navigate('Document', { docId: item.id })}
            onLongPress={() => docMenu(item)}
          >
            {item.coverUri ? (
              <Image source={{ uri: item.coverUri }} style={styles.thumb} />
            ) : (
              <View style={[styles.thumb, { alignItems: 'center', justifyContent: 'center' }]}>
                <Ionicons name="document" size={26} color={colors.border} />
              </View>
            )}
            <View style={{ flex: 1 }}>
              <Text style={styles.title} numberOfLines={1}>
                {item.title}
              </Text>
              <Text style={styles.meta}>
                {item.pageCount} page{item.pageCount === 1 ? '' : 's'} · {formatDate(item.updatedAt)}
              </Text>
              {item.tags.length ? (
                <View style={styles.tagRow}>
                  {item.tags.slice(0, 4).map((t) => (
                    <Text key={t} style={styles.tag}>
                      #{t}
                    </Text>
                  ))}
                </View>
              ) : null}
            </View>
            <IconButton icon="ellipsis-vertical" size={18} color={colors.muted} onPress={() => docMenu(item)} />
          </Pressable>
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  searchBox: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderRadius: radius.md,
    borderWidth: 1,
    borderColor: colors.border,
    marginHorizontal: 16,
    marginBottom: 10,
    paddingHorizontal: 12,
  },
  searchInput: { flex: 1, color: colors.text, paddingVertical: 11, paddingHorizontal: 8, fontSize: 15 },
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderRadius: radius.md,
    borderWidth: 1,
    borderColor: colors.border,
    padding: 10,
    marginBottom: 10,
  },
  thumb: { width: 58, height: 76, borderRadius: 8, backgroundColor: colors.surface2, marginRight: 14 },
  title: { color: colors.text, fontSize: 16, fontWeight: '700' },
  meta: { color: colors.muted, fontSize: 12.5, marginTop: 3 },
  tagRow: { flexDirection: 'row', flexWrap: 'wrap', marginTop: 6 },
  tag: { color: colors.accent, fontSize: 12, marginRight: 8 },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/DocumentScreen.tsx'
import React, { useCallback, useEffect, useState } from 'react';
import { Alert, FlatList, Image, Modal, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { useFocusEffect } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { DocRecord, FolderRecord, PageRecord } from '../types';
import { BusyOverlay, Button, IconButton } from '../components/ui';
import { PdfOptionsModal } from '../components/PdfOptionsModal';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';
import { draft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import * as pdf from '../services/pdfService';
import * as exporter from '../services/exportService';
import { renderPage } from '../services/filterService';
import { importFromGallery, scanWithCamera } from '../services/scannerService';

type Props = NativeStackScreenProps<RootParams, 'Document'>;

export default function DocumentScreen({ route, navigation }: Props): React.JSX.Element {
  const { docId } = route.params;
  const [doc, setDoc] = useState<DocRecord | null>(null);
  const [pages, setPages] = useState<PageRecord[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const [text, setText] = useState<string | null>(null);
  const [pdfOpen, setPdfOpen] = useState(false);
  const [pdfOpts, setPdfOpts] = useState<pdf.PdfExportOptions>(pdf.DEFAULT_PDF_OPTIONS);

  const load = useCallback(async () => {
    const d = await storage.getDocument(docId);
    if (!d) {
      navigation.goBack();
      return;
    }
    setDoc(d);
    setPages(await storage.listPages(docId));
  }, [docId, navigation]);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('Something went wrong', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const docMenu = useCallback(() => {
    if (!doc) return;
    actionSheet(doc.title, [
      {
        label: 'Rename',
        onPress: async () => {
          const t = await promptText('Rename document', doc.title);
          if (t?.trim()) {
            await storage.renameDocument(doc.id, t);
            load();
          }
        },
      },
      {
        label: 'Edit tags',
        onPress: async () => {
          const t = await promptText('Tags (comma separated)', doc.tags.join(', '), 'invoice, 2026');
          if (t !== null) {
            await storage.setDocumentTags(doc.id, t.split(','));
            load();
          }
        },
      },
      {
        label: 'Move to folder',
        onPress: async () => {
          const folders: FolderRecord[] = await storage.listFolders();
          actionSheet('Move to', [
            {
              label: 'Unfiled',
              onPress: async () => {
                await storage.moveDocument(doc.id, null);
                load();
              },
            },
            ...folders.map((f) => ({
              label: f.name,
              onPress: async () => {
                await storage.moveDocument(doc.id, f.id);
                load();
              },
            })),
          ]);
        },
      },
      {
        label: 'Delete document',
        danger: true,
        onPress: async () => {
          if (await confirmAsync('Delete document?', 'All pages will be erased from this device.', 'Delete', true)) {
            await storage.deleteDocument(doc.id);
            navigation.goBack();
          }
        },
      },
    ]);
  }, [doc, load, navigation]);

  useEffect(() => {
    navigation.setOptions({
      title: doc?.title ?? 'Document',
      headerRight: () => <IconButton icon="ellipsis-vertical" onPress={docMenu} />,
    });
  }, [navigation, doc, docMenu]);

  const openPdfOptions = async () => {
    if (!doc) return;
    const saved = await pdf.loadPdfDefaults();
    setPdfOpts({ ...saved, size: doc.pageSize });
    setPdfOpen(true);
  };

  const exportPdf = (mode: 'share' | 'save') => async (o: pdf.PdfExportOptions) => {
    setPdfOpen(false);
    await pdf.savePdfDefaults({ ...o, watermark: '' });
    if (doc && o.size !== doc.pageSize) await storage.setDocumentPageSize(docId, o.size);
    await run('Building PDF…', async () => {
      const uri = await pdf.exportDocumentPdf(docId, o);
      setBusy(null);
      if (mode === 'share') {
        await pdf.sharePdf(uri);
      } else {
        const dest = await pdf.saveToDevice(uri, doc?.title ?? 'Scan');
        if (dest) Alert.alert('Saved', 'The PDF was saved to the folder you chose.');
      }
      load();
    });
  };

  const longImage = () =>
    run('Stitching pages…', async () => {
      const uri = await exporter.exportLongImage(docId, (done, total) => setBusy(`Stitching page ${done}/${total}…`));
      setBusy(null);
      actionSheet('Long image ready', [
        { label: 'Share', onPress: () => void exporter.shareImage(uri) },
        {
          label: 'Save to device',
          onPress: async () => {
            const dest = await pdf.saveToDevice(uri, `${doc?.title ?? 'Scan'}-long`, 'image/jpeg');
            if (dest) Alert.alert('Saved', 'The image was saved to the folder you chose.');
          },
        },
      ]);
    });

  const showText = () =>
    run('Recognising text…', async () => {
      await ocr.ocrDocument(docId, (done, total) => setBusy(`Recognising text ${done}/${total}…`));
      setText(await ocr.getDocumentText(docId));
    });

  const addPages = (source: 'camera' | 'gallery') => async () => {
    const existing = draft.get();
    if (existing.pages.length && existing.targetDocId !== docId) {
      if (!(await confirmAsync('Replace unsaved draft?', 'You have unsaved scanned pages. Starting a new scan discards them.', 'Discard & continue', true))) return;
    }
    await run('Opening…', async () => {
      const res = source === 'camera' ? await scanWithCamera() : await importFromGallery();
      if (!res.uris.length) return;
      if (existing.targetDocId !== docId) {
        draft.clear();
        draft.setTarget(docId);
      }
      const failed = await draft.addImages(res.uris, { autoCrop: !res.alreadyCropped }, (done, total) =>
        setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
      );
      if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
      navigation.navigate('Draft');
    });
  };

  const rotatePage = (pg: PageRecord) =>
    run('Rotating…', async () => {
      const rotation = (pg.rotation + 90) % 360;
      const out = await renderPage({
        originalUri: pg.originalUri,
        corners: pg.corners,
        rotation,
        filter: pg.filter,
        brightness: pg.brightness,
        contrast: pg.contrast,
      });
      await storage.updatePageEdit(pg.id, {
        tempUri: out.uri,
        width: out.width,
        height: out.height,
        corners: pg.corners,
        rotation,
        filter: pg.filter,
        brightness: pg.brightness,
        contrast: pg.contrast,
      });
      await load();
    });

  const pageMenu = (pg: PageRecord) =>
    actionSheet(`Page ${pg.idx + 1}`, [
      { label: 'Crop, filters & rotate', onPress: () => navigation.navigate('PageEdit', { source: 'doc', pageId: pg.id }) },
      { label: 'Rotate 90°', onPress: () => rotatePage(pg) },
      { label: 'Add signature or stamp', onPress: () => navigation.navigate('Assets', { pageId: pg.id }) },
      { label: 'Redact or highlight', onPress: () => navigation.navigate('Redact', { pageId: pg.id }) },
      {
        label: 'Move earlier',
        onPress: async () => {
          await storage.movePage(pg.id, -1);
          load();
        },
      },
      {
        label: 'Move later',
        onPress: async () => {
          await storage.movePage(pg.id, 1);
          load();
        },
      },
      {
        label: 'Delete page',
        danger: true,
        onPress: async () => {
          if (pages.length === 1) {
            if (await confirmAsync('Delete document?', 'This is the only page, so the whole document will be deleted.', 'Delete', true)) {
              await storage.deleteDocument(docId);
              navigation.goBack();
            }
            return;
          }
          if (await confirmAsync('Delete page?', `Page ${pg.idx + 1} will be erased.`, 'Delete', true)) {
            await storage.deletePage(pg.id);
            load();
          }
        },
      },
    ]);

  return (
    <View style={styles.root}>
      <FlatList
        data={pages}
        keyExtractor={(p) => `${p.id}-${p.uri}`}
        numColumns={2}
        contentContainerStyle={{ padding: 12, paddingBottom: 30 }}
        ListHeaderComponent={
          doc ? (
            <View style={{ paddingHorizontal: 4, paddingBottom: 10 }}>
              <Text style={styles.meta}>
                {doc.pageCount} page{doc.pageCount === 1 ? '' : 's'}
                {doc.tags.length ? `  ·  ${doc.tags.map((t) => `#${t}`).join(' ')}` : ''}
              </Text>
              <ScrollView horizontal showsHorizontalScrollIndicator={false} style={{ marginVertical: 10 }}>
                <Button title="Export PDF" icon="document-outline" onPress={openPdfOptions} style={styles.tool} />
                <Button title="Long image" icon="images-outline" variant="secondary" onPress={longImage} style={styles.tool} />
                <Button
                  title="Add pages"
                  icon="add"
                  variant="secondary"
                  onPress={() =>
                    actionSheet('Add pages', [
                      { label: 'Scan with camera', onPress: addPages('camera') },
                      { label: 'Import from gallery', onPress: addPages('gallery') },
                    ])
                  }
                  style={styles.tool}
                />
                <Button title="Text (OCR)" icon="text" variant="secondary" onPress={showText} style={styles.tool} />
              </ScrollView>
              <Text style={[styles.meta, { marginTop: 10 }]}>Tap a page for crop, filters, signature, redaction and more.</Text>
            </View>
          ) : null
        }
        renderItem={({ item }) => (
          <Pressable style={styles.cell} onPress={() => pageMenu(item)}>
            <View style={styles.imgWrap}>
              <Image source={{ uri: item.uri }} style={styles.img} resizeMode="contain" />
              <View style={styles.badge}>
                <Text style={styles.badgeText}>{item.idx + 1}</Text>
              </View>
            </View>
          </Pressable>
        )}
      />

      <Modal visible={text !== null} animationType="slide" onRequestClose={() => setText(null)}>
        <View style={styles.textRoot}>
          <View style={styles.textHead}>
            <Text style={styles.textTitle}>Recognised text</Text>
            <IconButton icon="close" onPress={() => setText(null)} />
          </View>
          <ScrollView contentContainerStyle={{ padding: 16 }}>
            <Text selectable style={styles.textBody}>
              {text && text.replace(/--- Page \d+ ---\n?/g, '').trim() ? text : 'No text was found in this document.'}
            </Text>
          </ScrollView>
          <View style={styles.textBar}>
            <Button
              title="Copy"
              icon="copy-outline"
              variant="secondary"
              onPress={async () => {
                await ocr.copyText(text ?? '');
                Alert.alert('Copied', 'The text is on your clipboard.');
              }}
              style={{ flex: 1, marginRight: 8 }}
            />
            <Button
              title="Export .txt"
              icon="document-text-outline"
              onPress={() => run('Exporting…', async () => void (await ocr.exportTxt(doc?.title ?? 'Scan', text ?? '')))}
              style={{ flex: 1 }}
            />
          </View>
        </View>
      </Modal>
      <PdfOptionsModal
        visible={pdfOpen}
        initial={pdfOpts}
        onClose={() => setPdfOpen(false)}
        onShare={exportPdf('share')}
        onSave={exportPdf('save')}
      />
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  meta: { color: colors.muted, fontSize: 13 },
  tool: { marginRight: 8, paddingVertical: 10, paddingHorizontal: 14 },
  cell: { flex: 1 / 2, padding: 4 },
  imgWrap: { backgroundColor: colors.surface, borderRadius: radius.sm, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  img: { width: '100%', height: 240 },
  badge: {
    position: 'absolute',
    top: 8,
    left: 8,
    backgroundColor: 'rgba(0,0,0,0.65)',
    minWidth: 24,
    height: 24,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 6,
  },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '800' },
  textRoot: { flex: 1, backgroundColor: colors.bg },
  textHead: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 16, paddingTop: 40, paddingBottom: 8 },
  textTitle: { color: colors.text, fontSize: 20, fontWeight: '800' },
  textBody: { color: colors.text, fontSize: 15, lineHeight: 22 },
  textBar: { flexDirection: 'row', padding: 12, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/PageEditScreen.tsx'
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
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/SettingsScreen.tsx'
import React, { useCallback, useState } from 'react';
import { Alert, ScrollView, StyleSheet, Switch, Text, View } from 'react-native';
import * as FileSystem from 'expo-file-system';
import { useFocusEffect } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { HistoryRecord, PageSize } from '../types';
import { BusyOverlay, Button, Chip, ScreenHeader, formatDate } from '../components/ui';
import * as storage from '../services/storageService';
import { setQuality } from '../services/pixelEngine';
import { actionSheet, confirmAsync } from '../components/Dialogs';
import { requestNewPin, requestUnlock } from '../components/LockHost';
import * as lock from '../services/lockService';
import * as backup from '../services/backupService';
import * as pdf from '../services/pdfService';

const fmtBytes = (n: number): string =>
  n > 1_000_000 ? `${(n / 1_000_000).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1000))} KB`;

export default function SettingsScreen(): React.JSX.Element {
  const [pageSize, setPageSize] = useState<PageSize>('a4');
  const [autoOcr, setAutoOcr] = useState(true);
  const [quality, setQualityState] = useState('high');
  const [usage, setUsage] = useState<number | null>(null);
  const [history, setHistory] = useState<HistoryRecord[]>([]);
  const [appLock, setAppLock] = useState(false);
  const [bioOn, setBioOn] = useState(false);
  const [bioAvail, setBioAvail] = useState(false);
  const [pinSet, setPinSet] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    setPageSize((await storage.getSetting('pageSize', 'a4')) as PageSize);
    setAutoOcr((await storage.getSetting('autoOcr', '1')) === '1');
    setQualityState(await storage.getSetting('quality', 'high'));
    setHistory(await storage.listHistory(25));
    setUsage(await storage.getStorageUsage());
    setAppLock(await lock.isAppLockEnabled());
    setBioOn(await lock.isBiometricEnabled());
    setBioAvail(await lock.biometricAvailable());
    setPinSet(await lock.hasPin());
  }, []);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const choosePageSize = async (s: PageSize) => {
    setPageSize(s);
    await storage.setSetting('pageSize', s);
  };
  const toggleOcr = async (v: boolean) => {
    setAutoOcr(v);
    await storage.setSetting('autoOcr', v ? '1' : '0');
  };
  const chooseQuality = async (q: string) => {
    setQualityState(q);
    setQuality(q);
    await storage.setSetting('quality', q);
  };
  const clearCache = async () => {
    await FileSystem.deleteAsync(`${FileSystem.cacheDirectory}openscan-tmp/`, { idempotent: true });
    await FileSystem.deleteAsync(`${FileSystem.cacheDirectory}openscan-exports/`, { idempotent: true });
    Alert.alert('Cache cleared', 'Temporary files were removed. Your documents are untouched.');
  };
  const ensurePin = async (): Promise<boolean> => {
    if (await lock.hasPin()) return true;
    const pin = await requestNewPin('Create a PIN', '4 digits. Used when fingerprint / face is unavailable');
    if (!pin) return false;
    await lock.setPin(pin);
    return true;
  };

  const toggleAppLock = async (on: boolean) => {
    if (on) {
      if (!(await ensurePin())) return;
      await lock.setAppLockEnabled(true);
    } else {
      if (!(await requestUnlock('Turn off app lock'))) return;
      await lock.setAppLockEnabled(false);
    }
    load();
  };

  const toggleBio = async (on: boolean) => {
    if (on) {
      if (!(await ensurePin())) return;
      await lock.setBiometricEnabled(true);
      if (!(await lock.tryBiometric('Confirm fingerprint / face unlock'))) {
        await lock.setBiometricEnabled(false);
        Alert.alert('Not enabled', 'Biometric confirmation failed or was cancelled.');
      }
    } else {
      await lock.setBiometricEnabled(false);
    }
    load();
  };

  const changePin = async () => {
    if (!(await requestUnlock('Enter current PIN'))) return;
    const pin = await requestNewPin('Choose a new PIN');
    if (!pin) return;
    await lock.setPin(pin);
    Alert.alert('PIN changed', 'Your new PIN is active.');
    load();
  };

  const makeBackup = async () => {
    // A backup contains private folders too, so make the user unlock any that are still locked.
    const lockedIds = await storage.lockedFolderIds();
    const open = lock.getUnlockedFolders();
    if (lockedIds.some((id) => !open.includes(id))) {
      if (!(await requestUnlock('Backup includes private folders'))) return;
    }
    setBusy('Preparing backup…');
    try {
      const uri = await backup.createBackup((done, total) => setBusy(`Adding files ${done}/${total}…`));
      setBusy(null);
      actionSheet('Backup ready', [
        { label: 'Share…', onPress: () => void backup.shareFile(uri, 'application/zip') },
        {
          label: 'Save to a folder on this device',
          onPress: async () => {
            const dest = await pdf.saveToDevice(uri, uri.split('/').pop()?.replace(/\.zip$/i, '') ?? 'OpenScan-Backup', 'application/zip');
            if (dest) Alert.alert('Saved', 'The backup was saved to the folder you chose.');
          },
        },
      ]);
    } catch (e) {
      Alert.alert('Backup failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const restoreBackup = async () => {
    try {
      const uri = await backup.pickBackupFile();
      if (!uri) return;
      if (!(await confirmAsync('Restore backup?', 'Documents from the backup are added to this device. Ones you already have (same name and date) are skipped.', 'Restore'))) return;
      setBusy('Restoring…');
      const res = await backup.restoreBackup(uri, (done, total) => setBusy(`Restoring document ${done}/${total}…`));
      Alert.alert('Restore complete', `${res.restored} document(s) restored, ${res.skipped} already present.`);
      load();
    } catch (e) {
      Alert.alert('Restore failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const wipeHistory = async () => {
    if (await confirmAsync('Clear scan history?', 'Documents are not affected.', 'Clear', true)) {
      await storage.clearHistory();
      load();
    }
  };

  return (
    <View style={styles.root}>
      <ScreenHeader title="Settings" subtitle="Everything is stored on this device" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 60 }}>
        <Text style={styles.section}>NEW DOCUMENT DEFAULTS</Text>
        <View style={styles.box}>
          <Text style={styles.label}>PDF page size</Text>
          <View style={styles.row}>
            {(['a4', 'letter', 'auto'] as PageSize[]).map((s) => (
              <Chip key={s} label={s === 'auto' ? 'Auto' : s.toUpperCase()} active={pageSize === s} onPress={() => choosePageSize(s)} />
            ))}
          </View>
          <Text style={[styles.label, { marginTop: 16 }]}>Scan processing quality</Text>
          <View style={styles.row}>
            {['low', 'medium', 'high'].map((q) => (
              <Chip key={q} label={q[0].toUpperCase() + q.slice(1)} active={quality === q} onPress={() => chooseQuality(q)} />
            ))}
          </View>
          <Text style={styles.hint}>Higher quality keeps more detail but takes longer and uses more memory.</Text>
          <View style={[styles.row, { justifyContent: 'space-between', marginTop: 16 }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Run OCR when saving</Text>
              <Text style={styles.hint}>Makes scans searchable right away</Text>
            </View>
            <Switch value={autoOcr} onValueChange={toggleOcr} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
        </View>

        <Text style={styles.section}>PRIVACY LOCK</Text>
        <View style={styles.box}>
          <View style={[styles.row, { justifyContent: 'space-between' }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Lock the whole app</Text>
              <Text style={styles.hint}>Ask for fingerprint / face or PIN when opening and after 1 minute away</Text>
            </View>
            <Switch value={appLock} onValueChange={toggleAppLock} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
          <View style={[styles.row, { justifyContent: 'space-between', marginTop: 16 }]}>
            <View style={{ flex: 1, paddingRight: 12 }}>
              <Text style={styles.label}>Fingerprint / face unlock</Text>
              <Text style={styles.hint}>{bioAvail ? 'PIN is always the fallback' : 'No biometrics enrolled on this device'}</Text>
            </View>
            <Switch value={bioOn} disabled={!bioAvail} onValueChange={toggleBio} trackColor={{ true: colors.primary, false: colors.border }} />
          </View>
          <Text style={[styles.hint, { marginTop: 14 }]}>Lock a single folder: press and hold it on the Docs screen.</Text>
          {pinSet ? <Button title="Change PIN" variant="secondary" onPress={changePin} style={{ marginTop: 12 }} /> : null}
        </View>

        <Text style={styles.section}>VAULT BACKUP</Text>
        <View style={styles.box}>
          <Text style={styles.hint}>Save every document, tag, signature and the text index into one .zip file. No cloud involved. The archive is not encrypted, so store it somewhere private.</Text>
          <Button title="Back up vault (.zip)" icon="archive" onPress={makeBackup} style={{ marginTop: 12 }} />
          <Button title="Restore from backup" icon="download" variant="secondary" onPress={restoreBackup} style={{ marginTop: 10 }} />
        </View>

        <Text style={styles.section}>STORAGE</Text>
        <View style={styles.box}>
          <Text style={styles.label}>Documents use {usage === null ? '…' : fmtBytes(usage)}</Text>
          <Button title="Clear temporary files" variant="secondary" onPress={clearCache} style={{ marginTop: 12 }} />
        </View>

        <Text style={styles.section}>SCAN HISTORY</Text>
        <View style={styles.box}>
          {history.length === 0 ? <Text style={styles.hint}>Nothing yet.</Text> : null}
          {history.map((h) => (
            <View key={h.id} style={styles.histRow}>
              <Text style={styles.histTitle} numberOfLines={1}>
                {h.action.toUpperCase()} · {h.docTitle}
              </Text>
              <Text style={styles.hint}>
                {h.detail ? `${h.detail} · ` : ''}
                {formatDate(h.at)}
              </Text>
            </View>
          ))}
          {history.length ? <Button title="Clear history" variant="ghost" onPress={wipeHistory} /> : null}
        </View>

        <Text style={styles.section}>ABOUT</Text>
        <View style={styles.box}>
          <Text style={styles.label}>OpenScan Pro 1.0.0</Text>
          <Text style={styles.hint}>
            Open source. No ads, no watermarks, no accounts, no cloud. Scanning, OCR, PDF building and signatures all run offline on your phone.
          </Text>
        </View>
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1, marginTop: 14, marginBottom: 10 },
  box: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 16 },
  label: { color: colors.text, fontSize: 15, fontWeight: '600', marginBottom: 8 },
  hint: { color: colors.muted, fontSize: 12.5, lineHeight: 18 },
  row: { flexDirection: 'row', alignItems: 'center', flexWrap: 'wrap' },
  histRow: { paddingVertical: 8, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: colors.border },
  histTitle: { color: colors.text, fontSize: 13, fontWeight: '600', marginBottom: 2 },
});
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/backupService.ts'
/**
 * Offline vault backup / restore as a single .zip (images + SQLite metadata, tags, OCR text, signatures).
 * No cloud, no account. NOTE: the archive is not encrypted; keep it somewhere private.
 */
import JSZip from 'jszip';
import * as DocumentPicker from 'expo-document-picker';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import * as storage from './storageService';
import type { VaultDump } from './storageService';
import { base64ToFile, ensureDir, fileToBase64 } from './pixelEngine';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;
/** The archive is assembled in memory, so very large vaults must be exported another way. */
const MAX_VAULT_BYTES = 300 * 1024 * 1024;
const FORMAT = 'openscan-backup';

const stamp = (): string => {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}`;
};

export async function createBackup(onProgress?: (done: number, total: number) => void): Promise<string> {
  const usage = await storage.getStorageUsage();
  if (usage > MAX_VAULT_BYTES) {
    throw new Error(
      `Your vault is ${(usage / 1048576).toFixed(0)} MB. In-app ZIP backup supports up to ${MAX_VAULT_BYTES / 1048576} MB because the archive is built in memory. Export large documents as PDF instead.`,
    );
  }
  const { dump, files } = await storage.vaultDump();
  const zip = new JSZip();
  zip.file(
    'manifest.json',
    JSON.stringify({
      format: FORMAT,
      version: 1,
      createdAt: Date.now(),
      documents: dump.documents.length,
      files: files.length,
    }),
  );
  zip.file('vault.json', JSON.stringify(dump));
  let done = 0;
  onProgress?.(0, files.length);
  for (const f of files) {
    zip.file(f.zipPath, await fileToBase64(f.uri), { base64: true });
    onProgress?.(++done, files.length);
  }
  // Page images are already JPEG, so storing them uncompressed is faster and no larger.
  const b64 = await zip.generateAsync({ type: 'base64', compression: 'STORE' });
  await ensureDir(EXPORT_DIR);
  const uri = await base64ToFile(b64, `${EXPORT_DIR}OpenScan-Backup-${stamp()}.zip`);
  await storage.logHistory(null, 'Vault', 'backup', `${dump.documents.length} document(s), ${files.length} file(s)`);
  return uri;
}

export async function pickBackupFile(): Promise<string | null> {
  const res = await DocumentPicker.getDocumentAsync({
    type: ['application/zip', 'application/x-zip-compressed', 'application/octet-stream'],
    copyToCacheDirectory: true,
  });
  return res.canceled ? null : res.assets[0].uri;
}

export async function restoreBackup(
  zipUri: string,
  onProgress?: (done: number, total: number) => void,
): Promise<{ restored: number; skipped: number }> {
  const zip = await JSZip.loadAsync(await fileToBase64(zipUri), { base64: true });
  const manifestFile = zip.file('manifest.json');
  const vaultFile = zip.file('vault.json');
  if (!manifestFile || !vaultFile) throw new Error('This file is not an OpenScan Pro backup.');
  const manifest = JSON.parse(await manifestFile.async('string')) as { format?: string; version?: number };
  if (manifest.format !== FORMAT) throw new Error('This file is not an OpenScan Pro backup.');
  if ((manifest.version ?? 1) > 1) throw new Error('This backup was made by a newer version of OpenScan Pro.');
  const dump = JSON.parse(await vaultFile.async('string')) as VaultDump;
  return storage.vaultRestore(
    dump,
    async (zipPath) => {
      const f = zip.file(zipPath);
      return f ? f.async('base64') : null;
    },
    onProgress,
  );
}

export async function shareFile(uri: string, mimeType: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType, dialogTitle: 'Share' });
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/exportService.ts'
/**
 * Export helpers beyond PDF: one long stitched image of a whole document.
 */
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import * as storage from './storageService';
import { drawImage, loadRaster, newRaster, saveRaster } from './pixelEngine';
import { safeName } from './pdfService';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;
/** Pixel budget for the stitched image: keeps JPEG encoding inside typical phone memory. */
const MAX_PIXELS = 12_000_000;
const MAX_WIDTH = 1600;

/**
 * Stitches every page of a document top-to-bottom into one tall JPEG.
 * The width shrinks automatically for very long documents so the result always fits in memory.
 */
export async function exportLongImage(
  docId: number,
  onProgress?: (done: number, total: number) => void,
): Promise<string> {
  const doc = await storage.getDocument(docId);
  const pages = await storage.listPages(docId);
  if (!doc || !pages.length) throw new Error('There are no pages to stitch.');

  const aspect = (p: { width: number; height: number }) => (p.width > 0 && p.height > 0 ? p.height / p.width : 1.414);
  const heightFor = (w: number) => pages.reduce((sum, p) => sum + Math.round(w * aspect(p)), 0);

  let width = Math.min(MAX_WIDTH, Math.max(...pages.map((p) => p.width || MAX_WIDTH)));
  let height = heightFor(width);
  if (width * height > MAX_PIXELS) {
    width = Math.max(400, Math.floor(width * Math.sqrt(MAX_PIXELS / (width * height))));
    height = heightFor(width);
  }

  const canvas = newRaster(width, height, [255, 255, 255, 255]);
  let y = 0;
  onProgress?.(0, pages.length);
  for (let i = 0; i < pages.length; i++) {
    const h = Math.round(width * aspect(pages[i]));
    const src = await loadRaster(pages[i].uri, Math.max(width, h));
    drawImage(canvas, src, 0, y, width, h);
    y += h;
    onProgress?.(i + 1, pages.length);
  }
  const uri = await saveRaster(canvas, `${safeName(doc.title)}-long`, 90, EXPORT_DIR);
  await storage.logHistory(docId, doc.title, 'export-image', `${pages.length} page(s) stitched, ${width}x${height}px`);
  return uri;
}

export async function shareImage(uri: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType: 'image/jpeg', dialogTitle: 'Share long image' });
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/filterService.ts'
/**
 * Filters + page rendering.
 * A page is stored non-destructively as: original image + corners + rotation + filter + sliders.
 * `renderPage` turns that spec into the final JPEG used for thumbnails, OCR and PDF export.
 */
import * as ImageManipulator from 'expo-image-manipulator';
import type { Corners, FilterPreset } from '../types';
import {
  applyFilter,
  isFullFrame,
  jpegQuality,
  loadRaster,
  processingEdge,
  rotateRaster,
  saveRaster,
  warpToRect,
  type Raster,
} from './pixelEngine';

export const FILTER_PRESETS: { key: FilterPreset; label: string; hint: string }[] = [
  { key: 'original', label: 'Original', hint: 'No processing' },
  { key: 'magic', label: 'Magic Color', hint: 'Removes shadows, boosts colour' },
  { key: 'bw', label: 'Crisp B&W', hint: 'High-contrast text' },
  { key: 'gray', label: 'Grayscale', hint: 'Neutral grey' },
  { key: 'lighten', label: 'Lighten', hint: 'Brightens faded pages' },
  { key: 'whiteboard', label: 'Whiteboard / PPT', hint: 'Kills glare, vivid marker colours' },
];

export interface RenderSpec {
  originalUri: string;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

export const normalizeRotation = (deg: number): number => ((Math.round(deg / 90) * 90) % 360 + 360) % 360;

/** Crop + rotate to a raster (the expensive, cacheable part of a preview). */
export async function renderBaseRaster(
  originalUri: string,
  corners: Corners | null,
  rotation: number,
  edge: number,
): Promise<Raster> {
  const cropping = !!corners && !isFullFrame(corners);
  const src = await loadRaster(originalUri, cropping ? edge * 2 : edge);
  const cropped = cropping && corners ? warpToRect(src, corners, edge) : src;
  return rotateRaster(cropped, rotation);
}

export const adjustRaster = (base: Raster, filter: FilterPreset, brightness: number, contrast: number): Raster =>
  applyFilter(base, filter, brightness, contrast);

/** Full-quality render to a JPEG file in the cache directory. */
export async function renderPage(
  spec: RenderSpec,
  edge: number = processingEdge(),
): Promise<{ uri: string; width: number; height: number }> {
  const rotation = normalizeRotation(spec.rotation);
  const identity = spec.filter === 'original' && !spec.brightness && !spec.contrast;
  if (identity && isFullFrame(spec.corners)) {
    // Fast native path: no pixel work needed.
    const actions: ImageManipulator.Action[] = rotation ? [{ rotate: rotation }] : [];
    const res = await ImageManipulator.manipulateAsync(spec.originalUri, actions, {
      compress: jpegQuality() / 100,
      format: ImageManipulator.SaveFormat.JPEG,
    });
    return { uri: res.uri, width: res.width, height: res.height };
  }
  const base = await renderBaseRaster(spec.originalUri, spec.corners, rotation, edge);
  const out = adjustRaster(base, spec.filter, spec.brightness, spec.contrast);
  const uri = await saveRaster(out, 'page');
  return { uri, width: out.width, height: out.height };
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/lockService.ts'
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
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/ocrService.ts'
/**
 * Offline OCR (Google ML Kit text recognition, bundled model - no network).
 * Recognised text is stored per page and indexed in SQLite for cross-document search.
 */
import TextRecognition from '@react-native-ml-kit/text-recognition';
import * as Clipboard from 'expo-clipboard';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import type { SearchHit } from '../types';
import * as storage from './storageService';
import { getUnlockedFolders } from './lockService';
import { ensureDir } from './pixelEngine';

const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;

export interface OcrBox {
  text: string;
  frame: { left: number; top: number; width: number; height: number };
}

export async function recognizeImage(uri: string): Promise<{ text: string; boxes: OcrBox[] }> {
  const res = await TextRecognition.recognize(uri);
  const boxes: OcrBox[] = [];
  for (const block of res.blocks ?? []) {
    for (const line of block.lines ?? []) {
      if (line.frame) boxes.push({ text: line.text, frame: line.frame as OcrBox['frame'] });
    }
  }
  return { text: res.text ?? '', boxes };
}

export async function ocrPage(pageId: number): Promise<string> {
  const page = await storage.getPage(pageId);
  if (!page) return '';
  const { text } = await recognizeImage(page.uri);
  await storage.setPageOcr(pageId, text);
  return text;
}

/** OCRs every page of a document that has not been recognised yet (or all pages when `force`). */
export async function ocrDocument(
  docId: number,
  onProgress?: (done: number, total: number) => void,
  force = false,
): Promise<number> {
  const pages = force
    ? (await storage.listPages(docId)).map((p) => ({ id: p.id, docId: p.docId, uri: p.uri }))
    : await storage.pagesNeedingOcr(docId);
  let done = 0;
  onProgress?.(0, pages.length);
  for (const p of pages) {
    try {
      const { text } = await recognizeImage(p.uri);
      await storage.setPageOcr(p.id, text);
    } catch {
      /* skip unreadable page, keep going */
    }
    done++;
    onProgress?.(done, pages.length);
  }
  if (pages.length) {
    const doc = await storage.getDocument(docId);
    await storage.logHistory(docId, doc?.title ?? 'Document', 'ocr', `${pages.length} page(s) recognised`);
  }
  return pages.length;
}

/** Builds the search index for every document that is missing OCR text. */
export async function ocrAllDocuments(onProgress?: (done: number, total: number) => void): Promise<number> {
  const pages = await storage.pagesNeedingOcr();
  let done = 0;
  onProgress?.(0, pages.length);
  for (const p of pages) {
    try {
      const { text } = await recognizeImage(p.uri);
      await storage.setPageOcr(p.id, text);
    } catch {
      /* ignore */
    }
    done++;
    onProgress?.(done, pages.length);
  }
  return pages.length;
}

export function searchAllDocuments(query: string): Promise<SearchHit[]> {
  return storage.searchOcr(query, getUnlockedFolders());
}

export async function copyText(text: string): Promise<void> {
  await Clipboard.setStringAsync(text);
}

export async function getDocumentText(docId: number): Promise<string> {
  return storage.getDocumentText(docId);
}

/** Writes a .txt file and opens the share sheet. Returns the file uri. */
export async function exportTxt(title: string, text: string): Promise<string> {
  await ensureDir(EXPORT_DIR);
  const safe = title.replace(/[\\/:*?"<>|#&'()]+/g, '').trim() || 'Scan';
  const uri = `${EXPORT_DIR}${safe}.txt`;
  await FileSystem.writeAsStringAsync(uri, text, { encoding: FileSystem.EncodingType.UTF8 });
  if (await Sharing.isAvailableAsync()) {
    await Sharing.shareAsync(uri, { mimeType: 'text/plain', dialogTitle: 'Export text' });
  }
  return uri;
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/pdfService.ts'
/**
 * PDF generation and manipulation with pdf-lib. Pure JS, offline, and the output carries
 * no watermark, no branding and no hidden pages.
 */
import { PDFDocument, StandardFonts, degrees, rgb } from 'pdf-lib';
import * as ImageManipulator from 'expo-image-manipulator';
import * as FileSystem from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import type { PageSize } from '../types';
import * as storage from './storageService';
import { ensureDir, fileToBase64, base64ToFile } from './pixelEngine';

const A4: [number, number] = [595.28, 841.89];
const LETTER: [number, number] = [612, 792];
const EXPORT_DIR = `${FileSystem.cacheDirectory}openscan-exports/`;

export interface PdfPageInput {
  uri: string;
  width: number;
  height: number;
}

export type PdfQuality = 'hd' | 'balanced' | 'small';
export type PdfOrientation = 'auto' | 'portrait' | 'landscape';

export interface PdfExportOptions {
  size: PageSize;
  /** Ignored for size = auto (pages follow each image). */
  orientation: PdfOrientation;
  quality: PdfQuality;
  /** Adds a "Page X of Y" footer to every page. */
  pageNumbers: boolean;
  /** Diagonal text watermark; empty string = none. */
  watermark: string;
}

export const DEFAULT_PDF_OPTIONS: PdfExportOptions = {
  size: 'a4',
  orientation: 'auto',
  quality: 'balanced',
  pageNumbers: false,
  watermark: '',
};

/** Longest-edge cap and JPEG quality per preset. HD embeds the stored page untouched. */
const QUALITY_PRESETS: Record<PdfQuality, { edge: number; q: number } | null> = {
  hd: null,
  balanced: { edge: 1700, q: 0.75 },
  small: { edge: 1200, q: 0.55 },
};

export const QUALITY_LABELS: Record<PdfQuality, string> = {
  hd: 'HD',
  balanced: 'Balanced',
  small: 'Small (email)',
};

export async function loadPdfDefaults(): Promise<PdfExportOptions> {
  try {
    const raw = await storage.getSetting('pdfOptions', '');
    return raw ? { ...DEFAULT_PDF_OPTIONS, ...(JSON.parse(raw) as Partial<PdfExportOptions>) } : { ...DEFAULT_PDF_OPTIONS };
  } catch {
    return { ...DEFAULT_PDF_OPTIONS };
  }
}

export async function savePdfDefaults(o: PdfExportOptions): Promise<void> {
  await storage.setSetting('pdfOptions', JSON.stringify(o));
}

export function safeName(name: string, fallback = 'Scan'): string {
  return name.replace(/[\\/:*?"<>|#&'()]+/g, '').trim() || fallback;
}

async function writePdf(pdf: PDFDocument, name: string): Promise<string> {
  await ensureDir(EXPORT_DIR);
  const b64 = await pdf.saveAsBase64();
  return base64ToFile(b64, `${EXPORT_DIR}${safeName(name)}.pdf`);
}

/** Downscales / recompresses a page for the Balanced and Small presets (native, fast). */
async function prepareImage(p: PdfPageInput, quality: PdfQuality): Promise<string> {
  const preset = QUALITY_PRESETS[quality];
  if (!preset) return fileToBase64(p.uri);
  const longest = Math.max(p.width, p.height);
  const actions: ImageManipulator.Action[] =
    longest > preset.edge ? [{ resize: p.width >= p.height ? { width: preset.edge } : { height: preset.edge } }] : [];
  const res = await ImageManipulator.manipulateAsync(p.uri, actions, {
    compress: preset.q,
    format: ImageManipulator.SaveFormat.JPEG,
  });
  return fileToBase64(res.uri);
}

/** Standard PDF fonts only cover Latin-1, so anything else is dropped from the watermark. */
const latinOnly = (t: string): string => t.replace(/[^\x20-\x7E\u00A0-\u00FF]/g, '').trim().slice(0, 40);

/**
 * Builds a multi-page PDF: A4 / Letter / Auto, portrait / landscape, quality preset,
 * optional "Page X of Y" footers and a diagonal text watermark. Adds nothing else.
 */
export async function buildPdf(
  pages: PdfPageInput[],
  title: string,
  options: Partial<PdfExportOptions> = {},
): Promise<string> {
  if (!pages.length) throw new Error('There are no pages to export.');
  const opts: PdfExportOptions = { ...DEFAULT_PDF_OPTIONS, ...options };
  const watermark = latinOnly(opts.watermark);
  if (opts.watermark.trim() && !watermark) throw new Error('The watermark may only contain Latin letters, digits and punctuation.');

  const pdf = await PDFDocument.create();
  pdf.setTitle(title);
  pdf.setProducer('OpenScan Pro');
  pdf.setCreator('OpenScan Pro');
  const font = await pdf.embedFont(StandardFonts.Helvetica);
  const footerBand = opts.pageNumbers ? 22 : 0;

  for (let i = 0; i < pages.length; i++) {
    const p = pages[i];
    const b64 = await prepareImage(p, opts.quality);
    let img;
    try {
      img = await pdf.embedJpg(b64);
    } catch {
      img = await pdf.embedPng(b64);
    }
    const iw = img.width;
    const ih = img.height;
    let pw: number;
    let ph: number;
    if (opts.size === 'auto') {
      pw = A4[0];
      ph = (A4[0] * ih) / iw + footerBand;
    } else {
      const base = opts.size === 'a4' ? A4 : LETTER;
      const landscape = opts.orientation === 'auto' ? iw > ih : opts.orientation === 'landscape';
      pw = landscape ? base[1] : base[0];
      ph = landscape ? base[0] : base[1];
    }
    const margin = opts.size === 'auto' ? 0 : 12;
    const availH = ph - margin * 2 - footerBand;
    const s = Math.min((pw - margin * 2) / iw, availH / ih);
    const dw = iw * s;
    const dh = ih * s;
    const page = pdf.addPage([pw, ph]);
    page.drawImage(img, { x: (pw - dw) / 2, y: footerBand + margin + (availH - dh) / 2, width: dw, height: dh });

    if (watermark) {
      const unit = font.widthOfTextAtSize(watermark, 1) || 1;
      const size = Math.min(110, Math.max(14, (0.62 * Math.hypot(pw, ph)) / unit));
      const tw = unit * size;
      const theta = Math.atan2(ph, pw); // follows the page diagonal
      const half = size * 0.35;
      page.drawText(watermark, {
        x: pw / 2 - (tw / 2) * Math.cos(theta) + half * Math.sin(theta),
        y: ph / 2 - (tw / 2) * Math.sin(theta) - half * Math.cos(theta),
        size,
        font,
        color: rgb(0.45, 0.45, 0.45),
        opacity: 0.28,
        rotate: degrees((theta * 180) / Math.PI),
      });
    }
    if (opts.pageNumbers) {
      const label = `Page ${i + 1} of ${pages.length}`;
      const lw = font.widthOfTextAtSize(label, 9);
      page.drawText(label, { x: (pw - lw) / 2, y: 8, size: 9, font, color: rgb(0.35, 0.35, 0.35) });
    }
  }
  return writePdf(pdf, title);
}

export async function exportDocumentPdf(docId: number, options: Partial<PdfExportOptions> = {}): Promise<string> {
  const doc = await storage.getDocument(docId);
  if (!doc) throw new Error('Document not found');
  const pages = await storage.listPages(docId);
  const opts: PdfExportOptions = { ...DEFAULT_PDF_OPTIONS, size: doc.pageSize, ...options };
  const uri = await buildPdf(
    pages.map((p) => ({ uri: p.uri, width: p.width, height: p.height })),
    doc.title,
    opts,
  );
  const extras = [opts.pageNumbers ? 'page numbers' : '', opts.watermark.trim() ? 'watermark' : ''].filter(Boolean).join(', ');
  await storage.logHistory(
    docId,
    doc.title,
    'export-pdf',
    `${pages.length} page(s), ${opts.size.toUpperCase()}, ${QUALITY_LABELS[opts.quality]}${extras ? ', ' + extras : ''}`,
  );
  return uri;
}

export async function sharePdf(uri: string): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is not available on this device.');
  await Sharing.shareAsync(uri, { mimeType: 'application/pdf', UTI: 'com.adobe.pdf', dialogTitle: 'Share PDF' });
}

/** Saves a file into a folder the user picks (Android Storage Access Framework). Returns the saved uri or null. */
export async function saveToDevice(uri: string, name: string, mime = 'application/pdf'): Promise<string | null> {
  const saf = FileSystem.StorageAccessFramework;
  const perm = await saf.requestDirectoryPermissionsAsync();
  if (!perm.granted) return null;
  const dest = await saf.createFileAsync(perm.directoryUri, safeName(name).replace(/\.pdf$/i, ''), mime);
  await saf.writeAsStringAsync(dest, await fileToBase64(uri), { encoding: FileSystem.EncodingType.Base64 });
  return dest;
}

/* ------------------------------------------------------- merge / split / edit */

async function loadPdf(uri: string): Promise<PDFDocument> {
  return PDFDocument.load(await fileToBase64(uri), { updateMetadata: false });
}

export async function pdfPageCount(uri: string): Promise<number> {
  return (await loadPdf(uri)).getPageCount();
}

/** Parses "1-3, 5" into zero-based groups [[0,1,2],[4]]. */
export function parseRanges(spec: string, total: number): number[][] {
  const groups: number[][] = [];
  for (const raw of spec.split(',')) {
    const part = raw.trim();
    if (!part) continue;
    const m = /^(\d+)(?:\s*-\s*(\d+))?$/.exec(part);
    if (!m) throw new Error(`"${part}" is not a valid page or range.`);
    const a = parseInt(m[1], 10);
    const b = m[2] ? parseInt(m[2], 10) : a;
    if (a < 1 || b < a || b > total) throw new Error(`"${part}" is outside 1-${total}.`);
    const g: number[] = [];
    for (let i = a; i <= b; i++) g.push(i - 1);
    groups.push(g);
  }
  if (!groups.length) throw new Error('Enter at least one page.');
  return groups;
}

async function extract(src: PDFDocument, indices: number[], name: string): Promise<string> {
  const out = await PDFDocument.create();
  out.setProducer('OpenScan Pro');
  const copied = await out.copyPages(src, indices);
  copied.forEach((p) => out.addPage(p));
  return writePdf(out, name);
}

export async function mergePdfs(uris: string[], name = 'Merged'): Promise<string> {
  if (uris.length < 2) throw new Error('Pick at least two PDFs to merge.');
  const out = await PDFDocument.create();
  out.setProducer('OpenScan Pro');
  for (const uri of uris) {
    const src = await loadPdf(uri);
    const pages = await out.copyPages(src, src.getPageIndices());
    pages.forEach((p) => out.addPage(p));
  }
  return writePdf(out, name);
}

/** Splits into one file per comma-separated range. Empty spec = one file per page. */
export async function splitPdf(uri: string, spec: string, baseName = 'Split'): Promise<string[]> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const groups = spec.trim()
    ? parseRanges(spec, total)
    : src.getPageIndices().map((i) => [i]);
  const outs: string[] = [];
  for (let i = 0; i < groups.length; i++) {
    const g = groups[i];
    const label = g.length === 1 ? `p${g[0] + 1}` : `p${g[0] + 1}-${g[g.length - 1] + 1}`;
    outs.push(await extract(src, g, `${baseName}-${label}`));
  }
  return outs;
}

export async function deletePdfPages(uri: string, spec: string, baseName = 'Edited'): Promise<string> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const remove = new Set(parseRanges(spec, total).flat());
  const keep = src.getPageIndices().filter((i) => !remove.has(i));
  if (!keep.length) throw new Error('You cannot delete every page.');
  return extract(src, keep, baseName);
}

/** New order given as page numbers, e.g. "3,1,2". Pages you leave out are appended in original order. */
export async function reorderPdf(uri: string, spec: string, baseName = 'Reordered'): Promise<string> {
  const src = await loadPdf(uri);
  const total = src.getPageCount();
  const given = parseRanges(spec, total).flat();
  const seen = new Set<number>();
  const order: number[] = [];
  for (const i of given) {
    if (!seen.has(i)) {
      seen.add(i);
      order.push(i);
    }
  }
  for (const i of src.getPageIndices()) if (!seen.has(i)) order.push(i);
  return extract(src, order, baseName);
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/pixelEngine.ts'
/**
 * Pure-JS raster engine used by every service.
 *
 * expo-image-manipulator can crop / resize / rotate but cannot do perspective warps,
 * adaptive filters or compositing, so those are implemented here on top of jpeg-js.
 * Everything runs on-device with zero native dependencies and zero network access.
 */
import { Image } from 'react-native';
import * as FileSystem from 'expo-file-system';
import * as ImageManipulator from 'expo-image-manipulator';
import { encode as jpegEncode, decode as jpegDecode } from 'jpeg-js';
import { fromByteArray, toByteArray } from 'base64-js';
import type { Corners, EraseStroke, FilterPreset, Point } from '../types';

export interface Raster {
  width: number;
  height: number;
  /** RGBA, 4 bytes per pixel. */
  data: Uint8Array;
}

/* ------------------------------------------------------------------ config */

export const QUALITY_EDGE: Record<string, number> = { low: 1600, medium: 2200, high: 2600 };
const cfg = { edge: 2600, jpeg: 92 };

export function setQuality(q: string): void {
  cfg.edge = QUALITY_EDGE[q] ?? 2200;
  cfg.jpeg = q === 'low' ? 80 : q === 'medium' ? 88 : 92;
}
export const processingEdge = (): number => cfg.edge;
export const jpegQuality = (): number => cfg.jpeg;

/* ------------------------------------------------------------------- files */

export const TMP_DIR = `${FileSystem.cacheDirectory}openscan-tmp/`;

export async function ensureDir(dir: string): Promise<void> {
  const info = await FileSystem.getInfoAsync(dir);
  if (!info.exists) {
    await FileSystem.makeDirectoryAsync(dir, { intermediates: true });
  }
}

export const uid = (): string => Date.now().toString(36) + Math.random().toString(36).slice(2, 8);

export function fileToBase64(uri: string): Promise<string> {
  return FileSystem.readAsStringAsync(uri, { encoding: FileSystem.EncodingType.Base64 });
}

export async function base64ToFile(b64: string, uri: string): Promise<string> {
  await FileSystem.writeAsStringAsync(uri, b64, { encoding: FileSystem.EncodingType.Base64 });
  return uri;
}

export function getImageSize(uri: string): Promise<{ width: number; height: number }> {
  return new Promise((resolve, reject) => {
    Image.getSize(
      uri,
      (width, height) => resolve({ width, height }),
      (err) => reject(err),
    );
  });
}

/** Bakes EXIF orientation, converts to JPEG and caps the longest edge. */
export async function normalizeImage(
  uri: string,
  maxEdge = 3200,
): Promise<{ uri: string; width: number; height: number }> {
  let res = await ImageManipulator.manipulateAsync(uri, [], {
    compress: 0.92,
    format: ImageManipulator.SaveFormat.JPEG,
  });
  if (Math.max(res.width, res.height) > maxEdge) {
    res = await ImageManipulator.manipulateAsync(
      res.uri,
      [{ resize: res.width >= res.height ? { width: maxEdge } : { height: maxEdge } }],
      { compress: 0.92, format: ImageManipulator.SaveFormat.JPEG },
    );
  }
  return { uri: res.uri, width: res.width, height: res.height };
}

/* ------------------------------------------------------------ decode/encode */

export async function loadRaster(uri: string, maxEdge: number = cfg.edge): Promise<Raster> {
  const { width, height } = await getImageSize(uri);
  let src = uri;
  const tooBig = Math.max(width, height) > maxEdge;
  if (tooBig || !/\.jpe?g($|\?)/i.test(uri)) {
    const actions: ImageManipulator.Action[] = tooBig
      ? [{ resize: width >= height ? { width: maxEdge } : { height: maxEdge } }]
      : [];
    const res = await ImageManipulator.manipulateAsync(uri, actions, {
      compress: 0.95,
      format: ImageManipulator.SaveFormat.JPEG,
    });
    src = res.uri;
  }
  const b64 = await fileToBase64(src);
  const img = jpegDecode(toByteArray(b64), {
    useTArray: true,
    formatAsRGBA: true,
    maxMemoryUsageInMB: 768,
  });
  return { width: img.width, height: img.height, data: img.data as unknown as Uint8Array };
}

export function encodeRaster(r: Raster, quality: number = cfg.jpeg): string {
  const enc = jpegEncode({ width: r.width, height: r.height, data: r.data }, quality);
  return fromByteArray(enc.data as unknown as Uint8Array);
}

export function rasterToDataUri(r: Raster, quality = 78): string {
  return `data:image/jpeg;base64,${encodeRaster(r, quality)}`;
}

export async function saveRaster(
  r: Raster,
  prefix = 'img',
  quality: number = cfg.jpeg,
  dir: string = TMP_DIR,
): Promise<string> {
  await ensureDir(dir);
  const uri = `${dir}${prefix}-${uid()}.jpg`;
  return base64ToFile(encodeRaster(r, quality), uri);
}

export function newRaster(width: number, height: number, rgba: [number, number, number, number]): Raster {
  const data = new Uint8Array(width * height * 4);
  if (rgba[0] || rgba[1] || rgba[2] || rgba[3]) {
    for (let i = 0; i < data.length; i += 4) {
      data[i] = rgba[0];
      data[i + 1] = rgba[1];
      data[i + 2] = rgba[2];
      data[i + 3] = rgba[3];
    }
  }
  return { width, height, data };
}

/* ---------------------------------------------------------- perspective warp */

function solveHomography(dst: Point[], src: Point[]): number[] {
  const A: number[][] = [];
  for (let i = 0; i < 4; i++) {
    const { x, y } = dst[i];
    const { x: u, y: v } = src[i];
    A.push([x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
    A.push([0, 0, 0, x, y, 1, -v * x, -v * y, v]);
  }
  for (let c = 0; c < 8; c++) {
    let p = c;
    for (let r = c + 1; r < 8; r++) if (Math.abs(A[r][c]) > Math.abs(A[p][c])) p = r;
    const tmp = A[c];
    A[c] = A[p];
    A[p] = tmp;
    const d = A[c][c];
    if (Math.abs(d) < 1e-12) throw new Error('Crop corners are degenerate - move them apart.');
    for (let k = c; k < 9; k++) A[c][k] /= d;
    for (let r = 0; r < 8; r++) {
      if (r === c) continue;
      const f = A[r][c];
      if (f === 0) continue;
      for (let k = c; k < 9; k++) A[r][k] -= f * A[c][k];
    }
  }
  return [A[0][8], A[1][8], A[2][8], A[3][8], A[4][8], A[5][8], A[6][8], A[7][8], 1];
}

export function warpPerspective(src: Raster, quad: Point[], outW: number, outH: number): Raster {
  const dst: Point[] = [
    { x: 0, y: 0 },
    { x: outW - 1, y: 0 },
    { x: outW - 1, y: outH - 1 },
    { x: 0, y: outH - 1 },
  ];
  const h = solveHomography(dst, quad);
  const out = new Uint8Array(outW * outH * 4);
  const sw = src.width;
  const sh = src.height;
  const sd = src.data;
  let o = 0;
  for (let y = 0; y < outH; y++) {
    const bx = h[1] * y + h[2];
    const by = h[4] * y + h[5];
    const bw = h[7] * y + 1;
    for (let x = 0; x < outW; x++) {
      const w = h[6] * x + bw;
      let sx = (h[0] * x + bx) / w;
      let sy = (h[3] * x + by) / w;
      sx = sx < 0 ? 0 : sx > sw - 1 ? sw - 1 : sx;
      sy = sy < 0 ? 0 : sy > sh - 1 ? sh - 1 : sy;
      const x0 = sx | 0;
      const y0 = sy | 0;
      const x1 = x0 + 1 < sw ? x0 + 1 : x0;
      const y1 = y0 + 1 < sh ? y0 + 1 : y0;
      const fx = sx - x0;
      const fy = sy - y0;
      const i00 = (y0 * sw + x0) * 4;
      const i10 = (y0 * sw + x1) * 4;
      const i01 = (y1 * sw + x0) * 4;
      const i11 = (y1 * sw + x1) * 4;
      const w00 = (1 - fx) * (1 - fy);
      const w10 = fx * (1 - fy);
      const w01 = (1 - fx) * fy;
      const w11 = fx * fy;
      out[o++] = sd[i00] * w00 + sd[i10] * w10 + sd[i01] * w01 + sd[i11] * w11;
      out[o++] = sd[i00 + 1] * w00 + sd[i10 + 1] * w10 + sd[i01 + 1] * w01 + sd[i11 + 1] * w11;
      out[o++] = sd[i00 + 2] * w00 + sd[i10 + 2] * w10 + sd[i01 + 2] * w01 + sd[i11 + 2] * w11;
      out[o++] = 255;
    }
  }
  return { width: outW, height: outH, data: out };
}

/** Warps the (normalised) quad out of `src` into an upright rectangle with the natural aspect ratio. */
export function warpToRect(src: Raster, corners: Corners, maxOut: number): Raster {
  const q: Point[] = corners.map((c) => ({ x: c.x * (src.width - 1), y: c.y * (src.height - 1) }));
  const dist = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y);
  let w = Math.max(dist(q[0], q[1]), dist(q[3], q[2]));
  let h = Math.max(dist(q[0], q[3]), dist(q[1], q[2]));
  const s = Math.min(1, maxOut / Math.max(w, h));
  w = Math.max(2, Math.round(w * s));
  h = Math.max(2, Math.round(h * s));
  return warpPerspective(src, q, w, h);
}

export function rotateRaster(r: Raster, degrees: number): Raster {
  const deg = ((Math.round(degrees / 90) * 90) % 360 + 360) % 360;
  if (deg === 0) return r;
  const { width: w, height: h, data: s } = r;
  const swap = deg !== 180;
  const ow = swap ? h : w;
  const oh = swap ? w : h;
  const out = new Uint8Array(ow * oh * 4);
  for (let y = 0; y < oh; y++) {
    for (let x = 0; x < ow; x++) {
      let sx: number;
      let sy: number;
      if (deg === 90) {
        sx = y;
        sy = h - 1 - x;
      } else if (deg === 180) {
        sx = w - 1 - x;
        sy = h - 1 - y;
      } else {
        sx = w - 1 - y;
        sy = x;
      }
      const si = (sy * w + sx) * 4;
      const di = (y * ow + x) * 4;
      out[di] = s[si];
      out[di + 1] = s[si + 1];
      out[di + 2] = s[si + 2];
      out[di + 3] = s[si + 3];
    }
  }
  return { width: ow, height: oh, data: out };
}

/* ------------------------------------------------------------ edge detection */

function otsu(hist: number[], total: number): number {
  let sum = 0;
  for (let i = 0; i < 256; i++) sum += i * hist[i];
  let sumB = 0;
  let wB = 0;
  let best = 0;
  let threshold = 127;
  for (let t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB === 0) continue;
    const wF = total - wB;
    if (wF === 0) break;
    sumB += t * hist[t];
    const mB = sumB / wB;
    const mF = (sum - sumB) / wF;
    const between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      threshold = t;
    }
  }
  return threshold;
}

export function fullFrameCorners(inset = 0): Corners {
  return [
    { x: inset, y: inset },
    { x: 1 - inset, y: inset },
    { x: 1 - inset, y: 1 - inset },
    { x: inset, y: 1 - inset },
  ];
}

export function isFullFrame(c: Corners | null | undefined, tol = 0.006): boolean {
  if (!c) return true;
  const ref = fullFrameCorners();
  return c.every((p, i) => Math.abs(p.x - ref[i].x) < tol && Math.abs(p.y - ref[i].y) < tol);
}

/**
 * Finds the document quad in a (small) raster: Otsu split, the class that touches the
 * frame border least is the paper, erode noise, then take the four diagonal extremes.
 */
export function detectCornersFromRaster(r: Raster): Corners {
  const { width: w, height: h, data } = r;
  const lum = new Uint8Array(w * h);
  const hist: number[] = new Array(256).fill(0);
  for (let i = 0, p = 0; i < lum.length; i++, p += 4) {
    const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
    lum[i] = l;
    hist[l]++;
  }
  const t = otsu(hist, w * h);

  let borderHi = 0;
  let borderTotal = 0;
  for (let x = 0; x < w; x++) {
    borderTotal += 2;
    if (lum[x] > t) borderHi++;
    if (lum[(h - 1) * w + x] > t) borderHi++;
  }
  for (let y = 1; y < h - 1; y++) {
    borderTotal += 2;
    if (lum[y * w] > t) borderHi++;
    if (lum[y * w + w - 1] > t) borderHi++;
  }
  const docIsBright = borderHi / borderTotal < 0.5;

  const mask = new Uint8Array(w * h);
  for (let i = 0; i < mask.length; i++) mask[i] = (lum[i] > t) === docIsBright ? 1 : 0;

  const e = 2;
  let minSum = Infinity;
  let maxSum = -Infinity;
  let minDiff = Infinity;
  let maxDiff = -Infinity;
  let tl: Point = { x: 0, y: 0 };
  let br: Point = { x: w - 1, y: h - 1 };
  let tr: Point = { x: w - 1, y: 0 };
  let bl: Point = { x: 0, y: h - 1 };
  let count = 0;
  for (let y = e; y < h - e; y++) {
    for (let x = e; x < w - e; x++) {
      const i = y * w + x;
      if (!mask[i] || !mask[i - e] || !mask[i + e] || !mask[i - e * w] || !mask[i + e * w]) continue;
      count++;
      const s = x + y;
      const d = x - y;
      if (s < minSum) {
        minSum = s;
        tl = { x, y };
      }
      if (s > maxSum) {
        maxSum = s;
        br = { x, y };
      }
      if (d > maxDiff) {
        maxDiff = d;
        tr = { x, y };
      }
      if (d < minDiff) {
        minDiff = d;
        bl = { x, y };
      }
    }
  }
  const fallback = fullFrameCorners(0.03);
  if (count < w * h * 0.1) return fallback;

  const quad = [tl, tr, br, bl];
  let area = 0;
  for (let i = 0; i < 4; i++) {
    const a = quad[i];
    const b = quad[(i + 1) % 4];
    area += a.x * b.y - b.x * a.y;
  }
  area = Math.abs(area) / 2;
  if (area < w * h * 0.12) return fallback;

  const cx = (tl.x + tr.x + br.x + bl.x) / 4;
  const cy = (tl.y + tr.y + br.y + bl.y) / 4;
  const pad = 0.006;
  const norm = (p: Point): Point => {
    const nx = p.x / (w - 1);
    const ny = p.y / (h - 1);
    const dx = nx - cx / (w - 1);
    const dy = ny - cy / (h - 1);
    const len = Math.hypot(dx, dy) || 1;
    return {
      x: Math.min(1, Math.max(0, nx + (dx / len) * pad)),
      y: Math.min(1, Math.max(0, ny + (dy / len) * pad)),
    };
  };
  return [norm(tl), norm(tr), norm(br), norm(bl)];
}

/* ------------------------------------------------------------------ filters */

function sepFilter(a: Float32Array, w: number, h: number, rad: number, mode: 'max' | 'mean'): Float32Array {
  const tmp = new Float32Array(a.length);
  const out = new Float32Array(a.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = mode === 'max' ? -Infinity : 0;
      let n = 0;
      for (let k = -rad; k <= rad; k++) {
        const xx = x + k;
        if (xx < 0 || xx >= w) continue;
        const v = a[y * w + xx];
        if (mode === 'max') {
          if (v > acc) acc = v;
        } else {
          acc += v;
        }
        n++;
      }
      tmp[y * w + x] = mode === 'max' ? acc : acc / n;
    }
  }
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = mode === 'max' ? -Infinity : 0;
      let n = 0;
      for (let k = -rad; k <= rad; k++) {
        const yy = y + k;
        if (yy < 0 || yy >= h) continue;
        const v = tmp[yy * w + x];
        if (mode === 'max') {
          if (v > acc) acc = v;
        } else {
          acc += v;
        }
        n++;
      }
      out[y * w + x] = mode === 'max' ? acc : acc / n;
    }
  }
  return out;
}

interface Illum {
  g: Float32Array;
  gw: number;
  gh: number;
  s: number;
}

/** Estimates the paper brightness field (dilate away the ink, then blur) to remove shadows. */
function illuminationMap(src: Raster): Illum {
  const s = Math.max(1, Math.round(Math.max(src.width, src.height) / 320));
  const gw = Math.max(1, Math.floor(src.width / s));
  const gh = Math.max(1, Math.floor(src.height / s));
  let a = new Float32Array(gw * gh);
  for (let gy = 0; gy < gh; gy++) {
    for (let gx = 0; gx < gw; gx++) {
      const p = ((gy * s + (s >> 1)) * src.width + gx * s + (s >> 1)) * 4;
      a[gy * gw + gx] = (src.data[p] * 77 + src.data[p + 1] * 150 + src.data[p + 2] * 29) / 256;
    }
  }
  a = sepFilter(a, gw, gh, 3, 'max');
  a = sepFilter(a, gw, gh, 6, 'mean');
  return { g: a, gw, gh, s };
}

function buildLut(brightness: number, contrast: number): Uint8Array {
  const lut = new Uint8Array(256);
  const c = contrast * 1.5;
  const f = (259 * (c + 255)) / (255 * (259 - c));
  const add = brightness * 1.6;
  for (let i = 0; i < 256; i++) {
    const v = f * (i - 128) + 128 + add;
    lut[i] = v < 0 ? 0 : v > 255 ? 255 : v;
  }
  return lut;
}

const LIGHTEN_LUT = (() => {
  const lut = new Uint8Array(256);
  for (let i = 0; i < 256; i++) {
    const v = 255 * Math.pow(i / 255, 0.62) * 1.04 + 6;
    lut[i] = v > 255 ? 255 : v;
  }
  return lut;
})();

const c255 = (v: number): number => (v < 0 ? 0 : v > 255 ? 255 : v);

/** Smoothstep on the paper/ink ratio: <0.5 -> ink, >0.93 -> clean white board. */
const wbCurve = (ratio: number): number => {
  let t = (ratio - 0.5) / 0.43;
  t = t < 0 ? 0 : t > 1 ? 1 : t;
  return 255 * t * t * (3 - 2 * t);
};

/** Returns a new raster with the preset + brightness/contrast (-100..100) applied. */
export function applyFilter(src: Raster, preset: FilterPreset, brightness = 0, contrast = 0): Raster {
  const out = new Uint8Array(src.data);
  if (preset === 'original' && !brightness && !contrast) {
    return { width: src.width, height: src.height, data: out };
  }
  const lut = buildLut(brightness, contrast);
  const w = src.width;
  const needIllum = preset === 'magic' || preset === 'bw' || preset === 'whiteboard';
  const illum = needIllum ? illuminationMap(src) : null;
  const xi = new Int32Array(w);
  if (illum) for (let x = 0; x < w; x++) xi[x] = Math.min(illum.gw - 1, (x / illum.s) | 0);

  for (let y = 0; y < src.height; y++) {
    const rowBase = illum ? Math.min(illum.gh - 1, (y / illum.s) | 0) * illum.gw : 0;
    let p = y * w * 4;
    for (let x = 0; x < w; x++, p += 4) {
      let r = out[p];
      let g = out[p + 1];
      let b = out[p + 2];
      if (preset === 'gray') {
        const l = r * 0.299 + g * 0.587 + b * 0.114;
        r = g = b = l;
      } else if (preset === 'lighten') {
        r = LIGHTEN_LUT[r];
        g = LIGHTEN_LUT[g];
        b = LIGHTEN_LUT[b];
      } else if (illum) {
        const ill = illum.g[rowBase + xi[x]];
        if (preset === 'magic') {
          const gain = Math.min(2.4, 240 / Math.max(ill, 60));
          r = (r * gain - 22) * 1.18;
          g = (g * gain - 22) * 1.18;
          b = (b * gain - 22) * 1.18;
          r = c255(r);
          g = c255(g);
          b = c255(b);
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          r = l + (r - l) * 1.25;
          g = l + (g - l) * 1.25;
          b = l + (b - l) * 1.25;
        } else if (preset === 'whiteboard') {
          // Divide by the local board brightness: glare hot-spots and uneven lighting both
          // collapse to white, while marker ink keeps its hue. Then snap + saturate.
          const k = 1 / Math.max(ill, 50);
          r = wbCurve(r * k);
          g = wbCurve(g * k);
          b = wbCurve(b * k);
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          r = c255(l + (r - l) * 1.35);
          g = c255(l + (g - l) * 1.35);
          b = c255(l + (b - l) * 1.35);
        } else {
          const l = r * 0.299 + g * 0.587 + b * 0.114;
          const ratio = l / Math.max(ill, 40);
          let t = (ratio - 0.55) / 0.3;
          t = t < 0 ? 0 : t > 1 ? 1 : t;
          const v = 255 * t * t * (3 - 2 * t);
          r = g = b = v;
        }
      }
      out[p] = lut[c255(r) | 0];
      out[p + 1] = lut[c255(g) | 0];
      out[p + 2] = lut[c255(b) | 0];
    }
  }
  return { width: src.width, height: src.height, data: out };
}

/* ---------------------------------------------------------------- compositing */

/** Alpha-blends `src` (scaled to dw x dh) onto `dest` at (dx, dy). Premultiplied bilinear sampling. */
export function drawImage(dest: Raster, src: Raster, dx: number, dy: number, dw: number, dh: number): void {
  const x0 = Math.max(0, Math.floor(dx));
  const y0 = Math.max(0, Math.floor(dy));
  const x1 = Math.min(dest.width, Math.ceil(dx + dw));
  const y1 = Math.min(dest.height, Math.ceil(dy + dh));
  const kx = src.width / dw;
  const ky = src.height / dh;
  const sd = src.data;
  const dd = dest.data;
  for (let y = y0; y < y1; y++) {
    let v = (y + 0.5 - dy) * ky - 0.5;
    v = v < 0 ? 0 : v > src.height - 1 ? src.height - 1 : v;
    const sy0 = v | 0;
    const sy1 = sy0 + 1 < src.height ? sy0 + 1 : sy0;
    const fy = v - sy0;
    for (let x = x0; x < x1; x++) {
      let u = (x + 0.5 - dx) * kx - 0.5;
      u = u < 0 ? 0 : u > src.width - 1 ? src.width - 1 : u;
      const sx0 = u | 0;
      const sx1 = sx0 + 1 < src.width ? sx0 + 1 : sx0;
      const fx = u - sx0;
      const idx = [
        (sy0 * src.width + sx0) * 4,
        (sy0 * src.width + sx1) * 4,
        (sy1 * src.width + sx0) * 4,
        (sy1 * src.width + sx1) * 4,
      ];
      const wt = [(1 - fx) * (1 - fy), fx * (1 - fy), (1 - fx) * fy, fx * fy];
      let A = 0;
      let R = 0;
      let G = 0;
      let B = 0;
      for (let k = 0; k < 4; k++) {
        const a = (sd[idx[k] + 3] / 255) * wt[k];
        A += a;
        R += sd[idx[k]] * a;
        G += sd[idx[k] + 1] * a;
        B += sd[idx[k] + 2] * a;
      }
      if (A <= 0.001) continue;
      const di = (y * dest.width + x) * 4;
      const inv = 1 - A;
      dd[di] = dd[di] * inv + R;
      dd[di + 1] = dd[di + 1] * inv + G;
      dd[di + 2] = dd[di + 2] * inv + B;
      dd[di + 3] = Math.min(255, dd[di + 3] * inv + 255 * A);
    }
  }
}

export function fillRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  rgba: [number, number, number, number],
): void {
  const x0 = Math.max(0, Math.round(x));
  const y0 = Math.max(0, Math.round(y));
  const x1 = Math.min(r.width, Math.round(x + w));
  const y1 = Math.min(r.height, Math.round(y + h));
  for (let yy = y0; yy < y1; yy++) {
    for (let xx = x0; xx < x1; xx++) {
      const i = (yy * r.width + xx) * 4;
      r.data[i] = rgba[0];
      r.data[i + 1] = rgba[1];
      r.data[i + 2] = rgba[2];
      r.data[i + 3] = rgba[3];
    }
  }
}

export function strokeRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  t: number,
  rgba: [number, number, number, number],
): void {
  fillRect(r, x, y, w, t, rgba);
  fillRect(r, x, y + h - t, w, t, rgba);
  fillRect(r, x, y, t, h, rgba);
  fillRect(r, x + w - t, y, t, h, rgba);
}

/** Multiplies a region by a colour (a real highlighter: dark ink stays readable). */
export function multiplyRect(
  r: Raster,
  x: number,
  y: number,
  w: number,
  h: number,
  rgb: [number, number, number],
): void {
  const x0 = Math.max(0, Math.round(x));
  const y0 = Math.max(0, Math.round(y));
  const x1 = Math.min(r.width, Math.round(x + w));
  const y1 = Math.min(r.height, Math.round(y + h));
  for (let yy = y0; yy < y1; yy++) {
    for (let xx = x0; xx < x1; xx++) {
      const i = (yy * r.width + xx) * 4;
      r.data[i] = (r.data[i] * rgb[0]) / 255;
      r.data[i + 1] = (r.data[i + 1] * rgb[1]) / 255;
      r.data[i + 2] = (r.data[i + 2] * rgb[2]) / 255;
    }
  }
}

/* ------------------------------------------------------------- smart erase */

/** Rasterises brush strokes into a 0/1 mask the size of the image. */
export function buildStrokeMask(w: number, h: number, strokes: EraseStroke[]): Uint8Array {
  const mask = new Uint8Array(w * h);
  const stamp = (cx: number, cy: number, rad: number) => {
    const x0 = Math.max(0, Math.floor(cx - rad));
    const x1 = Math.min(w - 1, Math.ceil(cx + rad));
    const y0 = Math.max(0, Math.floor(cy - rad));
    const y1 = Math.min(h - 1, Math.ceil(cy + rad));
    const r2 = rad * rad;
    for (let y = y0; y <= y1; y++) {
      for (let x = x0; x <= x1; x++) {
        const dx = x - cx;
        const dy = y - cy;
        if (dx * dx + dy * dy <= r2) mask[y * w + x] = 1;
      }
    }
  };
  for (const s of strokes) {
    const rad = Math.max(1.5, s.r * w) + 1.5; // small safety margin to swallow soft edges
    const pts = s.pts.map((p) => ({ x: p.x * w, y: p.y * h }));
    if (pts.length === 1) stamp(pts[0].x, pts[0].y, rad);
    for (let i = 1; i < pts.length; i++) {
      const a = pts[i - 1];
      const b = pts[i];
      const steps = Math.max(1, Math.ceil(Math.hypot(b.x - a.x, b.y - a.y) / (rad / 2)));
      for (let k = 0; k <= steps; k++) {
        const t = k / steps;
        stamp(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, rad);
      }
    }
  }
  return mask;
}

/**
 * Fills the masked pixels from the outside in (onion-peel inpainting). Each new pixel averages the
 * brightest nearby known pixels, so the hole is filled with the surrounding paper colour instead of
 * dragging in dark text or a shadow edge.
 */
export function inpaintMask(r: Raster, mask: Uint8Array): void {
  const { width: w, height: h, data } = r;
  const total = w * h;
  const known = new Uint8Array(total);
  let masked = 0;
  for (let i = 0; i < total; i++) {
    if (mask[i]) masked++;
    else known[i] = 1;
  }
  if (masked === 0 || masked === total) return;

  const queued = new Uint8Array(total);
  let frontier: number[] = [];
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = y * w + x;
      if (known[i]) continue;
      if (
        (x > 0 && known[i - 1]) ||
        (x < w - 1 && known[i + 1]) ||
        (y > 0 && known[i - w]) ||
        (y < h - 1 && known[i + w])
      ) {
        frontier.push(i);
        queued[i] = 1;
      }
    }
  }

  const R = 2;
  while (frontier.length) {
    const fills = new Uint8Array(frontier.length * 3);
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const x = idx % w;
      const y = (idx / w) | 0;
      let maxL = -1;
      for (let dy = -R; dy <= R; dy++) {
        const ny = y + dy;
        if (ny < 0 || ny >= h) continue;
        for (let dx = -R; dx <= R; dx++) {
          const nx = x + dx;
          if (nx < 0 || nx >= w) continue;
          const j = ny * w + nx;
          if (!known[j]) continue;
          const p = j * 4;
          const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
          if (l > maxL) maxL = l;
        }
      }
      let sr = 0;
      let sg = 0;
      let sb = 0;
      let c = 0;
      for (let dy = -R; dy <= R; dy++) {
        const ny = y + dy;
        if (ny < 0 || ny >= h) continue;
        for (let dx = -R; dx <= R; dx++) {
          const nx = x + dx;
          if (nx < 0 || nx >= w) continue;
          const j = ny * w + nx;
          if (!known[j]) continue;
          const p = j * 4;
          const l = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
          if (l < maxL - 40) continue;
          sr += data[p];
          sg += data[p + 1];
          sb += data[p + 2];
          c++;
        }
      }
      if (c > 0) {
        fills[n * 3] = sr / c;
        fills[n * 3 + 1] = sg / c;
        fills[n * 3 + 2] = sb / c;
      } else {
        fills[n * 3] = fills[n * 3 + 1] = fills[n * 3 + 2] = 255;
      }
    }
    const next: number[] = [];
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const p = idx * 4;
      data[p] = fills[n * 3];
      data[p + 1] = fills[n * 3 + 1];
      data[p + 2] = fills[n * 3 + 2];
      data[p + 3] = 255;
      known[idx] = 1;
    }
    for (let n = 0; n < frontier.length; n++) {
      const idx = frontier[n];
      const x = idx % w;
      const y = (idx / w) | 0;
      const cand = [x > 0 ? idx - 1 : -1, x < w - 1 ? idx + 1 : -1, y > 0 ? idx - w : -1, y < h - 1 ? idx + w : -1];
      for (const j of cand) {
        if (j >= 0 && !known[j] && !queued[j]) {
          queued[j] = 1;
          next.push(j);
        }
      }
    }
    frontier = next;
  }
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/proToolsService.ts'
/**
 * Pro tools, rebuilt locally: ID card / book layouts, reusable e-signatures and stamps,
 * redaction + highlight. All pixel work uses pixelEngine, all OCR uses ML Kit on-device.
 */
import * as ImageManipulator from 'expo-image-manipulator';
import TextRecognition from '@react-native-ml-kit/text-recognition';
import UPNG from 'upng-js';
import { fromByteArray, toByteArray } from 'base64-js';
import type { EraseStroke, Rect } from '../types';
import {
  TMP_DIR,
  base64ToFile,
  buildStrokeMask,
  drawImage,
  ensureDir,
  fileToBase64,
  fillRect,
  getImageSize,
  inpaintMask,
  loadRaster,
  multiplyRect,
  newRaster,
  normalizeImage,
  saveRaster,
  strokeRect,
  uid,
  type Raster,
} from './pixelEngine';

/* --------------------------------------------------------- ID card / book mode */

// A4 at 150 dpi
const A4_W = 1240;
const A4_H = 1754;

function containFit(sw: number, sh: number, maxW: number, maxH: number): { w: number; h: number } {
  const s = Math.min(maxW / sw, maxH / sh);
  return { w: sw * s, h: sh * s };
}

/** Front on top, back below, centred on one white A4 portrait page with a thin border. */
export async function buildIdCardPage(frontUri: string, backUri: string): Promise<string> {
  const [front, back] = await Promise.all([loadRaster(frontUri, 1400), loadRaster(backUri, 1400)]);
  const page = newRaster(A4_W, A4_H, [255, 255, 255, 255]);
  const maxW = A4_W * 0.66;
  const maxH = A4_H * 0.36;
  const slots: [Raster, number][] = [
    [front, A4_H * 0.08],
    [back, A4_H * 0.54],
  ];
  for (const [img, top] of slots) {
    const { w, h } = containFit(img.width, img.height, maxW, maxH);
    const x = (A4_W - w) / 2;
    drawImage(page, img, x, top, w, h);
    strokeRect(page, x - 2, top - 2, w + 4, h + 4, 2, [190, 190, 190, 255]);
  }
  return saveRaster(page, 'idcard', 92);
}

/** Two book pages side by side on one landscape A4 sheet. */
export async function buildBookSpreadPage(leftUri: string, rightUri: string): Promise<string> {
  const [left, right] = await Promise.all([loadRaster(leftUri, 1600), loadRaster(rightUri, 1600)]);
  const page = newRaster(A4_H, A4_W, [255, 255, 255, 255]); // landscape
  const margin = A4_H * 0.03;
  const slotW = (A4_H - margin * 3) / 2;
  const slotH = A4_W - margin * 2;
  [left, right].forEach((img, i) => {
    const { w, h } = containFit(img.width, img.height, slotW, slotH);
    drawImage(page, img, margin + i * (slotW + margin) + (slotW - w) / 2, margin + (slotH - h) / 2, w, h);
  });
  return saveRaster(page, 'book', 92);
}

/** Splits a photographed two-page spread down the middle into two page images. */
export async function splitSpread(uri: string): Promise<[string, string]> {
  const n = await normalizeImage(uri);
  const half = Math.floor(n.width / 2);
  const crop = (originX: number, width: number) =>
    ImageManipulator.manipulateAsync(n.uri, [{ crop: { originX, originY: 0, width, height: n.height } }], {
      compress: 0.92,
      format: ImageManipulator.SaveFormat.JPEG,
    });
  const left = await crop(0, half);
  const right = await crop(half, n.width - half);
  return [left.uri, right.uri];
}

/* ------------------------------------------------------- signatures + stamps */

/** Converts the data URI from react-native-signature-canvas into a PNG file. */
export async function saveSignatureDataUri(dataUri: string): Promise<string> {
  await ensureDir(TMP_DIR);
  const b64 = dataUri.replace(/^data:image\/\w+;base64,/, '');
  return base64ToFile(b64, `${TMP_DIR}sig-${uid()}.png`);
}

/** Normalises any picked image into a transparent-capable PNG stamp. */
export async function importStampImage(uri: string): Promise<string> {
  const res = await ImageManipulator.manipulateAsync(uri, [{ resize: { width: 700 } }], {
    format: ImageManipulator.SaveFormat.PNG,
  });
  return res.uri;
}

// 5x7 bitmap font, rows top-to-bottom, '1' = ink.
const FONT: Record<string, string> = {
  A: '01110,10001,10001,11111,10001,10001,10001',
  B: '11110,10001,10001,11110,10001,10001,11110',
  C: '01110,10001,10000,10000,10000,10001,01110',
  D: '11100,10010,10001,10001,10001,10010,11100',
  E: '11111,10000,10000,11110,10000,10000,11111',
  F: '11111,10000,10000,11110,10000,10000,10000',
  G: '01110,10001,10000,10111,10001,10001,01111',
  H: '10001,10001,10001,11111,10001,10001,10001',
  I: '01110,00100,00100,00100,00100,00100,01110',
  J: '00111,00010,00010,00010,00010,10010,01100',
  K: '10001,10010,10100,11000,10100,10010,10001',
  L: '10000,10000,10000,10000,10000,10000,11111',
  M: '10001,11011,10101,10101,10001,10001,10001',
  N: '10001,11001,10101,10011,10001,10001,10001',
  O: '01110,10001,10001,10001,10001,10001,01110',
  P: '11110,10001,10001,11110,10000,10000,10000',
  Q: '01110,10001,10001,10001,10101,10010,01101',
  R: '11110,10001,10001,11110,10100,10010,10001',
  S: '01111,10000,10000,01110,00001,00001,11110',
  T: '11111,00100,00100,00100,00100,00100,00100',
  U: '10001,10001,10001,10001,10001,10001,01110',
  V: '10001,10001,10001,10001,10001,01010,00100',
  W: '10001,10001,10001,10101,10101,11011,10001',
  X: '10001,10001,01010,00100,01010,10001,10001',
  Y: '10001,10001,01010,00100,00100,00100,00100',
  Z: '11111,00001,00010,00100,01000,10000,11111',
  '0': '01110,10001,10011,10101,11001,10001,01110',
  '1': '00100,01100,00100,00100,00100,00100,01110',
  '2': '01110,10001,00001,00010,00100,01000,11111',
  '3': '11110,00001,00001,01110,00001,00001,11110',
  '4': '00010,00110,01010,10010,11111,00010,00010',
  '5': '11111,10000,11110,00001,00001,10001,01110',
  '6': '00110,01000,10000,11110,10001,10001,01110',
  '7': '11111,00001,00010,00100,01000,01000,01000',
  '8': '01110,10001,10001,01110,10001,10001,01110',
  '9': '01110,10001,10001,01111,00001,00010,01100',
  '-': '00000,00000,00000,11111,00000,00000,00000',
  '.': '00000,00000,00000,00000,00000,01100,01100',
  ':': '00000,01100,01100,00000,01100,01100,00000',
  '/': '00001,00010,00010,00100,01000,01000,10000',
  '!': '00100,00100,00100,00100,00100,00000,00100',
  ' ': '00000,00000,00000,00000,00000,00000,00000',
};

function hexToRgb(hex: string): [number, number, number] {
  const h = hex.replace('#', '');
  return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)];
}

async function rasterToPngFile(r: Raster, prefix: string): Promise<string> {
  await ensureDir(TMP_DIR);
  const buf: ArrayBuffer = UPNG.encode([r.data.buffer], r.width, r.height, 0);
  return base64ToFile(fromByteArray(new Uint8Array(buf)), `${TMP_DIR}${prefix}-${uid()}.png`);
}

/** Renders a bordered text stamp (e.g. PAID, APPROVED, a date) to a transparent PNG. */
export async function createTextStamp(text: string, colorHex: string): Promise<string> {
  const t = text.toUpperCase().slice(0, 20);
  const k = 8; // pixels per font dot
  const glyphW = 5 * k;
  const gap = k;
  const pad = 4 * k;
  const bw = k; // border thickness
  const textW = t.length * (glyphW + gap) - gap;
  const textH = 7 * k;
  const W = textW + pad * 2 + bw * 4;
  const H = textH + pad * 2 + bw * 4;
  const [R, G, B] = hexToRgb(colorHex);
  const ink: [number, number, number, number] = [R, G, B, 255];
  const r = newRaster(W, H, [0, 0, 0, 0]);
  strokeRect(r, 0, 0, W, H, bw, ink);
  strokeRect(r, bw * 2, bw * 2, W - bw * 4, H - bw * 4, Math.max(2, bw / 2), ink);
  let cx = bw * 2 + pad;
  const cy = bw * 2 + pad;
  for (const ch of t) {
    const rows = (FONT[ch] ?? FONT[' ']).split(',');
    for (let ry = 0; ry < 7; ry++) {
      for (let rx = 0; rx < 5; rx++) {
        if (rows[ry][rx] === '1') fillRect(r, cx + rx * k, cy + ry * k, k, k, ink);
      }
    }
    cx += glyphW + gap;
  }
  return rasterToPngFile(r, 'stamp');
}

async function loadPngRaster(uri: string): Promise<Raster> {
  const u8 = toByteArray(await fileToBase64(uri));
  const buf = u8.buffer.slice(u8.byteOffset, u8.byteOffset + u8.byteLength);
  const png = UPNG.decode(buf);
  const rgba = new Uint8Array(UPNG.toRGBA8(png)[0]);
  return { width: png.width, height: png.height, data: rgba };
}

/**
 * Composites a signature / stamp PNG onto a page. (cx, cy) is the overlay centre and
 * widthFrac its width, both relative to the page.
 */
export async function applyOverlay(
  pageUri: string,
  assetUri: string,
  placement: { cx: number; cy: number; widthFrac: number },
): Promise<{ uri: string; width: number; height: number }> {
  const [page, overlay] = await Promise.all([loadRaster(pageUri, 3000), loadPngRaster(assetUri)]);
  const w = page.width * placement.widthFrac;
  const h = (w * overlay.height) / overlay.width;
  drawImage(page, overlay, placement.cx * page.width - w / 2, placement.cy * page.height - h / 2, w, h);
  const uri = await saveRaster(page, 'signed', 92);
  return { uri, width: page.width, height: page.height };
}

/* ---------------------------------------------------- redaction + highlighting */

/**
 * Permanently burns marks into the pixels. 'redact' paints solid black, 'highlight' multiplies
 * a yellow so the text underneath stays readable.
 */
export async function applyMarks(
  pageUri: string,
  rects: Rect[],
  mode: 'redact' | 'highlight',
): Promise<{ uri: string; width: number; height: number }> {
  const page = await loadRaster(pageUri, 3000);
  for (const r of rects) {
    const x = r.x * page.width;
    const y = r.y * page.height;
    const w = r.w * page.width;
    const h = r.h * page.height;
    if (mode === 'redact') fillRect(page, x, y, w, h, [0, 0, 0, 255]);
    else multiplyRect(page, x, y, w, h, [255, 238, 70]);
  }
  const uri = await saveRaster(page, mode === 'redact' ? 'redacted' : 'highlight', 92);
  return { uri, width: page.width, height: page.height };
}

/** Uses on-device OCR to find every occurrence of a word / phrase and return normalised boxes. */
export async function findTextBoxes(pageUri: string, term: string): Promise<Rect[]> {
  const needle = term.trim().toLowerCase();
  if (!needle) return [];
  const { width, height } = await getImageSize(pageUri);
  const res = await TextRecognition.recognize(pageUri);
  const out: Rect[] = [];
  const wholeLine = /\s/.test(needle);
  for (const block of res.blocks ?? []) {
    for (const line of block.lines ?? []) {
      const candidates = wholeLine ? [line] : line.elements ?? [];
      for (const c of candidates) {
        if (c.text.toLowerCase().includes(needle) && c.frame) {
          const padX = c.frame.width * 0.04;
          const padY = c.frame.height * 0.12;
          out.push({
            x: Math.max(0, (c.frame.left - padX) / width),
            y: Math.max(0, (c.frame.top - padY) / height),
            w: Math.min(1, (c.frame.width + padX * 2) / width),
            h: Math.min(1, (c.frame.height + padY * 2) / height),
          });
        }
      }
    }
  }
  return out;
}

/* ------------------------------------------------------------- smart eraser */

/** Paints over fingers, staples and edge shadows with the surrounding paper colour. */
export async function smartEraseImage(
  pageUri: string,
  strokes: EraseStroke[],
): Promise<{ uri: string; width: number; height: number }> {
  const page = await loadRaster(pageUri, 3000);
  inpaintMask(page, buildStrokeMask(page.width, page.height, strokes));
  const uri = await saveRaster(page, 'erased', 92);
  return { uri, width: page.width, height: page.height };
}
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/storageService.ts'
/**
 * Offline storage: expo-sqlite for metadata, folders, tags, history and the OCR search index;
 * expo-file-system for the actual page images. Nothing ever leaves the device.
 */
import * as SQLite from 'expo-sqlite';
import * as FileSystem from 'expo-file-system';
import type {
  AssetRecord,
  Corners,
  DocRecord,
  FilterPreset,
  FolderRecord,
  HistoryRecord,
  NewPage,
  PageRecord,
  PageSize,
  SearchHit,
} from '../types';
import { ensureDir, uid } from './pixelEngine';

const ROOT = `${FileSystem.documentDirectory}openscan/`;
const PAGES_DIR = `${ROOT}pages/`;
const ASSETS_DIR = `${ROOT}assets/`;

let dbPromise: Promise<SQLite.SQLiteDatabase> | null = null;

async function open(): Promise<SQLite.SQLiteDatabase> {
  await ensureDir(PAGES_DIR);
  await ensureDir(ASSETS_DIR);
  const db = await SQLite.openDatabaseAsync('openscan.db');
  await db.execAsync(`
    PRAGMA journal_mode = WAL;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS folders (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS documents (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      folder_id INTEGER REFERENCES folders(id) ON DELETE SET NULL,
      page_size TEXT NOT NULL DEFAULT 'a4',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS pages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
      idx INTEGER NOT NULL,
      original_uri TEXT NOT NULL,
      uri TEXT NOT NULL,
      corners TEXT,
      rotation INTEGER NOT NULL DEFAULT 0,
      filter TEXT NOT NULL DEFAULT 'original',
      brightness INTEGER NOT NULL DEFAULT 0,
      contrast INTEGER NOT NULL DEFAULT 0,
      width INTEGER NOT NULL DEFAULT 0,
      height INTEGER NOT NULL DEFAULT 0,
      ocr_text TEXT NOT NULL DEFAULT '',
      ocr_done INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_pages_doc ON pages(doc_id, idx);
    CREATE TABLE IF NOT EXISTS tags (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE
    );
    CREATE TABLE IF NOT EXISTS document_tags (
      doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
      tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (doc_id, tag_id)
    );
    CREATE TABLE IF NOT EXISTS ocr_tokens (
      token TEXT NOT NULL,
      page_id INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE
    );
    CREATE INDEX IF NOT EXISTS idx_ocr_token ON ocr_tokens(token);
    CREATE INDEX IF NOT EXISTS idx_ocr_page ON ocr_tokens(page_id);
    CREATE TABLE IF NOT EXISTS history (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_id INTEGER,
      doc_title TEXT NOT NULL,
      action TEXT NOT NULL,
      detail TEXT NOT NULL DEFAULT '',
      at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS assets (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      name TEXT NOT NULL,
      uri TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
  `);
  // Migration: private-folder lock flag (added in phase 2).
  const cols = await db.getAllAsync<{ name: string }>('PRAGMA table_info(folders)');
  if (!cols.some((c) => c.name === 'locked')) {
    await db.execAsync('ALTER TABLE folders ADD COLUMN locked INTEGER NOT NULL DEFAULT 0');
  }
  return db;
}

export function getDb(): Promise<SQLite.SQLiteDatabase> {
  if (!dbPromise) dbPromise = open();
  return dbPromise;
}

export async function initStorage(): Promise<void> {
  await getDb();
}

/* -------------------------------------------------------------------- files */

async function persistFile(uri: string, dir: string, ext = 'jpg'): Promise<string> {
  await ensureDir(dir);
  const dest = `${dir}${uid()}.${ext}`;
  await FileSystem.copyAsync({ from: uri, to: dest });
  return dest;
}

async function deleteFile(uri: string | null | undefined): Promise<void> {
  if (!uri) return;
  try {
    await FileSystem.deleteAsync(uri, { idempotent: true });
  } catch {
    /* ignore */
  }
}

/* ----------------------------------------------------------------- settings */

export async function getSetting(key: string, fallback: string): Promise<string> {
  const db = await getDb();
  const row = await db.getFirstAsync<{ value: string }>('SELECT value FROM settings WHERE key = ?', [key]);
  return row ? row.value : fallback;
}

export async function setSetting(key: string, value: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [key, value]);
}

/* ------------------------------------------------------------------ folders */

export async function listFolders(): Promise<FolderRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number; name: string; created_at: number; doc_count: number; locked: number }>(
    `SELECT f.id, f.name, f.created_at, f.locked,
            (SELECT COUNT(*) FROM documents d WHERE d.folder_id = f.id) AS doc_count
     FROM folders f ORDER BY f.name COLLATE NOCASE`,
  );
  return rows.map((r) => ({
    id: r.id,
    name: r.name,
    createdAt: r.created_at,
    docCount: r.doc_count,
    locked: r.locked === 1,
  }));
}

export async function createFolder(name: string): Promise<number> {
  const db = await getDb();
  const clean = name.trim();
  if (!clean) throw new Error('Folder name is empty');
  const existing = await db.getFirstAsync<{ id: number }>('SELECT id FROM folders WHERE name = ?', [clean]);
  if (existing) return existing.id;
  const res = await db.runAsync('INSERT INTO folders (name, created_at) VALUES (?, ?)', [clean, Date.now()]);
  return res.lastInsertRowId;
}

export async function setFolderLocked(id: number, locked: boolean): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE folders SET locked = ? WHERE id = ?', [locked ? 1 : 0, id]);
}

export async function lockedFolderIds(): Promise<number[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number }>('SELECT id FROM folders WHERE locked = 1');
  return rows.map((r) => r.id);
}

/** SQL that hides documents inside locked folders unless that folder was unlocked this session. */
function lockClause(unlocked: number[], params: (string | number)[]): string {
  const ids = unlocked.filter((n) => Number.isInteger(n));
  params.push(...ids);
  const inList = ids.length ? ` OR d.folder_id IN (${ids.map(() => '?').join(',')})` : '';
  return `(d.folder_id IS NULL OR d.folder_id NOT IN (SELECT id FROM folders WHERE locked = 1)${inList})`;
}

export async function renameFolder(id: number, name: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE folders SET name = ? WHERE id = ?', [name.trim(), id]);
}

export async function deleteFolder(id: number): Promise<void> {
  const db = await getDb();
  await db.runAsync('DELETE FROM folders WHERE id = ?', [id]);
}

/* ---------------------------------------------------------------- documents */

interface DocRow {
  id: number;
  title: string;
  folder_id: number | null;
  page_size: string;
  created_at: number;
  updated_at: number;
  page_count: number;
  cover: string | null;
  tags: string | null;
}

const DOC_SELECT = `
  SELECT d.id, d.title, d.folder_id, d.page_size, d.created_at, d.updated_at,
         (SELECT COUNT(*) FROM pages p WHERE p.doc_id = d.id) AS page_count,
         (SELECT p.uri FROM pages p WHERE p.doc_id = d.id ORDER BY p.idx LIMIT 1) AS cover,
         (SELECT group_concat(t.name, ',') FROM document_tags dt JOIN tags t ON t.id = dt.tag_id
            WHERE dt.doc_id = d.id) AS tags
  FROM documents d`;

function mapDoc(r: DocRow): DocRecord {
  return {
    id: r.id,
    title: r.title,
    folderId: r.folder_id,
    pageSize: (r.page_size as PageSize) ?? 'a4',
    createdAt: r.created_at,
    updatedAt: r.updated_at,
    pageCount: r.page_count,
    coverUri: r.cover,
    tags: r.tags ? r.tags.split(',') : [],
  };
}

export async function listDocuments(opts: {
  folder?: 'all' | 'none' | number;
  query?: string;
  /** Locked folders the user has unlocked in this session. Documents in other locked folders stay hidden. */
  unlocked?: number[];
}): Promise<DocRecord[]> {
  const db = await getDb();
  const where: string[] = [];
  const params: (string | number)[] = [];
  where.push(lockClause(opts.unlocked ?? [], params));
  if (typeof opts.folder === 'number') {
    where.push('d.folder_id = ?');
    params.push(opts.folder);
  } else if (opts.folder === 'none') {
    where.push('d.folder_id IS NULL');
  }
  const q = opts.query?.trim();
  if (q) {
    where.push(
      `(d.title LIKE ? OR EXISTS (SELECT 1 FROM document_tags dt JOIN tags t ON t.id = dt.tag_id
         WHERE dt.doc_id = d.id AND t.name LIKE ?))`,
    );
    params.push(`%${q}%`, `%${q}%`);
  }
  const sql = `${DOC_SELECT} ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY d.updated_at DESC`;
  const rows = await db.getAllAsync<DocRow>(sql, params);
  return rows.map(mapDoc);
}

export async function getDocument(id: number): Promise<DocRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<DocRow>(`${DOC_SELECT} WHERE d.id = ?`, [id]);
  return row ? mapDoc(row) : null;
}

interface PageRow {
  id: number;
  doc_id: number;
  idx: number;
  original_uri: string;
  uri: string;
  corners: string | null;
  rotation: number;
  filter: string;
  brightness: number;
  contrast: number;
  width: number;
  height: number;
  ocr_text: string;
  ocr_done: number;
}

function mapPage(r: PageRow): PageRecord {
  return {
    id: r.id,
    docId: r.doc_id,
    idx: r.idx,
    originalUri: r.original_uri,
    uri: r.uri,
    corners: r.corners ? (JSON.parse(r.corners) as Corners) : null,
    rotation: r.rotation,
    filter: r.filter as FilterPreset,
    brightness: r.brightness,
    contrast: r.contrast,
    width: r.width,
    height: r.height,
    ocrText: r.ocr_text,
    ocrDone: r.ocr_done === 1,
  };
}

async function touch(docId: number): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET updated_at = ? WHERE id = ?', [Date.now(), docId]);
}

type PersistedPage = NewPage & { originalPersisted: string; uriPersisted: string };

async function persistPages(pages: NewPage[]): Promise<PersistedPage[]> {
  const out: PersistedPage[] = [];
  for (const p of pages) {
    const originalPersisted = await persistFile(p.originalUri, PAGES_DIR);
    const uriPersisted = p.uri === p.originalUri ? originalPersisted : await persistFile(p.uri, PAGES_DIR);
    out.push({ ...p, originalPersisted, uriPersisted });
  }
  return out;
}

async function insertPages(docId: number, startIdx: number, pages: PersistedPage[]): Promise<number[]> {
  const db = await getDb();
  const ids: number[] = [];
  let idx = startIdx;
  for (const p of pages) {
    const res = await db.runAsync(
      `INSERT INTO pages (doc_id, idx, original_uri, uri, corners, rotation, filter, brightness, contrast,
                          width, height, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        docId,
        idx++,
        p.originalPersisted,
        p.uriPersisted,
        p.corners ? JSON.stringify(p.corners) : null,
        p.rotation,
        p.filter,
        p.brightness,
        p.contrast,
        p.width,
        p.height,
        Date.now(),
      ],
    );
    ids.push(res.lastInsertRowId);
  }
  return ids;
}

export async function createDocument(input: {
  title: string;
  folderId: number | null;
  pageSize?: PageSize;
  pages: NewPage[];
}): Promise<number> {
  const db = await getDb();
  const persisted = await persistPages(input.pages);
  const now = Date.now();
  const res = await db.runAsync(
    'INSERT INTO documents (title, folder_id, page_size, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
    [input.title.trim() || 'Untitled scan', input.folderId, input.pageSize ?? 'a4', now, now],
  );
  const docId = res.lastInsertRowId;
  await insertPages(docId, 0, persisted);
  await logHistory(docId, input.title, 'scan', `${input.pages.length} page(s) scanned`);
  return docId;
}

export async function addPages(docId: number, pages: NewPage[]): Promise<number[]> {
  const db = await getDb();
  const persisted = await persistPages(pages);
  const last = await db.getFirstAsync<{ m: number | null }>('SELECT MAX(idx) AS m FROM pages WHERE doc_id = ?', [docId]);
  const ids = await insertPages(docId, (last?.m ?? -1) + 1, persisted);
  await touch(docId);
  const doc = await getDocument(docId);
  await logHistory(docId, doc?.title ?? 'Document', 'add-pages', `${pages.length} page(s) added`);
  return ids;
}

export async function renameDocument(id: number, title: string): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET title = ?, updated_at = ? WHERE id = ?', [title.trim(), Date.now(), id]);
}

export async function moveDocument(id: number, folderId: number | null): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET folder_id = ?, updated_at = ? WHERE id = ?', [folderId, Date.now(), id]);
}

export async function setDocumentPageSize(id: number, size: PageSize): Promise<void> {
  const db = await getDb();
  await db.runAsync('UPDATE documents SET page_size = ? WHERE id = ?', [size, id]);
}

export async function setDocumentTags(id: number, tags: string[]): Promise<void> {
  const db = await getDb();
  const clean = Array.from(new Set(tags.map((t) => t.trim().toLowerCase()).filter(Boolean)));
  await db.runAsync('DELETE FROM document_tags WHERE doc_id = ?', [id]);
  for (const name of clean) {
    await db.runAsync('INSERT OR IGNORE INTO tags (name) VALUES (?)', [name]);
    const t = await db.getFirstAsync<{ id: number }>('SELECT id FROM tags WHERE name = ?', [name]);
    if (t) await db.runAsync('INSERT OR IGNORE INTO document_tags (doc_id, tag_id) VALUES (?, ?)', [id, t.id]);
  }
  await db.runAsync('DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM document_tags)');
  await touch(id);
}

export async function listAllTags(): Promise<string[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ name: string }>('SELECT name FROM tags ORDER BY name');
  return rows.map((r) => r.name);
}

export async function deleteDocument(id: number): Promise<void> {
  const db = await getDb();
  const pages = await listPages(id);
  const doc = await getDocument(id);
  for (const p of pages) {
    await deleteFile(p.uri);
    if (p.originalUri !== p.uri) await deleteFile(p.originalUri);
  }
  await db.runAsync('DELETE FROM documents WHERE id = ?', [id]);
  await db.runAsync('DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM document_tags)');
  await logHistory(null, doc?.title ?? 'Document', 'delete', `${pages.length} page(s) removed`);
}

/* -------------------------------------------------------------------- pages */

export async function listPages(docId: number): Promise<PageRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<PageRow>('SELECT * FROM pages WHERE doc_id = ? ORDER BY idx', [docId]);
  return rows.map(mapPage);
}

export async function getPage(pageId: number): Promise<PageRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<PageRow>('SELECT * FROM pages WHERE id = ?', [pageId]);
  return row ? mapPage(row) : null;
}

export async function updatePageEdit(
  pageId: number,
  patch: {
    tempUri: string;
    width: number;
    height: number;
    corners: Corners | null;
    rotation: number;
    filter: FilterPreset;
    brightness: number;
    contrast: number;
  },
): Promise<void> {
  const db = await getDb();
  const old = await getPage(pageId);
  if (!old) throw new Error('Page not found');
  const uri = await persistFile(patch.tempUri, PAGES_DIR);
  await db.runAsync(
    `UPDATE pages SET uri = ?, corners = ?, rotation = ?, filter = ?, brightness = ?, contrast = ?,
                      width = ?, height = ?, ocr_done = 0 WHERE id = ?`,
    [
      uri,
      patch.corners ? JSON.stringify(patch.corners) : null,
      patch.rotation,
      patch.filter,
      patch.brightness,
      patch.contrast,
      patch.width,
      patch.height,
      pageId,
    ],
  );
  if (old.uri !== old.originalUri) await deleteFile(old.uri);
  await touch(old.docId);
}

/**
 * Bakes a new image into the page (signature, stamp, redaction...). The edit settings are
 * reset because the new pixels already contain them, and the previous files are deleted so
 * redacted content can never be recovered from storage.
 */
export async function replacePageImage(
  pageId: number,
  tempUri: string,
  size: { width: number; height: number },
  clearOcr: boolean,
): Promise<void> {
  const db = await getDb();
  const old = await getPage(pageId);
  if (!old) throw new Error('Page not found');
  const uri = await persistFile(tempUri, PAGES_DIR);
  await db.runAsync(
    `UPDATE pages SET original_uri = ?, uri = ?, corners = NULL, rotation = 0, filter = 'original',
                      brightness = 0, contrast = 0, width = ?, height = ? WHERE id = ?`,
    [uri, uri, size.width, size.height, pageId],
  );
  await deleteFile(old.uri);
  if (old.originalUri !== old.uri) await deleteFile(old.originalUri);
  if (clearOcr) {
    await db.runAsync("UPDATE pages SET ocr_text = '', ocr_done = 0 WHERE id = ?", [pageId]);
    await db.runAsync('DELETE FROM ocr_tokens WHERE page_id = ?', [pageId]);
  }
  await touch(old.docId);
}

export async function deletePage(pageId: number): Promise<void> {
  const db = await getDb();
  const page = await getPage(pageId);
  if (!page) return;
  await deleteFile(page.uri);
  if (page.originalUri !== page.uri) await deleteFile(page.originalUri);
  await db.runAsync('DELETE FROM pages WHERE id = ?', [pageId]);
  await db.runAsync('UPDATE pages SET idx = idx - 1 WHERE doc_id = ? AND idx > ?', [page.docId, page.idx]);
  await touch(page.docId);
}

export async function reorderPages(docId: number, orderedIds: number[]): Promise<void> {
  const db = await getDb();
  await db.withTransactionAsync(async () => {
    for (let i = 0; i < orderedIds.length; i++) {
      await db.runAsync('UPDATE pages SET idx = ? WHERE id = ? AND doc_id = ?', [i, orderedIds[i], docId]);
    }
  });
  await touch(docId);
}

export async function movePage(pageId: number, dir: -1 | 1): Promise<void> {
  const page = await getPage(pageId);
  if (!page) return;
  const pages = await listPages(page.docId);
  const i = pages.findIndex((p) => p.id === pageId);
  const j = i + dir;
  if (j < 0 || j >= pages.length) return;
  const ids = pages.map((p) => p.id);
  [ids[i], ids[j]] = [ids[j], ids[i]];
  await reorderPages(page.docId, ids);
}

/* ---------------------------------------------------------------------- OCR */

export function tokenize(text: string): string[] {
  const parts = text.toLowerCase().split(/[\s.,;:!?()\[\]{}"'<>\/\\|@#$%^&*_+=~`\-]+/);
  return Array.from(new Set(parts.filter((t) => t.length >= 2))).slice(0, 3000);
}

export async function setPageOcr(pageId: number, text: string): Promise<void> {
  const db = await getDb();
  const page = await getPage(pageId);
  if (!page) return;
  await db.withTransactionAsync(async () => {
    await db.runAsync('UPDATE pages SET ocr_text = ?, ocr_done = 1 WHERE id = ?', [text, pageId]);
    await db.runAsync('DELETE FROM ocr_tokens WHERE page_id = ?', [pageId]);
    for (const token of tokenize(text)) {
      await db.runAsync('INSERT INTO ocr_tokens (token, page_id) VALUES (?, ?)', [token, pageId]);
    }
  });
}

export async function pagesNeedingOcr(docId?: number): Promise<{ id: number; docId: number; uri: string }[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ id: number; doc_id: number; uri: string }>(
    `SELECT id, doc_id, uri FROM pages WHERE ocr_done = 0 ${docId ? 'AND doc_id = ?' : ''} ORDER BY doc_id, idx`,
    docId ? [docId] : [],
  );
  return rows.map((r) => ({ id: r.id, docId: r.doc_id, uri: r.uri }));
}

export async function searchOcr(query: string, unlocked: number[] = []): Promise<SearchHit[]> {
  const tokens = tokenize(query);
  if (!tokens.length) return [];
  const db = await getDb();
  const lockParams: (string | number)[] = [];
  const lockSql = lockClause(unlocked, lockParams);
  const sql = `
    SELECT p.id AS page_id, p.doc_id, p.idx, p.ocr_text, d.title
    FROM pages p JOIN documents d ON d.id = p.doc_id
    WHERE ${lockSql} AND ${tokens.map(() => 'EXISTS (SELECT 1 FROM ocr_tokens t WHERE t.page_id = p.id AND t.token LIKE ?)').join(' AND ')}
    ORDER BY d.updated_at DESC, p.idx LIMIT 100`;
  const rows = await db.getAllAsync<{
    page_id: number;
    doc_id: number;
    idx: number;
    ocr_text: string;
    title: string;
  }>(
    sql,
    [...lockParams, ...tokens.map((t) => `${t.replace(/[%_]/g, '')}%`)],
  );
  return rows.map((r) => {
    const lower = r.ocr_text.toLowerCase();
    const at = Math.max(0, lower.indexOf(tokens[0]));
    const start = Math.max(0, at - 40);
    const snippet = (start > 0 ? '…' : '') + r.ocr_text.slice(start, at + 90).replace(/\s+/g, ' ') + '…';
    return { docId: r.doc_id, docTitle: r.title, pageId: r.page_id, pageNo: r.idx + 1, snippet };
  });
}

export async function getDocumentText(docId: number): Promise<string> {
  const pages = await listPages(docId);
  return pages
    .map((p) => `--- Page ${p.idx + 1} ---\n${p.ocrText.trim()}`)
    .join('\n\n');
}

/* ------------------------------------------------------------------ history */

export async function logHistory(docId: number | null, title: string, action: string, detail = ''): Promise<void> {
  const db = await getDb();
  await db.runAsync('INSERT INTO history (doc_id, doc_title, action, detail, at) VALUES (?, ?, ?, ?, ?)', [
    docId,
    title,
    action,
    detail,
    Date.now(),
  ]);
}

export async function listHistory(limit = 30): Promise<HistoryRecord[]> {
  const db = await getDb();
  const rows = await db.getAllAsync<{
    id: number;
    doc_id: number | null;
    doc_title: string;
    action: string;
    detail: string;
    at: number;
  }>('SELECT * FROM history ORDER BY at DESC LIMIT ?', [limit]);
  return rows.map((r) => ({
    id: r.id,
    docId: r.doc_id,
    docTitle: r.doc_title,
    action: r.action,
    detail: r.detail,
    at: r.at,
  }));
}

export async function clearHistory(): Promise<void> {
  const db = await getDb();
  await db.runAsync('DELETE FROM history');
}

/* ------------------------------------------------------------------- assets */

interface AssetRow {
  id: number;
  kind: string;
  name: string;
  uri: string;
  created_at: number;
}

const mapAsset = (r: AssetRow): AssetRecord => ({
  id: r.id,
  kind: r.kind as AssetRecord['kind'],
  name: r.name,
  uri: r.uri,
  createdAt: r.created_at,
});

export async function saveAsset(kind: AssetRecord['kind'], name: string, tempUri: string): Promise<number> {
  const db = await getDb();
  const uri = await persistFile(tempUri, ASSETS_DIR, 'png');
  const res = await db.runAsync('INSERT INTO assets (kind, name, uri, created_at) VALUES (?, ?, ?, ?)', [
    kind,
    name.trim() || kind,
    uri,
    Date.now(),
  ]);
  return res.lastInsertRowId;
}

export async function listAssets(kind?: AssetRecord['kind']): Promise<AssetRecord[]> {
  const db = await getDb();
  const rows = kind
    ? await db.getAllAsync<AssetRow>('SELECT * FROM assets WHERE kind = ? ORDER BY created_at DESC', [kind])
    : await db.getAllAsync<AssetRow>('SELECT * FROM assets ORDER BY created_at DESC');
  return rows.map(mapAsset);
}

export async function getAsset(id: number): Promise<AssetRecord | null> {
  const db = await getDb();
  const row = await db.getFirstAsync<AssetRow>('SELECT * FROM assets WHERE id = ?', [id]);
  return row ? mapAsset(row) : null;
}

export async function deleteAsset(id: number): Promise<void> {
  const db = await getDb();
  const a = await getAsset(id);
  if (a) await deleteFile(a.uri);
  await db.runAsync('DELETE FROM assets WHERE id = ?', [id]);
}

/* --------------------------------------------------------------------- misc */

export async function getStorageUsage(): Promise<number> {
  const db = await getDb();
  const rows = await db.getAllAsync<{ uri: string }>(
    'SELECT uri FROM pages UNION SELECT original_uri FROM pages UNION SELECT uri FROM assets',
  );
  let total = 0;
  for (const r of rows) {
    const info = await FileSystem.getInfoAsync(r.uri);
    if (info.exists && 'size' in info && typeof info.size === 'number') total += info.size;
  }
  return total;
}

/* -------------------------------------------------------------- vault backup */

export interface VaultPage {
  original: string;
  uri: string;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
  width: number;
  height: number;
  ocrText: string;
  ocrDone: boolean;
}
export interface VaultDoc {
  title: string;
  folder: string | null;
  pageSize: PageSize;
  createdAt: number;
  updatedAt: number;
  tags: string[];
  pages: VaultPage[];
}
export interface VaultDump {
  version: 1;
  folders: { name: string; createdAt: number }[];
  documents: VaultDoc[];
  assets: { kind: AssetRecord['kind']; name: string; file: string; createdAt: number }[];
}

/** Everything needed for a backup: metadata (JSON) plus the list of image files to archive. */
export async function vaultDump(): Promise<{ dump: VaultDump; files: { zipPath: string; uri: string }[] }> {
  const db = await getDb();
  const files = new Map<string, string>();
  const toZip = (uri: string, dir: 'pages' | 'assets'): string => {
    const zipPath = `files/${dir}/${uri.split('/').pop() ?? uid()}`;
    files.set(zipPath, uri);
    return zipPath;
  };
  const folders = await db.getAllAsync<{ name: string; created_at: number }>('SELECT name, created_at FROM folders');
  const docRows = await db.getAllAsync<DocRow & { folder_name: string | null }>(
    `${DOC_SELECT.replace('FROM documents d', ', (SELECT name FROM folders f WHERE f.id = d.folder_id) AS folder_name FROM documents d')} ORDER BY d.id`,
  );
  const documents: VaultDoc[] = [];
  for (const d of docRows) {
    const pages = await listPages(d.id);
    documents.push({
      title: d.title,
      folder: d.folder_name,
      pageSize: (d.page_size as PageSize) ?? 'a4',
      createdAt: d.created_at,
      updatedAt: d.updated_at,
      tags: d.tags ? d.tags.split(',') : [],
      pages: pages.map((p) => ({
        original: toZip(p.originalUri, 'pages'),
        uri: p.uri === p.originalUri ? toZip(p.originalUri, 'pages') : toZip(p.uri, 'pages'),
        corners: p.corners,
        rotation: p.rotation,
        filter: p.filter,
        brightness: p.brightness,
        contrast: p.contrast,
        width: p.width,
        height: p.height,
        ocrText: p.ocrText,
        ocrDone: p.ocrDone,
      })),
    });
  }
  const assets = (await listAssets()).map((a) => ({
    kind: a.kind,
    name: a.name,
    file: toZip(a.uri, 'assets'),
    createdAt: a.createdAt,
  }));
  return {
    dump: { version: 1, folders: folders.map((f) => ({ name: f.name, createdAt: f.created_at })), documents, assets },
    files: Array.from(files.entries()).map(([zipPath, uri]) => ({ zipPath, uri })),
  };
}

/**
 * Merges a backup into the current vault. Documents that already exist (same title and creation time)
 * are skipped, so restoring twice never duplicates. Folder locks are intentionally not restored.
 */
export async function vaultRestore(
  dump: VaultDump,
  readFile: (zipPath: string) => Promise<string | null>,
  onProgress?: (done: number, total: number) => void,
): Promise<{ restored: number; skipped: number }> {
  const db = await getDb();
  const written = new Map<string, string>();
  const restoreFile = async (zipPath: string, dir: string): Promise<string> => {
    const have = written.get(zipPath);
    if (have) return have;
    const b64 = await readFile(zipPath);
    if (!b64) throw new Error(`The backup is missing ${zipPath}`);
    await ensureDir(dir);
    const ext = (zipPath.split('.').pop() ?? 'jpg').toLowerCase();
    const dest = `${dir}${uid()}.${ext}`;
    await FileSystem.writeAsStringAsync(dest, b64, { encoding: FileSystem.EncodingType.Base64 });
    written.set(zipPath, dest);
    return dest;
  };

  for (const f of dump.folders) await createFolder(f.name);
  let restored = 0;
  let skipped = 0;
  const total = dump.documents.length;
  onProgress?.(0, total);
  for (let i = 0; i < total; i++) {
    const d = dump.documents[i];
    const dup = await db.getFirstAsync<{ id: number }>('SELECT id FROM documents WHERE title = ? AND created_at = ?', [
      d.title,
      d.createdAt,
    ]);
    if (dup) {
      skipped++;
      onProgress?.(i + 1, total);
      continue;
    }
    let folderId: number | null = null;
    if (d.folder) {
      const f = await db.getFirstAsync<{ id: number }>('SELECT id FROM folders WHERE name = ?', [d.folder]);
      folderId = f ? f.id : null;
    }
    const res = await db.runAsync(
      'INSERT INTO documents (title, folder_id, page_size, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
      [d.title, folderId, d.pageSize, d.createdAt, d.updatedAt],
    );
    const docId = res.lastInsertRowId;
    for (let idx = 0; idx < d.pages.length; idx++) {
      const p = d.pages[idx];
      const original = await restoreFile(p.original, PAGES_DIR);
      const uri = await restoreFile(p.uri, PAGES_DIR);
      const pr = await db.runAsync(
        `INSERT INTO pages (doc_id, idx, original_uri, uri, corners, rotation, filter, brightness, contrast,
                            width, height, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          docId,
          idx,
          original,
          uri,
          p.corners ? JSON.stringify(p.corners) : null,
          p.rotation,
          p.filter,
          p.brightness,
          p.contrast,
          p.width,
          p.height,
          Date.now(),
        ],
      );
      if (p.ocrDone) await setPageOcr(pr.lastInsertRowId, p.ocrText);
    }
    if (d.tags.length) await setDocumentTags(docId, d.tags);
    // setDocumentTags touches updated_at; put the original value back.
    await db.runAsync('UPDATE documents SET updated_at = ? WHERE id = ?', [d.updatedAt, docId]);
    restored++;
    onProgress?.(i + 1, total);
  }
  for (const a of dump.assets) {
    const uri = await restoreFile(a.file, ASSETS_DIR);
    await db.runAsync('INSERT INTO assets (kind, name, uri, created_at) VALUES (?, ?, ?, ?)', [a.kind, a.name, uri, a.createdAt]);
  }
  await logHistory(null, 'Vault', 'restore', `${restored} restored, ${skipped} already present`);
  return { restored, skipped };
}
EOF

mkdir -p 'src'
cat << 'EOF' > 'src/types.ts'
export interface Point {
  x: number;
  y: number;
}

/** Normalised (0..1) corners of the document inside the source image: TL, TR, BR, BL. */
export type Corners = [Point, Point, Point, Point];

/** Normalised rectangle (0..1) relative to an image. */
export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export type FilterPreset = 'original' | 'magic' | 'bw' | 'gray' | 'lighten' | 'whiteboard';
export type PageSize = 'a4' | 'letter' | 'auto';

export interface PageRecord {
  id: number;
  docId: number;
  idx: number;
  originalUri: string;
  uri: string;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
  width: number;
  height: number;
  ocrText: string;
  ocrDone: boolean;
}

export interface DocRecord {
  id: number;
  title: string;
  folderId: number | null;
  pageSize: PageSize;
  createdAt: number;
  updatedAt: number;
  pageCount: number;
  coverUri: string | null;
  tags: string[];
}

export interface FolderRecord {
  id: number;
  name: string;
  createdAt: number;
  docCount: number;
  locked: boolean;
}

export interface NewPage {
  /** Source capture (already EXIF-normalised JPEG). */
  originalUri: string;
  /** Rendered result (crop + filter applied). */
  uri: string;
  width: number;
  height: number;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

export interface SearchHit {
  docId: number;
  docTitle: string;
  pageId: number;
  pageNo: number;
  snippet: string;
}

export interface AssetRecord {
  id: number;
  kind: 'signature' | 'stamp';
  name: string;
  uri: string;
  createdAt: number;
}

export interface HistoryRecord {
  id: number;
  docId: number | null;
  docTitle: string;
  action: string;
  detail: string;
  at: number;
}

/** One Smart Erase brush stroke. `r` is the brush radius as a fraction of the image width. */
export interface EraseStroke {
  r: number;
  pts: Point[];
}
EOF

echo
echo "Phase 2 applied. Next:"
echo "  npm install            # pulls jszip, expo-local-authentication, expo-secure-store, expo-crypto"
echo "  git add -A && git commit -m 'Phase 2: pro features' && git push"
echo "The CI build (prebuild + assembleDebug) runs on push to main."
