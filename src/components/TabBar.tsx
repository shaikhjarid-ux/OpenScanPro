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
