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
