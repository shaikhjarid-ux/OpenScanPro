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
