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
