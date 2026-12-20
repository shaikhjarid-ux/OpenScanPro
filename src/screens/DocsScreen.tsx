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
