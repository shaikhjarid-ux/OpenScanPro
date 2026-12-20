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
