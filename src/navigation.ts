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
