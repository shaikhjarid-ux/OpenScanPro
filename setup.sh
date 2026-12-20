#!/usr/bin/env bash
# OpenScan Pro - project generator.
# Usage:  bash setup.sh [target-dir]      (default: ./openscan-pro)
# Creates the full Expo (React Native + TypeScript) project, then you can:
#   cd openscan-pro && git init && git add . && git commit -m "OpenScan Pro" && git push
set -euo pipefail

ROOT="${1:-openscan-pro}"
mkdir -p "$ROOT"
cd "$ROOT"
echo "Creating OpenScan Pro in $(pwd) ..."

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

cat << 'EOF' > '.gitignore'
node_modules/
.expo/
dist/
web-build/
*.log
.DS_Store
# Native projects are generated in CI by `npx expo prebuild`.
# Remove these two lines if you want to commit the generated native code.
/android
/ios
EOF

cat << 'EOF' > '.npmrc'
legacy-peer-deps=true
EOF

cat << 'EOF' > 'App.tsx'
import React, { useEffect, useState } from 'react';
import { ActivityIndicator, View } from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { DarkTheme, NavigationContainer } from '@react-navigation/native';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { colors } from './src/theme';
import type { RootParams, TabParams } from './src/navigation';
import * as storage from './src/services/storageService';
import { setQuality } from './src/services/pixelEngine';
import { DialogHost } from './src/components/Dialogs';
import { TabBar } from './src/components/TabBar';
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
      setReady(true);
    })();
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
        <NavigationContainer theme={navTheme}>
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
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
EOF

cat << 'EOF' > 'README.md'
# OpenScan Pro

A 100% free, offline-first, open-source Android document scanner. No ads, no watermarks, no accounts, no cloud.

Built with Expo (React Native + TypeScript) and Expo Prebuild.

## Features

- **Scan**: native auto edge detection (Google ML Kit document scanner), batch multi-page capture, gallery import, manual 4-point perspective crop
- **Filters**: Original, Magic Color, Crisp B&W, Grayscale, Lighten + brightness, contrast and rotation (non-destructive, re-editable)
- **OCR**: offline text extraction, copy, TXT export, search across every saved document
- **PDF**: watermark-free multi-page export, A4 / Letter / Auto, merge, split, delete and reorder pages
- **Pro tools**: ID card (front + back on one A4 page), book mode, reusable e-signatures and stamps, redaction and highlight
- **Library**: folders, tags, scan history, all stored locally in SQLite + the app's file storage

## Build the APK

Push to `main` and download `OpenScanPro-debug-apk` from the **Actions** tab, or locally:

```bash
npm install
npx expo prebuild --platform android
cd android && ./gradlew assembleDebug
# android/app/build/outputs/apk/debug/app-debug.apk
```

If `npm install` complains about a version, run `npx expo install --fix` once and commit the result.

## Notes

- The ML Kit scanner needs Google Play services. Without it the app falls back to the plain camera plus its own JS edge detector.
- OCR uses the Latin-script ML Kit model.
- Redaction permanently burns black boxes into the pixels and deletes the original file.
- `android/` is generated by CI; remove it from `.gitignore` if you want to commit the native project.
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
      "permissions": ["android.permission.CAMERA"]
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

cat << 'EOF' > 'babel.config.js'
module.exports = function (api) {
  api.cache(true);
  return {
    presets: ['babel-preset-expo'],
  };
};
EOF

cat << 'EOF' > 'index.ts'
import './polyfills';
import 'react-native-gesture-handler';
import { registerRootComponent } from 'expo';
import App from './App';

registerRootComponent(App);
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
    "expo-document-picker": "~13.0.3",
    "expo-file-system": "~18.0.12",
    "expo-image-manipulator": "~13.0.6",
    "expo-image-picker": "~16.0.6",
    "expo-sharing": "~13.0.1",
    "expo-sqlite": "~15.1.4",
    "expo-status-bar": "~2.0.1",
    "jpeg-js": "^0.4.4",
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

cat << 'EOF' > 'polyfills.ts'
import { Buffer } from 'buffer';

// jpeg-js and a few other pure-JS codecs expect a global Buffer.
const g = globalThis as unknown as { Buffer?: typeof Buffer };
if (!g.Buffer) {
  g.Buffer = Buffer;
}
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/CornerCropper.tsx'
import React, { useMemo, useRef, useState } from 'react';
import { Image, LayoutChangeEvent, PanResponder, StyleSheet, View } from 'react-native';
import Svg, { Polygon } from 'react-native-svg';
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
const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

