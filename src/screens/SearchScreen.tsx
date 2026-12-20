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
