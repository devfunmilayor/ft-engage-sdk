const BY_EXTENSION: Record<string, string> = {
  pdf: 'application/pdf',
  txt: 'text/plain',
  csv: 'text/csv',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};

/** What the file picker offers: pictures and the documents the chat accepts. */
export const ATTACH_ACCEPT = `image/jpeg,image/png,image/webp,.pdf,.txt,.csv,.docx,.xlsx,.pptx,${Object.values(BY_EXTENSION).join(',')}`;

/** The document type for a file the chat accepts, from its own type or its name, or null when it is not one. */
export const documentMime = (name: string, type: string): string | null => {
  if (Object.values(BY_EXTENSION).includes(type)) return type;
  const dot = name.lastIndexOf('.');
  return dot < 0 ? null : (BY_EXTENSION[name.slice(dot + 1).toLowerCase()] ?? null);
};