/** Manual 4-point perspective crop: drag the corner handles over the original photo. */
export function CornerCropper({ uri, imageWidth, imageHeight, corners, onChange }: Props): React.JSX.Element {
  const [box, setBox] = useState({ w: 0, h: 0 });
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
          },
          onPanResponderMove: (_, g) => {
            const cur = latest.current;
            if (!cur.dw || !cur.dh) return;
            const next = cur.corners.map((c) => ({ ...c })) as Corners;
            next[i] = { x: clamp01(start.x + g.dx / cur.dw), y: clamp01(start.y + g.dy / cur.dh) };
            cur.onChange(next);
          },
        });
      }),
    [],
  );

  const pts = corners.map((c) => `${ox + c.x * dw},${oy + c.y * dh}`).join(' ');

  return (
    <View style={styles.box} onLayout={(e: LayoutChangeEvent) => setBox({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}>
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
              <View style={styles.dot} />
            </View>
          ))}
        </>
      ) : null}
    </View>
  );
}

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
});
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/Dialogs.tsx'
import React, { useEffect, useState } from 'react';
import { Alert, Modal, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import { colors, radius } from '../theme';

export interface SheetAction {
  label: string;
  onPress: () => void;
  danger?: boolean;
}

interface PromptReq {
  title: string;
  initial: string;
  placeholder?: string;
  resolve: (v: string | null) => void;
}
interface SheetReq {
  title?: string;
  actions: SheetAction[];
}
interface Host {
  prompt: (r: PromptReq) => void;
  sheet: (r: SheetReq) => void;
}

let host: Host | null = null;

/** Android has no Alert.prompt, so this shows an in-app text prompt. Resolves null on cancel. */
export function promptText(title: string, initial = '', placeholder?: string): Promise<string | null> {
  return new Promise((resolve) => {
    if (!host) return resolve(null);
    host.prompt({ title, initial, placeholder, resolve });
  });
}

export function actionSheet(title: string | undefined, actions: SheetAction[]): void {
  host?.sheet({ title, actions });
}

export function confirmAsync(title: string, message: string, confirmLabel = 'OK', danger = false): Promise<boolean> {
  return new Promise((resolve) => {
    Alert.alert(
      title,
      message,
      [
        { text: 'Cancel', style: 'cancel', onPress: () => resolve(false) },
        { text: confirmLabel, style: danger ? 'destructive' : 'default', onPress: () => resolve(true) },
      ],
      { cancelable: true, onDismiss: () => resolve(false) },
    );
  });
}

export function DialogHost(): React.JSX.Element {
  const [prompt, setPrompt] = useState<PromptReq | null>(null);
  const [text, setText] = useState('');
  const [sheet, setSheet] = useState<SheetReq | null>(null);

  useEffect(() => {
    host = {
      prompt: (r) => {
        setText(r.initial);
        setPrompt(r);
      },
      sheet: (r) => setSheet(r),
    };
    return () => {
      host = null;
    };
  }, []);

  const closePrompt = (value: string | null) => {
    prompt?.resolve(value);
    setPrompt(null);
  };

  return (
    <>
      <Modal visible={!!prompt} transparent animationType="fade" onRequestClose={() => closePrompt(null)}>
        <View style={styles.backdropCenter}>
          <View style={styles.card}>
            <Text style={styles.title}>{prompt?.title}</Text>
            <TextInput
              style={styles.input}
              value={text}
              onChangeText={setText}
              placeholder={prompt?.placeholder}
              placeholderTextColor={colors.muted}
              autoFocus
              selectTextOnFocus
              onSubmitEditing={() => closePrompt(text)}
            />
            <View style={styles.row}>
              <Pressable style={styles.btn} onPress={() => closePrompt(null)}>
                <Text style={styles.btnText}>Cancel</Text>
              </Pressable>
              <Pressable style={styles.btn} onPress={() => closePrompt(text)}>
                <Text style={[styles.btnText, { color: colors.primary }]}>OK</Text>
              </Pressable>
            </View>
          </View>
        </View>
      </Modal>

      <Modal visible={!!sheet} transparent animationType="slide" onRequestClose={() => setSheet(null)}>
        <Pressable style={styles.backdropBottom} onPress={() => setSheet(null)}>
          <Pressable style={styles.sheet} onPress={() => undefined}>
            {sheet?.title ? <Text style={styles.sheetTitle}>{sheet.title}</Text> : null}
            <ScrollView style={{ maxHeight: 420 }}>
              {sheet?.actions.map((a, i) => (
                <Pressable
                  key={`${a.label}-${i}`}
                  style={styles.sheetItem}
                  onPress={() => {
                    setSheet(null);
                    setTimeout(a.onPress, 180);
                  }}
                >
                  <Text style={[styles.sheetText, a.danger && { color: colors.danger }]}>{a.label}</Text>
                </Pressable>
              ))}
            </ScrollView>
            <Pressable style={[styles.sheetItem, { marginTop: 6 }]} onPress={() => setSheet(null)}>
              <Text style={[styles.sheetText, { color: colors.muted }]}>Cancel</Text>
            </Pressable>
          </Pressable>
        </Pressable>
      </Modal>
    </>
  );
}

const styles = StyleSheet.create({
  backdropCenter: { flex: 1, backgroundColor: 'rgba(0,0,0,0.6)', justifyContent: 'center', padding: 28 },
  card: { backgroundColor: colors.surface2, borderRadius: radius.md, padding: 18 },
  title: { color: colors.text, fontSize: 17, fontWeight: '600', marginBottom: 12 },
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
  row: { flexDirection: 'row', justifyContent: 'flex-end', marginTop: 14 },
  btn: { paddingHorizontal: 16, paddingVertical: 10 },
  btnText: { color: colors.text, fontSize: 15, fontWeight: '600' },
  backdropBottom: { flex: 1, backgroundColor: 'rgba(0,0,0,0.55)', justifyContent: 'flex-end' },
  sheet: {
    backgroundColor: colors.surface2,
    borderTopLeftRadius: radius.lg,
    borderTopRightRadius: radius.lg,
    paddingTop: 10,
    paddingBottom: 24,
    paddingHorizontal: 10,
  },
  sheetTitle: { color: colors.muted, fontSize: 13, textAlign: 'center', paddingVertical: 8 },
  sheetItem: { paddingVertical: 15, paddingHorizontal: 16, borderRadius: radius.sm },
  sheetText: { color: colors.text, fontSize: 16 },
});
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/Slider.tsx'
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
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/TabBar.tsx'
import React from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import type { BottomTabBarProps } from '@react-navigation/bottom-tabs';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { colors } from '../theme';
import type { IconName } from './ui';

const META: Record<string, { label: string; icon: IconName; iconOn: IconName }> = {
  Docs: { label: 'Docs', icon: 'documents-outline', iconOn: 'documents' },
  Scan: { label: 'Scan', icon: 'scan', iconOn: 'scan' },
  ProTools: { label: 'Pro Tools', icon: 'construct-outline', iconOn: 'construct' },
  Settings: { label: 'Settings', icon: 'settings-outline', iconOn: 'settings' },
};

export function TabBar({ state, navigation }: BottomTabBarProps): React.JSX.Element {
  const insets = useSafeAreaInsets();
  return (
    <View style={[styles.bar, { paddingBottom: Math.max(insets.bottom, 8) }]}>
      {state.routes.map((route, index) => {
        const focused = state.index === index;
        const meta = META[route.name];
        const onPress = () => {
          const event = navigation.emit({ type: 'tabPress', target: route.key, canPreventDefault: true });
          if (!focused && !event.defaultPrevented) navigation.navigate(route.name);
        };
        if (route.name === 'Scan') {
          return (
            <Pressable key={route.key} style={styles.item} onPress={onPress}>
              <View style={[styles.fab, focused && { borderColor: colors.accent }]}>
                <Ionicons name="scan" size={30} color="#fff" />
              </View>
              <Text style={[styles.label, { color: focused ? colors.primary : colors.muted, marginTop: 2 }]}>
                {meta.label}
              </Text>
            </Pressable>
          );
        }
        return (
          <Pressable key={route.key} style={styles.item} onPress={onPress}>
            <Ionicons name={focused ? meta.iconOn : meta.icon} size={24} color={focused ? colors.primary : colors.muted} />
            <Text style={[styles.label, { color: focused ? colors.primary : colors.muted }]}>{meta.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  bar: {
    flexDirection: 'row',
    backgroundColor: colors.surface,
    borderTopWidth: 1,
    borderTopColor: colors.border,
    paddingTop: 8,
  },
  item: { flex: 1, alignItems: 'center', justifyContent: 'flex-end' },
  label: { fontSize: 11, fontWeight: '600', marginTop: 3 },
  fab: {
    width: 62,
    height: 62,
    borderRadius: 31,
    backgroundColor: colors.primary,
    alignItems: 'center',
    justifyContent: 'center',
    marginTop: -34,
    borderWidth: 4,
    borderColor: colors.bg,
    elevation: 10,
    shadowColor: colors.primary,
    shadowOpacity: 0.5,
    shadowRadius: 10,
    shadowOffset: { width: 0, height: 4 },
  },
});
EOF

mkdir -p 'src/components'
cat << 'EOF' > 'src/components/ui.tsx'
import React from 'react';
import {
  ActivityIndicator,
  Modal,
  Pressable,
  StyleProp,
  StyleSheet,
  Text,
  View,
  ViewStyle,
} from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { colors, radius } from '../theme';

export type IconName = React.ComponentProps<typeof Ionicons>['name'];

export function Button(props: {
  title: string;
  onPress: () => void;
  variant?: 'primary' | 'secondary' | 'ghost' | 'danger';
  icon?: IconName;
  disabled?: boolean;
  style?: StyleProp<ViewStyle>;
}): React.JSX.Element {
  const variant = props.variant ?? 'primary';
  const bg =
    variant === 'primary'
      ? colors.primary
      : variant === 'danger'
        ? colors.danger
        : variant === 'secondary'
          ? colors.surface2
          : 'transparent';
  const fg = variant === 'ghost' ? colors.primary : variant === 'secondary' ? colors.text : '#fff';
  return (
    <Pressable
      onPress={props.onPress}
      disabled={props.disabled}
      style={({ pressed }) => [
        styles.btn,
        { backgroundColor: bg, opacity: props.disabled ? 0.4 : pressed ? 0.8 : 1 },
        variant === 'secondary' && { borderWidth: 1, borderColor: colors.border },
        props.style,
      ]}
    >
      {props.icon ? <Ionicons name={props.icon} size={18} color={fg} style={{ marginRight: 8 }} /> : null}
      <Text style={[styles.btnText, { color: fg }]}>{props.title}</Text>
    </Pressable>
  );
}

export function Chip(props: {
  label: string;
  active?: boolean;
  onPress?: () => void;
  onLongPress?: () => void;
  icon?: IconName;
}): React.JSX.Element {
  return (
    <Pressable
      onPress={props.onPress}
      onLongPress={props.onLongPress}
      style={[styles.chip, props.active && { backgroundColor: colors.primarySoft, borderColor: colors.primary }]}
    >
      {props.icon ? (
        <Ionicons name={props.icon} size={14} color={props.active ? colors.primary : colors.muted} style={{ marginRight: 5 }} />
      ) : null}
      <Text style={[styles.chipText, props.active && { color: colors.primary }]}>{props.label}</Text>
    </Pressable>
  );
}

export function ScreenHeader(props: {
  title: string;
  subtitle?: string;
  right?: React.ReactNode;
}): React.JSX.Element {
  const insets = useSafeAreaInsets();
  return (
    <View style={[styles.header, { paddingTop: insets.top + 10 }]}>
      <View style={{ flex: 1 }}>
        <Text style={styles.headerTitle}>{props.title}</Text>
        {props.subtitle ? <Text style={styles.headerSub}>{props.subtitle}</Text> : null}
      </View>
      {props.right}
    </View>
  );
}

export function IconButton(props: { icon: IconName; onPress: () => void; color?: string; size?: number }): React.JSX.Element {
  return (
    <Pressable onPress={props.onPress} hitSlop={8} style={styles.iconBtn}>
      <Ionicons name={props.icon} size={props.size ?? 22} color={props.color ?? colors.text} />
    </Pressable>
  );
}

export function BusyOverlay(props: { label: string | null }): React.JSX.Element {
  return (
    <Modal visible={!!props.label} transparent animationType="fade" onRequestClose={() => undefined}>
      <View style={styles.busy}>
        <View style={styles.busyCard}>
          <ActivityIndicator color={colors.primary} size="large" />
          <Text style={styles.busyText}>{props.label}</Text>
        </View>
      </View>
    </Modal>
  );
}

export function Card(props: {
  icon: IconName;
  title: string;
  subtitle: string;
  onPress: () => void;
  tint?: string;
}): React.JSX.Element {
  return (
    <Pressable onPress={props.onPress} style={({ pressed }) => [styles.card, pressed && { opacity: 0.8 }]}>
      <View style={[styles.cardIcon, { backgroundColor: (props.tint ?? colors.primary) + '26' }]}>
        <Ionicons name={props.icon} size={24} color={props.tint ?? colors.primary} />
      </View>
      <View style={{ flex: 1 }}>
        <Text style={styles.cardTitle}>{props.title}</Text>
        <Text style={styles.cardSub}>{props.subtitle}</Text>
      </View>
      <Ionicons name="chevron-forward" size={18} color={colors.muted} />
    </Pressable>
  );
}

export function Empty(props: { icon: IconName; title: string; hint: string }): React.JSX.Element {
  return (
    <View style={styles.empty}>
      <Ionicons name={props.icon} size={54} color={colors.border} />
      <Text style={styles.emptyTitle}>{props.title}</Text>
      <Text style={styles.emptyHint}>{props.hint}</Text>
    </View>
  );
}

export const formatDate = (ts: number): string => {
  const d = new Date(ts);
  return `${d.toLocaleDateString()} ${d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`;
};

const styles = StyleSheet.create({
  btn: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    paddingVertical: 13,
    paddingHorizontal: 18,
    borderRadius: radius.md,
  },
  btnText: { fontSize: 15, fontWeight: '600' },
  chip: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingHorizontal: 13,
    paddingVertical: 8,
    borderRadius: 999,
    backgroundColor: colors.surface,
    borderWidth: 1,
    borderColor: colors.border,
    marginRight: 8,
  },
  chipText: { color: colors.muted, fontSize: 13, fontWeight: '600' },
  header: { flexDirection: 'row', alignItems: 'center', paddingHorizontal: 20, paddingBottom: 10 },
  headerTitle: { color: colors.text, fontSize: 26, fontWeight: '800' },
  headerSub: { color: colors.muted, fontSize: 13, marginTop: 2 },
  iconBtn: { padding: 8 },
  busy: { flex: 1, backgroundColor: 'rgba(0,0,0,0.65)', alignItems: 'center', justifyContent: 'center' },
  busyCard: {
    backgroundColor: colors.surface2,
    borderRadius: radius.md,
    padding: 24,
    alignItems: 'center',
    minWidth: 200,
  },
  busyText: { color: colors.text, marginTop: 14, fontSize: 14, textAlign: 'center' },
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderRadius: radius.md,
    borderWidth: 1,
    borderColor: colors.border,
    padding: 14,
    marginBottom: 10,
  },
  cardIcon: {
    width: 46,
    height: 46,
    borderRadius: 13,
    alignItems: 'center',
    justifyContent: 'center',
    marginRight: 14,
  },
  cardTitle: { color: colors.text, fontSize: 16, fontWeight: '700' },
  cardSub: { color: colors.muted, fontSize: 12.5, marginTop: 2 },
  empty: { alignItems: 'center', paddingTop: 80, paddingHorizontal: 40 },
  emptyTitle: { color: colors.text, fontSize: 18, fontWeight: '700', marginTop: 14 },
  emptyHint: { color: colors.muted, fontSize: 14, textAlign: 'center', marginTop: 6, lineHeight: 20 },
});
EOF

mkdir -p 'src'
cat << 'EOF' > 'src/navigation.ts'
export type RootParams = {
  Tabs: undefined;
  Document: { docId: number };
  Draft: undefined;
  PageEdit: { source: 'draft'; key: string } | { source: 'doc'; pageId: number };
  Search: undefined;
  Assets: { pageId?: number } | undefined;
  Place: { pageId: number; assetId: number };
  Redact: { pageId: number };
  IdCard: { mode: 'id' | 'book' };
  PdfTools: undefined;
};

export type TabParams = {
  Docs: undefined;
  Scan: undefined;
  ProTools: undefined;
  Settings: undefined;
};
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/AssetsScreen.tsx'
import React, { useCallback, useRef, useState } from 'react';
import { Alert, Image, Modal, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import SignatureCanvas from 'react-native-signature-canvas';
import * as ImagePicker from 'expo-image-picker';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { useFocusEffect } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { AssetRecord } from '../types';
import { BusyOverlay, Button } from '../components/ui';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';
import * as storage from '../services/storageService';
import { createTextStamp, importStampImage, saveSignatureDataUri } from '../services/proToolsService';

type Props = NativeStackScreenProps<RootParams, 'Assets'>;

const STAMP_COLORS: { label: string; hex: string }[] = [
  { label: 'Red', hex: '#DC2626' },
  { label: 'Blue', hex: '#2563EB' },
  { label: 'Green', hex: '#16A34A' },
  { label: 'Black', hex: '#111111' },
];

export default function AssetsScreen({ route, navigation }: Props): React.JSX.Element {
  const pageId = route.params?.pageId;
  const [assets, setAssets] = useState<AssetRecord[]>([]);
  const [drawing, setDrawing] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const sigRef = useRef<any>(null);

  const load = useCallback(async () => setAssets(await storage.listAssets()), []);
  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const onSignature = async (dataUri: string) => {
    setDrawing(false);
    const name = await promptText('Name this signature', 'My signature');
    if (name === null) return;
    setBusy('Saving…');
    try {
      const tmp = await saveSignatureDataUri(dataUri);
      await storage.saveAsset('signature', name, tmp);
      await load();
    } finally {
      setBusy(null);
    }
  };

  const makeStamp = async (text: string, hex: string) => {
    setBusy('Creating stamp…');
    try {
      const tmp = await createTextStamp(text, hex);
      await storage.saveAsset('stamp', text, tmp);
      await load();
    } catch (e) {
      Alert.alert('Could not create stamp', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const customStamp = async () => {
    const text = await promptText('Stamp text (letters, numbers, - . : / !)', '', 'e.g. RECEIVED');
    if (!text?.trim()) return;
    actionSheet(
      'Stamp colour',
      STAMP_COLORS.map((c) => ({ label: c.label, onPress: () => makeStamp(text.trim(), c.hex) })),
    );
  };

  const addStamp = () => {
    const d = new Date();
    const p = (n: number) => String(n).padStart(2, '0');
    actionSheet('Add a stamp', [
      { label: 'PAID', onPress: () => makeStamp('PAID', '#16A34A') },
      { label: 'APPROVED', onPress: () => makeStamp('APPROVED', '#16A34A') },
      { label: 'CONFIDENTIAL', onPress: () => makeStamp('CONFIDENTIAL', '#DC2626') },
      { label: 'DRAFT', onPress: () => makeStamp('DRAFT', '#2563EB') },
      { label: `Today's date (${p(d.getDate())}-${p(d.getMonth() + 1)}-${d.getFullYear()})`, onPress: () => makeStamp(`${p(d.getDate())}-${p(d.getMonth() + 1)}-${d.getFullYear()}`, '#2563EB') },
      { label: 'Custom text…', onPress: customStamp },
      {
        label: 'From an image (seal / logo)…',
        onPress: async () => {
          const res = await ImagePicker.launchImageLibraryAsync({ quality: 1 });
          if (res.canceled) return;
          setBusy('Importing…');
          try {
            const png = await importStampImage(res.assets[0].uri);
            await storage.saveAsset('stamp', 'Image stamp', png);
            await load();
          } finally {
            setBusy(null);
          }
        },
      },
    ]);
  };

  const onAssetPress = (a: AssetRecord) => {
    if (pageId) {
      navigation.navigate('Place', { pageId, assetId: a.id });
      return;
    }
    actionSheet(a.name, [
      {
        label: 'Delete',
        danger: true,
        onPress: async () => {
          if (await confirmAsync('Delete?', `"${a.name}" will be removed.`, 'Delete', true)) {
            await storage.deleteAsset(a.id);
            load();
          }
        },
      },
    ]);
  };

  const section = (title: string, kind: AssetRecord['kind'], emptyText: string) => {
    const items = assets.filter((a) => a.kind === kind);
    return (
      <View style={{ marginBottom: 22 }}>
        <Text style={styles.section}>{title}</Text>
        {items.length === 0 ? <Text style={styles.empty}>{emptyText}</Text> : null}
        <View style={styles.grid}>
          {items.map((a) => (
            <Pressable key={a.id} style={styles.tile} onPress={() => onAssetPress(a)} onLongPress={() => actionSheet(a.name, [{ label: 'Delete', danger: true, onPress: async () => { await storage.deleteAsset(a.id); load(); } }])}>
              <Image source={{ uri: a.uri }} style={styles.tileImg} resizeMode="contain" />
              <Text style={styles.tileName} numberOfLines={1}>
                {a.name}
              </Text>
            </Pressable>
          ))}
        </View>
      </View>
    );
  };

  return (
    <View style={styles.root}>
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        {pageId ? <Text style={styles.banner}>Choose a signature or stamp to place on the page.</Text> : null}
        <View style={{ flexDirection: 'row', marginBottom: 20 }}>
          <Button title="Draw signature" icon="create" onPress={() => setDrawing(true)} style={{ flex: 1, marginRight: 8 }} />
          <Button title="New stamp" icon="ribbon" variant="secondary" onPress={addStamp} style={{ flex: 1 }} />
        </View>
        {section('SIGNATURES', 'signature', 'Draw a signature once and reuse it on any page.')}
        {section('STAMPS', 'stamp', 'Create PAID / APPROVED / date stamps or import your own seal.')}
      </ScrollView>

      <Modal visible={drawing} animationType="slide" onRequestClose={() => setDrawing(false)}>
        <View style={styles.sigRoot}>
          <Text style={styles.sigTitle}>Draw your signature</Text>
          <Text style={styles.sigHint}>Sign inside the white box. It is saved with a transparent background.</Text>
          <View style={styles.sigBox}>
            <SignatureCanvas
              ref={sigRef}
              onOK={onSignature}
              onEmpty={() => Alert.alert('Nothing drawn', 'Draw your signature first.')}
              penColor="#0B2A6F"
              backgroundColor="rgba(255,255,255,0)"
              descriptionText=""
              webStyle={'.m-signature-pad{box-shadow:none;border:none;margin:0} .m-signature-pad--body{border:none} .m-signature-pad--footer{display:none;margin:0}'}
              trimWhitespace
              autoClear={false}
              imageType="image/png"
            />
          </View>
          <View style={{ flexDirection: 'row', paddingHorizontal: 16 }}>
            <Button title="Cancel" variant="secondary" onPress={() => setDrawing(false)} style={{ flex: 1, marginRight: 8 }} />
            <Button title="Clear" variant="secondary" onPress={() => sigRef.current?.clearSignature()} style={{ flex: 1, marginRight: 8 }} />
            <Button title="Save" icon="checkmark" onPress={() => sigRef.current?.readSignature()} style={{ flex: 1 }} />
          </View>
        </View>
      </Modal>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  banner: { color: colors.accent, fontSize: 13.5, marginBottom: 14 },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1, marginBottom: 10 },
  empty: { color: colors.muted, fontSize: 13.5 },
  grid: { flexDirection: 'row', flexWrap: 'wrap', marginHorizontal: -5 },
  tile: { width: '50%', padding: 5 },
  tileImg: { width: '100%', height: 90, backgroundColor: '#fff', borderRadius: radius.sm },
  tileName: { color: colors.text, fontSize: 12.5, marginTop: 5, textAlign: 'center' },
  sigRoot: { flex: 1, backgroundColor: colors.bg, paddingTop: 48 },
  sigTitle: { color: colors.text, fontSize: 22, fontWeight: '800', paddingHorizontal: 16 },
  sigHint: { color: colors.muted, fontSize: 13.5, paddingHorizontal: 16, marginTop: 4 },
  sigBox: { height: 280, margin: 16, backgroundColor: '#fff', borderRadius: radius.md, overflow: 'hidden' },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/DocsScreen.tsx'
import React, { useCallback, useState } from 'react';
import { FlatList, Image, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useFocusEffect, useNavigation } from '@react-navigation/native';
import { colors, radius } from '../theme';
import type { DocRecord, FolderRecord } from '../types';
import * as storage from '../services/storageService';
import { Chip, Empty, IconButton, ScreenHeader, formatDate } from '../components/ui';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';

export default function DocsScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const [docs, setDocs] = useState<DocRecord[]>([]);
  const [folders, setFolders] = useState<FolderRecord[]>([]);
  const [folder, setFolder] = useState<'all' | 'none' | number>('all');
  const [query, setQuery] = useState('');

  const load = useCallback(async () => {
    setDocs(await storage.listDocuments({ folder, query }));
    setFolders(await storage.listFolders());
  }, [folder, query]);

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
              label={`${f.name} (${f.docCount})`}
              active={folder === f.id}
              onPress={() => setFolder(f.id)}
              onLongPress={() => folderMenu(f)}
              icon="folder-outline"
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
import type { DocRecord, FolderRecord, PageRecord, PageSize } from '../types';
import { BusyOverlay, Button, Chip, IconButton } from '../components/ui';
import { actionSheet, confirmAsync, promptText } from '../components/Dialogs';
import { draft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import * as pdf from '../services/pdfService';
import { renderPage } from '../services/filterService';
import { importFromGallery, scanWithCamera } from '../services/scannerService';

type Props = NativeStackScreenProps<RootParams, 'Document'>;

export default function DocumentScreen({ route, navigation }: Props): React.JSX.Element {
  const { docId } = route.params;
  const [doc, setDoc] = useState<DocRecord | null>(null);
  const [pages, setPages] = useState<PageRecord[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const [text, setText] = useState<string | null>(null);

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

  const sharePdf = () =>
    run('Building PDF…', async () => {
      const uri = await pdf.exportDocumentPdf(docId);
      setBusy(null);
      await pdf.sharePdf(uri);
    });

  const savePdf = () =>
    run('Building PDF…', async () => {
      const uri = await pdf.exportDocumentPdf(docId);
      setBusy(null);
      const dest = await pdf.saveToDevice(uri, doc?.title ?? 'Scan');
      if (dest) Alert.alert('Saved', 'The PDF was saved to the folder you chose.');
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

  const setSize = async (s: PageSize) => {
    await storage.setDocumentPageSize(docId, s);
    load();
  };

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
                <Button title="Share PDF" icon="share-outline" onPress={sharePdf} style={styles.tool} />
                <Button title="Save PDF" icon="download-outline" variant="secondary" onPress={savePdf} style={styles.tool} />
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
              <View style={{ flexDirection: 'row', alignItems: 'center' }}>
                <Text style={[styles.meta, { marginRight: 10 }]}>PDF size</Text>
                {(['a4', 'letter', 'auto'] as PageSize[]).map((s) => (
                  <Chip key={s} label={s === 'auto' ? 'Auto' : s.toUpperCase()} active={doc.pageSize === s} onPress={() => setSize(s)} />
                ))}
              </View>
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
cat << 'EOF' > 'src/screens/DraftScreen.tsx'
import React, { useEffect, useState } from 'react';
import { Alert, FlatList, Image, Pressable, ScrollView, StyleSheet, Switch, Text, TextInput, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { FolderRecord, NewPage, PageSize } from '../types';
import { BusyOverlay, Button, Chip, Empty, IconButton } from '../components/ui';
import { actionSheet, confirmAsync } from '../components/Dialogs';
import { draft, useDraft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import { importFromGallery, scanWithCamera } from '../services/scannerService';

type Props = NativeStackScreenProps<RootParams, 'Draft'>;

const defaultTitle = (): string => {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `Scan ${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}.${p(d.getMinutes())}`;
};

export default function DraftScreen({ navigation }: Props): React.JSX.Element {
  const d = useDraft();
  const [title, setTitle] = useState(defaultTitle());
  const [folders, setFolders] = useState<FolderRecord[]>([]);
  const [folderId, setFolderId] = useState<number | null>(null);
  const [runOcr, setRunOcr] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      setFolders(await storage.listFolders());
      setRunOcr((await storage.getSetting('autoOcr', '1')) === '1');
    })();
  }, []);

  const addMore = (source: 'camera' | 'gallery') => async () => {
    setBusy('Opening…');
    try {
      const res = source === 'camera' ? await scanWithCamera() : await importFromGallery();
      if (res.uris.length) {
        const failed = await draft.addImages(res.uris, { autoCrop: !res.alreadyCropped }, (done, total) =>
          setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
        );
        if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
      }
    } catch (e) {
      Alert.alert('Scan failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const save = async () => {
    if (!d.pages.length) return;
    setBusy('Saving…');
    try {
      const pages: NewPage[] = d.pages.map((p) => ({
        originalUri: p.originalUri,
        uri: p.uri,
        width: p.width,
        height: p.height,
        corners: p.corners,
        rotation: p.rotation,
        filter: p.filter,
        brightness: p.brightness,
        contrast: p.contrast,
      }));
      let docId: number;
      if (d.targetDocId) {
        await storage.addPages(d.targetDocId, pages);
        docId = d.targetDocId;
      } else {
        const pageSize = (await storage.getSetting('pageSize', 'a4')) as PageSize;
        docId = await storage.createDocument({ title, folderId, pageSize, pages });
      }
      if (runOcr) {
        try {
          await ocr.ocrDocument(docId, (done, total) => setBusy(`Recognising text ${done}/${total}…`));
        } catch {
          /* OCR is best-effort; the scan itself is already saved */
        }
      }
      draft.clear();
      navigation.reset({ index: 1, routes: [{ name: 'Tabs' }, { name: 'Document', params: { docId } }] });
    } catch (e) {
      Alert.alert('Could not save', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const discard = async () => {
    if (await confirmAsync('Discard scan?', 'All unsaved pages will be removed.', 'Discard', true)) {
      draft.clear();
      navigation.goBack();
    }
  };

  if (!d.pages.length) {
    return (
      <View style={styles.root}>
        <Empty icon="images-outline" title="No pages yet" hint="Scan with the camera or import from your gallery to start a document." />
        <View style={{ padding: 20 }}>
          <Button title="Scan with camera" icon="camera" onPress={addMore('camera')} />
          <Button title="Import from gallery" icon="images" variant="secondary" onPress={addMore('gallery')} style={{ marginTop: 10 }} />
        </View>
        <BusyOverlay label={busy} />
      </View>
    );
  }

  return (
    <View style={styles.root}>
      <FlatList
        data={d.pages}
        keyExtractor={(p) => p.key}
        numColumns={2}
        contentContainerStyle={{ padding: 12, paddingBottom: 24 }}
        ListHeaderComponent={
          <View style={{ paddingHorizontal: 4, paddingBottom: 12 }}>
            {d.targetDocId ? (
              <Text style={styles.note}>These pages will be added to the existing document.</Text>
            ) : (
              <>
                <Text style={styles.label}>Document name</Text>
                <TextInput style={styles.input} value={title} onChangeText={setTitle} placeholderTextColor={colors.muted} />
                <Text style={[styles.label, { marginTop: 12 }]}>Folder</Text>
                <ScrollView horizontal showsHorizontalScrollIndicator={false}>
                  <Chip label="Unfiled" active={folderId === null} onPress={() => setFolderId(null)} />
                  {folders.map((f) => (
                    <Chip key={f.id} label={f.name} active={folderId === f.id} onPress={() => setFolderId(f.id)} />
                  ))}
                </ScrollView>
              </>
            )}
            <View style={styles.ocrRow}>
              <Text style={[styles.label, { flex: 1, marginBottom: 0 }]}>Recognise text (OCR) after saving</Text>
              <Switch value={runOcr} onValueChange={setRunOcr} trackColor={{ true: colors.primary, false: colors.border }} />
            </View>
          </View>
        }
        renderItem={({ item, index }) => (
          <View style={styles.cell}>
            <Pressable onPress={() => navigation.navigate('PageEdit', { source: 'draft', key: item.key })} style={styles.imgWrap}>
              <Image source={{ uri: item.uri }} style={styles.img} resizeMode="contain" />
              <View style={styles.badge}>
                <Text style={styles.badgeText}>{index + 1}</Text>
              </View>
            </Pressable>
            <View style={styles.cellActions}>
              <IconButton icon="arrow-back" size={18} onPress={() => draft.move(item.key, -1)} />
              <IconButton icon="crop" size={18} onPress={() => navigation.navigate('PageEdit', { source: 'draft', key: item.key })} />
              <IconButton icon="trash" size={18} color={colors.danger} onPress={() => draft.remove(item.key)} />
              <IconButton icon="arrow-forward" size={18} onPress={() => draft.move(item.key, 1)} />
            </View>
          </View>
        )}
      />
      <View style={styles.bottom}>
        <IconButton icon="trash-outline" color={colors.danger} onPress={discard} />
        <Button
          title="Add page"
          icon="add"
          variant="secondary"
          onPress={() =>
            actionSheet('Add pages', [
              { label: 'Scan with camera', onPress: addMore('camera') },
              { label: 'Import from gallery', onPress: addMore('gallery') },
            ])
          }
          style={{ marginHorizontal: 8 }}
        />
        <Button title={`Save ${d.pages.length} page${d.pages.length === 1 ? '' : 's'}`} icon="checkmark" onPress={save} style={{ flex: 1 }} />
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  label: { color: colors.muted, fontSize: 12.5, fontWeight: '700', marginBottom: 6 },
  note: { color: colors.accent, fontSize: 13, marginBottom: 8 },
  input: {
    color: colors.text,
    backgroundColor: colors.surface,
    borderRadius: radius.sm,
    borderWidth: 1,
    borderColor: colors.border,
    paddingHorizontal: 12,
    paddingVertical: 10,
    fontSize: 16,
  },
  ocrRow: { flexDirection: 'row', alignItems: 'center', marginTop: 14 },
  cell: { flex: 1 / 2, padding: 4 },
  imgWrap: { backgroundColor: colors.surface, borderRadius: radius.sm, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  img: { width: '100%', height: 210 },
  badge: {
    position: 'absolute',
    top: 8,
    left: 8,
    backgroundColor: colors.primary,
    minWidth: 24,
    height: 24,
    borderRadius: 12,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: 6,
  },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '800' },
  cellActions: { flexDirection: 'row', justifyContent: 'space-around' },
  bottom: {
    flexDirection: 'row',
    alignItems: 'center',
    padding: 12,
    backgroundColor: colors.surface,
    borderTopWidth: 1,
    borderTopColor: colors.border,
  },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/IdCardScreen.tsx'
import React, { useState } from 'react';
import { Alert, Image, ScrollView, StyleSheet, Text, View } from 'react-native';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import { BusyOverlay, Button } from '../components/ui';
import { actionSheet } from '../components/Dialogs';
import { acquireRawImage, acquireSinglePage } from '../services/scannerService';
import { buildBookSpreadPage, buildIdCardPage, splitSpread } from '../services/proToolsService';
import { draft } from '../state/draftStore';

type Props = NativeStackScreenProps<RootParams, 'IdCard'>;

function Slot(props: { label: string; uri: string | null; onCamera: () => void; onGallery: () => void }): React.JSX.Element {
  return (
    <View style={styles.slot}>
      <Text style={styles.slotLabel}>{props.label}</Text>
      <View style={styles.preview}>
        {props.uri ? <Image source={{ uri: props.uri }} style={{ flex: 1 }} resizeMode="contain" /> : <Text style={styles.placeholder}>Not captured yet</Text>}
      </View>
      <View style={{ flexDirection: 'row' }}>
        <Button title="Scan" icon="camera" variant="secondary" onPress={props.onCamera} style={{ flex: 1, marginRight: 8, paddingVertical: 10 }} />
        <Button title="Gallery" icon="images" variant="secondary" onPress={props.onGallery} style={{ flex: 1, paddingVertical: 10 }} />
      </View>
    </View>
  );
}

export default function IdCardScreen({ route, navigation }: Props): React.JSX.Element {
  const { mode } = route.params;
  const [a, setA] = useState<string | null>(null);
  const [b, setB] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const labels = mode === 'id' ? ['Front side', 'Back side'] : ['Left page', 'Right page'];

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

  const capture = (slot: 'a' | 'b', source: 'camera' | 'gallery') => () =>
    run('Capturing…', async () => {
      const uri = await acquireSinglePage(source);
      if (uri) (slot === 'a' ? setA : setB)(uri);
    });

  const split = (source: 'camera' | 'gallery') => () =>
    run('Splitting spread…', async () => {
      const raw = await acquireRawImage(source);
      if (!raw) return;
      const [l, r] = await splitSpread(raw);
      setA(l);
      setB(r);
    });

  const build = () =>
    run('Building page…', async () => {
      if (!a || !b) return;
      const uri = mode === 'id' ? await buildIdCardPage(a, b) : await buildBookSpreadPage(a, b);
      await draft.addBuiltPage(uri);
      navigation.replace('Draft');
    });

  const addAsTwo = () =>
    run('Adding pages…', async () => {
      if (!a || !b) return;
      await draft.addImages([a, b], { autoCrop: false });
      navigation.replace('Draft');
    });

  return (
    <View style={styles.root}>
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 30 }}>
        <Text style={styles.intro}>
          {mode === 'id'
            ? 'Scan both sides of a card. They are placed one above the other on a single A4 page, ready to copy or print.'
            : 'Scan the left and right pages separately, or photograph the open book once and split it down the middle.'}
        </Text>
        <Slot label={labels[0]} uri={a} onCamera={capture('a', 'camera')} onGallery={capture('a', 'gallery')} />
        <Slot label={labels[1]} uri={b} onCamera={capture('b', 'camera')} onGallery={capture('b', 'gallery')} />
        {mode === 'book' ? (
          <Button
            title="Split a photographed spread"
            icon="cut"
            variant="ghost"
            onPress={() =>
              actionSheet('Photo of the open book', [
                { label: 'Take a photo', onPress: split('camera') },
                { label: 'Choose from gallery', onPress: split('gallery') },
              ])
            }
          />
        ) : null}
      </ScrollView>
      <View style={styles.bottom}>
        {mode === 'book' ? (
          <Button title="As 2 pages" variant="secondary" disabled={!a || !b} onPress={addAsTwo} style={{ flex: 1, marginRight: 8 }} />
        ) : null}
        <Button
          title={mode === 'id' ? 'Create A4 page' : 'Stitch side by side'}
          icon="checkmark"
          disabled={!a || !b}
          onPress={build}
          style={{ flex: 1.4 }}
        />
      </View>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  intro: { color: colors.muted, fontSize: 14, lineHeight: 20, marginBottom: 14 },
  slot: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 12, marginBottom: 12 },
  slotLabel: { color: colors.text, fontWeight: '700', fontSize: 15, marginBottom: 8 },
  preview: { height: 170, backgroundColor: colors.bg, borderRadius: radius.sm, alignItems: 'center', justifyContent: 'center', marginBottom: 10, overflow: 'hidden' },
  placeholder: { color: colors.muted, fontSize: 13 },
  bottom: { flexDirection: 'row', padding: 12, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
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
import type { Corners, FilterPreset } from '../types';
import { BusyOverlay, Button, Chip } from '../components/ui';
import { CornerCropper } from '../components/CornerCropper';
import { Slider } from '../components/Slider';
import { draft } from '../state/draftStore';
import * as storage from '../services/storageService';
import * as ocr from '../services/ocrService';
import { autoDetectCorners } from '../services/scannerService';
import { FILTER_PRESETS, adjustRaster, normalizeRotation, renderBaseRaster, renderPage } from '../services/filterService';
import { fullFrameCorners, getImageSize, isFullFrame, rasterToDataUri, type Raster } from '../services/pixelEngine';

type Props = NativeStackScreenProps<RootParams, 'PageEdit'>;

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

export default function PageEditScreen({ route, navigation }: Props): React.JSX.Element {
  const p = route.params;
  const [spec, setSpec] = useState<Spec | null>(null);
  const [tab, setTab] = useState<'crop' | 'filter'>('crop');
  const [busy, setBusy] = useState<string | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [previewBusy, setPreviewBusy] = useState(false);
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

  // Live filter preview: the crop+rotate raster is cached, so slider drags only re-run the cheap filter pass.
  useEffect(() => {
    if (!spec || tab !== 'filter') return;
    let cancelled = false;
    const timer = setTimeout(async () => {
      try {
        const key = JSON.stringify([spec.originalUri, spec.corners, spec.rotation]);
        if (!baseRef.current || baseRef.current.key !== key) {
          setPreviewBusy(true);
          const raster = await renderBaseRaster(spec.originalUri, spec.corners, spec.rotation, 720);
          baseRef.current = { key, raster };
        }
        const out = adjustRaster(baseRef.current.raster, spec.filter, spec.brightness, spec.contrast);
        if (!cancelled) setPreview(rasterToDataUri(out, 80));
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
        if ((await storage.getSetting('autoOcr', '1')) === '1') {
          setBusy('Updating text…');
          try {
            await ocr.ocrPage(p.pageId);
          } catch {
            /* best effort */
          }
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
        {(['crop', 'filter'] as const).map((t) => (
          <Pressable key={t} style={[styles.tab, tab === t && styles.tabOn]} onPress={() => setTab(t)}>
            <Ionicons name={t === 'crop' ? 'crop' : 'color-filter'} size={16} color={tab === t ? colors.primary : colors.muted} />
            <Text style={[styles.tabText, tab === t && { color: colors.primary }]}>{t === 'crop' ? 'Crop corners' : 'Filters & adjust'}</Text>
          </Pressable>
        ))}
      </View>

      {tab === 'crop' ? (
        <>
          <CornerCropper
            uri={spec.originalUri}
            imageWidth={spec.width}
            imageHeight={spec.height}
            corners={spec.corners}
            onChange={(corners) => patch({ corners })}
          />
          <View style={styles.panel}>
            <Text style={styles.hint}>Drag the four handles onto the corners of the page. Perspective is corrected automatically.</Text>
            <View style={styles.row}>
              <Button title="Auto-detect" icon="sparkles" variant="secondary" onPress={detect} style={{ flex: 1, marginRight: 8 }} />
              <Button title="Full frame" icon="expand" variant="secondary" onPress={() => patch({ corners: fullFrameCorners(0) })} style={{ flex: 1 }} />
            </View>
          </View>
        </>
      ) : (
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
            <Button
              title="Reset adjustments"
              variant="ghost"
              onPress={() => patch({ filter: 'original', brightness: 0, contrast: 0, rotation: 0 })}
            />
          </ScrollView>
        </>
      )}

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
cat << 'EOF' > 'src/screens/PdfToolsScreen.tsx'
import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import { colors, radius } from '../theme';
import { BusyOverlay, Button, Chip } from '../components/ui';
import * as pdf from '../services/pdfService';

type Mode = 'merge' | 'split' | 'delete' | 'reorder';

const COPY: Record<Mode, { title: string; hint: string; placeholder?: string; action: string }> = {
  merge: { title: 'Merge', hint: 'Pick two or more PDFs. They are joined in the order you pick them.', action: 'Merge PDFs' },
  split: {
    title: 'Split',
    hint: 'Enter ranges like 1-3, 5 to create one PDF per range. Leave empty for one PDF per page.',
    placeholder: '1-3, 5',
    action: 'Split PDF',
  },
  delete: { title: 'Delete pages', hint: 'Enter the pages to remove, e.g. 2, 4-6.', placeholder: '2, 4-6', action: 'Delete pages' },
  reorder: {
    title: 'Reorder',
    hint: 'Enter the new page order, e.g. 3,1,2. Pages you leave out follow in their original order.',
    placeholder: '3, 1, 2',
    action: 'Reorder pages',
  },
};

export default function PdfToolsScreen(): React.JSX.Element {
  const [mode, setMode] = useState<Mode>('merge');
  const [files, setFiles] = useState<{ uri: string; name: string }[]>([]);
  const [pageCount, setPageCount] = useState<number | null>(null);
  const [spec, setSpec] = useState('');
  const [results, setResults] = useState<string[]>([]);
  const [busy, setBusy] = useState<string | null>(null);

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('PDF tools', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const changeMode = (m: Mode) => {
    setMode(m);
    setFiles([]);
    setPageCount(null);
    setSpec('');
    setResults([]);
  };

  const pick = () =>
    run('Opening…', async () => {
      const res = await DocumentPicker.getDocumentAsync({
        type: 'application/pdf',
        multiple: mode === 'merge',
        copyToCacheDirectory: true,
      });
      if (res.canceled) return;
      const picked = res.assets.map((a) => ({ uri: a.uri, name: a.name }));
      setFiles(mode === 'merge' ? [...files, ...picked] : picked);
      setResults([]);
      if (mode !== 'merge') setPageCount(await pdf.pdfPageCount(picked[0].uri));
    });

  const execute = () =>
    run('Working…', async () => {
      if (!files.length) throw new Error('Pick a PDF first.');
      const base = files[0].name.replace(/\.pdf$/i, '');
      if (mode === 'merge') setResults([await pdf.mergePdfs(files.map((f) => f.uri), 'Merged')]);
      else if (mode === 'split') setResults(await pdf.splitPdf(files[0].uri, spec, base));
      else if (mode === 'delete') setResults([await pdf.deletePdfPages(files[0].uri, spec, `${base}-edited`)]);
      else setResults([await pdf.reorderPdf(files[0].uri, spec, `${base}-reordered`)]);
    });

  const copy = COPY[mode];

  return (
    <View style={styles.root}>
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <View style={{ flexDirection: 'row', flexWrap: 'wrap' }}>
          {(Object.keys(COPY) as Mode[]).map((m) => (
            <Chip key={m} label={COPY[m].title} active={mode === m} onPress={() => changeMode(m)} />
          ))}
        </View>
        <Text style={styles.hint}>{copy.hint}</Text>

        <Button title={mode === 'merge' ? 'Add PDF files' : 'Choose a PDF'} icon="document-attach" variant="secondary" onPress={pick} />
        {files.map((f, i) => (
          <Text key={`${f.uri}-${i}`} style={styles.file} numberOfLines={1}>
            {i + 1}. {f.name}
          </Text>
        ))}
        {mode !== 'merge' && pageCount !== null ? <Text style={styles.hint}>{pageCount} pages</Text> : null}

        {mode !== 'merge' ? (
          <TextInput
            style={styles.input}
            value={spec}
            onChangeText={setSpec}
            placeholder={copy.placeholder}
            placeholderTextColor={colors.muted}
            keyboardType="numbers-and-punctuation"
          />
        ) : null}

        <Button title={copy.action} icon="play" onPress={execute} disabled={!files.length} style={{ marginTop: 14 }} />

        {results.length ? (
          <View style={{ marginTop: 24 }}>
            <Text style={styles.section}>RESULT</Text>
            {results.map((uri) => {
              const name = decodeURIComponent(uri.split('/').pop() ?? 'result.pdf');
              return (
                <View key={uri} style={styles.result}>
                  <Text style={styles.file} numberOfLines={1}>
                    {name}
                  </Text>
                  <View style={{ flexDirection: 'row', marginTop: 8 }}>
                    <Button title="Share" icon="share-outline" onPress={() => run('Sharing…', () => pdf.sharePdf(uri))} style={{ flex: 1, marginRight: 8, paddingVertical: 10 }} />
                    <Button
                      title="Save to device"
                      icon="download-outline"
                      variant="secondary"
                      onPress={() =>
                        run('Saving…', async () => {
                          const dest = await pdf.saveToDevice(uri, name);
                          if (dest) Alert.alert('Saved', 'The PDF was saved to the folder you chose.');
                        })
                      }
                      style={{ flex: 1, paddingVertical: 10 }}
                    />
                  </View>
                </View>
              );
            })}
          </View>
        ) : null}
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  hint: { color: colors.muted, fontSize: 13.5, lineHeight: 19, marginVertical: 12 },
  file: { color: colors.text, fontSize: 14, marginTop: 8 },
  input: {
    color: colors.text,
    backgroundColor: colors.surface,
    borderRadius: radius.sm,
    borderWidth: 1,
    borderColor: colors.border,
    paddingHorizontal: 12,
    paddingVertical: 11,
    fontSize: 16,
    marginTop: 14,
  },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1 },
  result: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 12, marginTop: 10 },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/PlaceScreen.tsx'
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
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/ProToolsScreen.tsx'
import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useNavigation } from '@react-navigation/native';
import { colors } from '../theme';
import { BusyOverlay, Card, ScreenHeader } from '../components/ui';
import * as ocr from '../services/ocrService';

export default function ProToolsScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const [busy, setBusy] = useState<string | null>(null);

  const indexAll = async () => {
    setBusy('Preparing…');
    try {
      const n = await ocr.ocrAllDocuments((done, total) => setBusy(`Recognising text ${done}/${total}…`));
      Alert.alert('Search index ready', n ? `${n} page(s) were recognised and indexed.` : 'Every page is already indexed.');
    } catch (e) {
      Alert.alert('OCR failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  return (
    <View style={styles.root}>
      <ScreenHeader title="Pro Tools" subtitle="Every paid feature, free and offline" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <Text style={styles.section}>LAYOUT</Text>
        <Card icon="card" title="ID card mode" subtitle="Front + back stitched onto one A4 page" onPress={() => nav.navigate('IdCard', { mode: 'id' })} />
        <Card icon="book" title="Book mode" subtitle="Split a two-page spread or stitch pages side by side" tint={colors.accent} onPress={() => nav.navigate('IdCard', { mode: 'book' })} />

        <Text style={styles.section}>SIGN & MARK UP</Text>
        <Card icon="create" title="E-signatures & stamps" subtitle="Draw once, reuse forever. Text stamps and image stamps" tint="#F59E0B" onPress={() => nav.navigate('Assets')} />
        <Card
          icon="eye-off"
          title="Redact & highlight"
          subtitle="Open a document, tap a page, choose Redact / Highlight"
          tint="#EF4444"
          onPress={() => nav.navigate('Docs')}
        />

        <Text style={styles.section}>PDF & TEXT</Text>
        <Card icon="documents" title="PDF tools" subtitle="Merge, split, delete and reorder pages" tint="#A78BFA" onPress={() => nav.navigate('PdfTools')} />
        <Card icon="search" title="Search all scanned text" subtitle="Find words across every document" tint="#34D399" onPress={() => nav.navigate('Search')} />
        <Card icon="text" title="Build the text index" subtitle="Run offline OCR on every page that has not been read yet" tint="#60A5FA" onPress={indexAll} />
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  section: { color: colors.muted, fontSize: 12, fontWeight: '800', letterSpacing: 1, marginTop: 12, marginBottom: 10 },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/RedactScreen.tsx'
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
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/ScanScreen.tsx'
import React, { useState } from 'react';
import { Alert, ScrollView, StyleSheet, Text, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { useNavigation } from '@react-navigation/native';
import { colors, radius } from '../theme';
import { BusyOverlay, Button, Card, ScreenHeader } from '../components/ui';
import { importFromGallery, scanWithCamera } from '../services/scannerService';
import { draft, useDraft } from '../state/draftStore';

export default function ScanScreen(): React.JSX.Element {
  const nav = useNavigation<any>();
  const d = useDraft();
  const [busy, setBusy] = useState<string | null>(null);

  const ingest = async (uris: string[], autoCrop: boolean) => {
    if (!uris.length) return;
    const failed = await draft.addImages(uris, { autoCrop }, (done, total) =>
      setBusy(`Processing page ${Math.min(done + 1, total)} of ${total}…`),
    );
    if (failed) Alert.alert('Some pages failed', `${failed} image(s) could not be processed.`);
    nav.navigate('Draft');
  };

  const run = async (label: string, fn: () => Promise<void>) => {
    setBusy(label);
    try {
      await fn();
    } catch (e) {
      Alert.alert('Scan failed', e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(null);
    }
  };

  const camera = () =>
    run('Opening scanner…', async () => {
      const res = await scanWithCamera();
      setBusy('Processing pages…');
      await ingest(res.uris, !res.alreadyCropped);
    });

  const gallery = () =>
    run('Opening gallery…', async () => {
      const res = await importFromGallery();
      setBusy('Detecting edges…');
      await ingest(res.uris, true);
    });

  return (
    <View style={styles.root}>
      <ScreenHeader title="Scan" subtitle="Auto edge detection · batch · 100% on-device" />
      <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <View style={styles.hero}>
          <View style={styles.heroIcon}>
            <Ionicons name="scan" size={46} color={colors.primary} />
          </View>
          <Text style={styles.heroTitle}>Scan documents</Text>
          <Text style={styles.heroText}>
            Point the camera at a page. Edges are detected automatically and you can keep adding pages to the same document.
          </Text>
          <Button title="Scan with camera" icon="camera" onPress={camera} style={{ alignSelf: 'stretch', marginTop: 16 }} />
          <Button title="Import from gallery" icon="images" variant="secondary" onPress={gallery} style={{ alignSelf: 'stretch', marginTop: 10 }} />
        </View>

        {d.pages.length ? (
          <Card
            icon="albums"
            tint={colors.accent}
            title={`Continue draft (${d.pages.length} page${d.pages.length === 1 ? '' : 's'})`}
            subtitle="Review, edit and save the pages you already scanned"
            onPress={() => nav.navigate('Draft')}
          />
        ) : null}

        <Text style={styles.section}>Quick layouts</Text>
        <Card
          icon="card"
          title="ID card"
          subtitle="Front and back on a single A4 page"
          onPress={() => nav.navigate('IdCard', { mode: 'id' })}
        />
        <Card
          icon="book"
          title="Book mode"
          subtitle="Split a spread into pages, or put two pages side by side"
          onPress={() => nav.navigate('IdCard', { mode: 'book' })}
        />
      </ScrollView>
      <BusyOverlay label={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  hero: {
    backgroundColor: colors.surface,
    borderRadius: radius.lg,
    borderWidth: 1,
    borderColor: colors.border,
    padding: 20,
    alignItems: 'center',
    marginBottom: 16,
  },
  heroIcon: {
    width: 84,
    height: 84,
    borderRadius: 42,
    backgroundColor: colors.primarySoft,
    alignItems: 'center',
    justifyContent: 'center',
  },
  heroTitle: { color: colors.text, fontSize: 20, fontWeight: '800', marginTop: 14 },
  heroText: { color: colors.muted, fontSize: 14, textAlign: 'center', marginTop: 6, lineHeight: 20 },
  section: { color: colors.muted, fontSize: 13, fontWeight: '700', marginVertical: 10, letterSpacing: 0.5 },
});
EOF

mkdir -p 'src/screens'
cat << 'EOF' > 'src/screens/SearchScreen.tsx'
import React, { useEffect, useState } from 'react';
import { FlatList, Pressable, StyleSheet, Text, TextInput, View } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import type { NativeStackScreenProps } from '@react-navigation/native-stack';
import { colors, radius } from '../theme';
import type { RootParams } from '../navigation';
import type { SearchHit } from '../types';
import { Empty } from '../components/ui';
import * as ocr from '../services/ocrService';

type Props = NativeStackScreenProps<RootParams, 'Search'>;

export default function SearchScreen({ navigation }: Props): React.JSX.Element {
  const [query, setQuery] = useState('');
  const [hits, setHits] = useState<SearchHit[]>([]);
  const [searched, setSearched] = useState(false);

  useEffect(() => {
    const q = query.trim();
    if (!q) {
      setHits([]);
      setSearched(false);
      return;
    }
    const timer = setTimeout(async () => {
      setHits(await ocr.searchAllDocuments(q));
      setSearched(true);
    }, 250);
    return () => clearTimeout(timer);
  }, [query]);

  return (
    <View style={styles.root}>
      <View style={styles.box}>
        <Ionicons name="search" size={18} color={colors.muted} />
        <TextInput
          style={styles.input}
          autoFocus
          placeholder="Search words inside your scans"
          placeholderTextColor={colors.muted}
          value={query}
          onChangeText={setQuery}
        />
      </View>
      <FlatList
        data={hits}
        keyExtractor={(h) => String(h.pageId)}
        contentContainerStyle={{ padding: 16 }}
        ListEmptyComponent={
          searched ? (
            <Empty icon="search-outline" title="No matches" hint="Only pages that have been read with OCR are searchable. Pro Tools → Build the text index reads everything." />
          ) : (
            <Empty icon="text-outline" title="Search every document" hint="Type a word or several words. Results come from the offline OCR index on this device." />
          )
        }
        renderItem={({ item }) => (
          <Pressable style={styles.hit} onPress={() => navigation.navigate('Document', { docId: item.docId })}>
            <Text style={styles.hitTitle}>
              {item.docTitle} · page {item.pageNo}
            </Text>
            <Text style={styles.hitSnippet} numberOfLines={3}>
              {item.snippet}
            </Text>
          </Pressable>
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  box: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: colors.surface,
    margin: 16,
    marginBottom: 0,
    paddingHorizontal: 12,
    borderRadius: radius.md,
    borderWidth: 1,
    borderColor: colors.border,
  },
  input: { flex: 1, color: colors.text, fontSize: 16, paddingVertical: 12, paddingHorizontal: 8 },
  hit: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: 14, marginBottom: 10 },
  hitTitle: { color: colors.primary, fontSize: 14, fontWeight: '700', marginBottom: 4 },
  hitSnippet: { color: colors.text, fontSize: 13.5, lineHeight: 19 },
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
import { Button, Chip, ScreenHeader, formatDate } from '../components/ui';
import * as storage from '../services/storageService';
import { setQuality } from '../services/pixelEngine';
import { confirmAsync } from '../components/Dialogs';

const fmtBytes = (n: number): string =>
  n > 1_000_000 ? `${(n / 1_000_000).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1000))} KB`;

export default function SettingsScreen(): React.JSX.Element {
  const [pageSize, setPageSize] = useState<PageSize>('a4');
  const [autoOcr, setAutoOcr] = useState(true);
  const [quality, setQualityState] = useState('high');
  const [usage, setUsage] = useState<number | null>(null);
  const [history, setHistory] = useState<HistoryRecord[]>([]);

  const load = useCallback(async () => {
    setPageSize((await storage.getSetting('pageSize', 'a4')) as PageSize);
    setAutoOcr((await storage.getSetting('autoOcr', '1')) === '1');
    setQualityState(await storage.getSetting('quality', 'high'));
    setHistory(await storage.listHistory(25));
    setUsage(await storage.getStorageUsage());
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
  return storage.searchOcr(query);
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
import { PDFDocument } from 'pdf-lib';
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

export function safeName(name: string, fallback = 'Scan'): string {
  return name.replace(/[\\/:*?"<>|#&'()]+/g, '').trim() || fallback;
}

async function writePdf(pdf: PDFDocument, name: string): Promise<string> {
  await ensureDir(EXPORT_DIR);
  const b64 = await pdf.saveAsBase64();
  return base64ToFile(b64, `${EXPORT_DIR}${safeName(name)}.pdf`);
}

/** Builds a multi-page PDF. A4 / Letter pages pick portrait or landscape per image; Auto fits each page to its image. */
export async function buildPdf(pages: PdfPageInput[], size: PageSize, title: string): Promise<string> {
  if (!pages.length) throw new Error('There are no pages to export.');
  const pdf = await PDFDocument.create();
  pdf.setTitle(title);
  pdf.setProducer('OpenScan Pro');
  pdf.setCreator('OpenScan Pro');
  for (const p of pages) {
    const b64 = await fileToBase64(p.uri);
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
    if (size === 'auto') {
      pw = A4[0];
      ph = (A4[0] * ih) / iw;
    } else {
      const base = size === 'a4' ? A4 : LETTER;
      const landscape = iw > ih;
      pw = landscape ? base[1] : base[0];
      ph = landscape ? base[0] : base[1];
    }
    const margin = size === 'auto' ? 0 : 12;
    const s = Math.min((pw - margin * 2) / iw, (ph - margin * 2) / ih);
    const dw = iw * s;
    const dh = ih * s;
    const page = pdf.addPage([pw, ph]);
    page.drawImage(img, { x: (pw - dw) / 2, y: (ph - dh) / 2, width: dw, height: dh });
  }
  return writePdf(pdf, title);
}

export async function exportDocumentPdf(docId: number, sizeOverride?: PageSize): Promise<string> {
  const doc = await storage.getDocument(docId);
  if (!doc) throw new Error('Document not found');
  const pages = await storage.listPages(docId);
  const uri = await buildPdf(
    pages.map((p) => ({ uri: p.uri, width: p.width, height: p.height })),
    sizeOverride ?? doc.pageSize,
    doc.title,
  );
  await storage.logHistory(docId, doc.title, 'export-pdf', `${pages.length} page(s), ${(sizeOverride ?? doc.pageSize).toUpperCase()}`);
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
import type { Corners, FilterPreset, Point } from '../types';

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

/** Returns a new raster with the preset + brightness/contrast (-100..100) applied. */
export function applyFilter(src: Raster, preset: FilterPreset, brightness = 0, contrast = 0): Raster {
  const out = new Uint8Array(src.data);
  if (preset === 'original' && !brightness && !contrast) {
    return { width: src.width, height: src.height, data: out };
  }
  const lut = buildLut(brightness, contrast);
  const w = src.width;
  const needIllum = preset === 'magic' || preset === 'bw';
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
import type { Rect } from '../types';
import {
  TMP_DIR,
  base64ToFile,
  drawImage,
  ensureDir,
  fileToBase64,
  fillRect,
  getImageSize,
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
EOF

mkdir -p 'src/services'
cat << 'EOF' > 'src/services/scannerService.ts'
/**
 * Capture + geometry:
 *  - camera capture with automatic edge detection (Google ML Kit document scanner, on-device)
 *  - fallback: system camera + our own JS edge detector when Play Services are missing
 *  - gallery import
 *  - manual 4-point perspective crop
 *  - batch multi-page scanning
 */
import DocumentScanner, { ScanDocumentResponseStatus } from 'react-native-document-scanner-plugin';
import * as ImagePicker from 'expo-image-picker';
import { Alert } from 'react-native';
import type { Corners } from '../types';
import {
  detectCornersFromRaster,
  fullFrameCorners,
  isFullFrame,
  loadRaster,
  normalizeImage,
  processingEdge,
  saveRaster,
  warpToRect,
} from './pixelEngine';

export interface ScanResult {
  uris: string[];
  /** True when the scanner already cropped / de-skewed the images. */
  alreadyCropped: boolean;
}

export const DEFAULT_CORNERS = (): Corners => fullFrameCorners(0.04);

function confirmAsync(title: string, message: string, yes: string, no: string): Promise<boolean> {
  return new Promise((resolve) => {
    Alert.alert(
      title,
      message,
      [
        { text: no, style: 'cancel', onPress: () => resolve(false) },
        { text: yes, onPress: () => resolve(true) },
      ],
      { cancelable: false },
    );
  });
}

async function captureBatchWithSystemCamera(maxPages: number): Promise<string[]> {
  const perm = await ImagePicker.requestCameraPermissionsAsync();
  if (!perm.granted) throw new Error('Camera permission was denied.');
  const out: string[] = [];
  while (out.length < maxPages) {
    const shot = await ImagePicker.launchCameraAsync({ quality: 1 });
    if (shot.canceled || !shot.assets?.length) break;
    out.push(shot.assets[0].uri);
    const more = await confirmAsync('Page captured', `${out.length} page(s) so far. Scan another page?`, 'Scan next', 'Done');
    if (!more) break;
  }
  return out;
}

/**
 * Opens the native scanner: live auto edge detection, auto-capture, per-page adjust and
 * multi-page batch capture. Returns cropped page images.
 */
export async function scanWithCamera(maxPages = 50): Promise<ScanResult> {
  try {
    const res = await DocumentScanner.scanDocument({
      maxNumDocuments: maxPages,
      croppedImageQuality: 100,
    });
    if (res.status === ScanDocumentResponseStatus.Cancel || !res.scannedImages?.length) {
      return { uris: [], alreadyCropped: true };
    }
    return { uris: res.scannedImages, alreadyCropped: true };
  } catch {
    // ML Kit scanner unavailable (no Google Play services, etc.): use the plain camera and
    // run our own edge detection + perspective crop afterwards.
    return { uris: await captureBatchWithSystemCamera(maxPages), alreadyCropped: false };
  }
}

export async function importFromGallery(limit = 50): Promise<ScanResult> {
  const res = await ImagePicker.launchImageLibraryAsync({
    allowsMultipleSelection: true,
    selectionLimit: limit,
    quality: 1,
  });
  if (res.canceled) return { uris: [], alreadyCropped: false };
  return { uris: res.assets.map((a) => a.uri), alreadyCropped: false };
}

/** Auto-detects the document quad in an image (fast: works on a 360px proxy). */
export async function autoDetectCorners(uri: string): Promise<Corners> {
  const small = await loadRaster(uri, 360);
  return detectCornersFromRaster(small);
}

/** Warps the quad (normalised corners) into an upright rectangle and returns a JPEG file uri. */
export async function perspectiveCrop(uri: string, corners: Corners): Promise<string> {
  const src = await loadRaster(uri, processingEdge() * 2);
  const out = warpToRect(src, corners, processingEdge());
  return saveRaster(out, 'crop');
}

export { isFullFrame };

/**
 * Grabs one finished page (used by ID card / book tools). Camera pages come out cropped by the
 * scanner; gallery pages get auto edge detection + perspective crop.
 */
export async function acquireSinglePage(source: 'camera' | 'gallery'): Promise<string | null> {
  if (source === 'camera') {
    const res = await scanWithCamera(1);
    if (!res.uris.length) return null;
    const first = await normalizeImage(res.uris[0]);
    if (res.alreadyCropped) return first.uri;
    const corners = await autoDetectCorners(first.uri);
    return perspectiveCrop(first.uri, corners);
  }
  const res = await importFromGallery(1);
  if (!res.uris.length) return null;
  const first = await normalizeImage(res.uris[0]);
  const corners = await autoDetectCorners(first.uri);
  return perspectiveCrop(first.uri, corners);
}

/** Picks one raw (uncropped) image, used for splitting a book spread photo. */
export async function acquireRawImage(source: 'camera' | 'gallery'): Promise<string | null> {
  if (source === 'camera') {
    const perm = await ImagePicker.requestCameraPermissionsAsync();
    if (!perm.granted) throw new Error('Camera permission was denied.');
    const shot = await ImagePicker.launchCameraAsync({ quality: 1 });
    if (shot.canceled || !shot.assets?.length) return null;
    return (await normalizeImage(shot.assets[0].uri)).uri;
  }
  const res = await importFromGallery(1);
  if (!res.uris.length) return null;
  return (await normalizeImage(res.uris[0])).uri;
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
  const rows = await db.getAllAsync<{ id: number; name: string; created_at: number; doc_count: number }>(
    `SELECT f.id, f.name, f.created_at,
            (SELECT COUNT(*) FROM documents d WHERE d.folder_id = f.id) AS doc_count
     FROM folders f ORDER BY f.name COLLATE NOCASE`,
  );
  return rows.map((r) => ({ id: r.id, name: r.name, createdAt: r.created_at, docCount: r.doc_count }));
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
}): Promise<DocRecord[]> {
  const db = await getDb();
  const where: string[] = [];
  const params: (string | number)[] = [];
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

export async function searchOcr(query: string): Promise<SearchHit[]> {
  const tokens = tokenize(query);
  if (!tokens.length) return [];
  const db = await getDb();
  const sql = `
    SELECT p.id AS page_id, p.doc_id, p.idx, p.ocr_text, d.title
    FROM pages p JOIN documents d ON d.id = p.doc_id
    WHERE ${tokens.map(() => 'EXISTS (SELECT 1 FROM ocr_tokens t WHERE t.page_id = p.id AND t.token LIKE ?)').join(' AND ')}
    ORDER BY d.updated_at DESC, p.idx LIMIT 100`;
  const rows = await db.getAllAsync<{
    page_id: number;
    doc_id: number;
    idx: number;
    ocr_text: string;
    title: string;
  }>(
    sql,
    tokens.map((t) => `${t.replace(/[%_]/g, '')}%`),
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
EOF

mkdir -p 'src/state'
cat << 'EOF' > 'src/state/draftStore.ts'
/**
 * In-memory "draft" of freshly scanned pages (batch mode). Pages stay here while the user
 * reviews / edits them, and are persisted to SQLite only when the document is saved.
 */
import { useSyncExternalStore } from 'react';
import type { Corners, FilterPreset } from '../types';
import { autoDetectCorners } from '../services/scannerService';
import { renderPage } from '../services/filterService';
import { isFullFrame, normalizeImage, uid } from '../services/pixelEngine';

export interface DraftPage {
  key: string;
  originalUri: string;
  uri: string;
  width: number;
  height: number;
  corners: Corners | null;
  rotation: number;
  filter: FilterPreset;
  brightness: number;
  contrast: number;
}

interface DraftState {
  pages: DraftPage[];
  /** When set, saving appends to this existing document instead of creating a new one. */
  targetDocId: number | null;
}

let state: DraftState = { pages: [], targetDocId: null };
const listeners = new Set<() => void>();

function commit(next: Partial<DraftState>): void {
  state = { ...state, ...next };
  listeners.forEach((l) => l());
}

const subscribe = (l: () => void): (() => void) => {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
};
const getSnapshot = (): DraftState => state;

export function useDraft(): DraftState {
  return useSyncExternalStore(subscribe, getSnapshot);
}

export const draft = {
  get: getSnapshot,

  setTarget(docId: number | null): void {
    commit({ targetDocId: docId });
  },

  clear(): void {
    commit({ pages: [], targetDocId: null });
  },

  /**
   * Imports raw images as draft pages. `autoCrop` runs edge detection + perspective crop
   * (gallery imports / fallback camera); scanner output is already cropped.
   * Returns how many images failed to import.
   */
  async addImages(
    uris: string[],
    opts: { autoCrop: boolean; filter?: FilterPreset },
    onProgress?: (done: number, total: number) => void,
  ): Promise<number> {
    let failed = 0;
    onProgress?.(0, uris.length);
    for (let i = 0; i < uris.length; i++) {
      try {
        const norm = await normalizeImage(uris[i]);
        let corners: Corners | null = null;
        if (opts.autoCrop) {
          const c = await autoDetectCorners(norm.uri);
          corners = isFullFrame(c) ? null : c;
        }
        const filter = opts.filter ?? 'original';
        const spec = {
          originalUri: norm.uri,
          corners,
          rotation: 0,
          filter,
          brightness: 0,
          contrast: 0,
        };
        const out = await renderPage(spec);
        const page: DraftPage = { key: uid(), ...spec, uri: out.uri, width: out.width, height: out.height };
        commit({ pages: [...state.pages, page] });
      } catch {
        failed++;
      }
      onProgress?.(i + 1, uris.length);
    }
    return failed;
  },

  /** Adds an already-final page image (ID card / book layouts). */
  async addBuiltPage(uri: string): Promise<void> {
    const norm = await normalizeImage(uri);
    const page: DraftPage = {
      key: uid(),
      originalUri: norm.uri,
      uri: norm.uri,
      width: norm.width,
      height: norm.height,
      corners: null,
      rotation: 0,
      filter: 'original',
      brightness: 0,
      contrast: 0,
    };
    commit({ pages: [...state.pages, page] });
  },

  update(key: string, patch: Partial<DraftPage>): void {
    commit({ pages: state.pages.map((p) => (p.key === key ? { ...p, ...patch } : p)) });
  },

  remove(key: string): void {
    commit({ pages: state.pages.filter((p) => p.key !== key) });
  },

  move(key: string, dir: -1 | 1): void {
    const pages = [...state.pages];
    const i = pages.findIndex((p) => p.key === key);
    const j = i + dir;
    if (i < 0 || j < 0 || j >= pages.length) return;
    [pages[i], pages[j]] = [pages[j], pages[i]];
    commit({ pages });
  },
};
EOF

mkdir -p 'src'
cat << 'EOF' > 'src/theme.ts'
export const colors = {
  bg: '#0B0D10',
  surface: '#14181E',
  surface2: '#1C222B',
  border: '#262E39',
  primary: '#4C8DFF',
  primarySoft: 'rgba(76,141,255,0.16)',
  accent: '#2DD4BF',
  text: '#E8EDF2',
  muted: '#8A94A3',
  danger: '#FF5C6C',
  success: '#34D399',
  warn: '#FBBF24',
};

export const radius = { sm: 8, md: 14, lg: 22 };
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

export type FilterPreset = 'original' | 'magic' | 'bw' | 'gray' | 'lighten';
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
EOF

mkdir -p 'src/types'
cat << 'EOF' > 'src/types/modules.d.ts'
declare module 'upng-js';
EOF

cat << 'EOF' > 'tsconfig.json'
{
  "extends": "expo/tsconfig.base",
  "compilerOptions": {
    "strict": true,
    "skipLibCheck": true
  },
  "include": ["**/*.ts", "**/*.tsx"],
  "exclude": ["node_modules", "android", "ios"]
}
EOF

echo
echo "Done. Next steps:"
echo "  cd $ROOT"
echo "  git init && git add . && git commit -m 'OpenScan Pro' && git branch -M main"
echo "  git remote add origin <your-repo-url> && git push -u origin main"
echo "Pushing to main triggers .github/workflows/build-apk.yml and uploads app-debug.apk as an Actions artifact."
