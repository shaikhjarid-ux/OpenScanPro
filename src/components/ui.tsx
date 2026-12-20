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
