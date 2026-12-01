export interface PdfFingerprint {
  name: string;
  relativePath: string;
  size: number;
  hash: string;
}

export interface DuplicatePdfGroup {
  hash: string;
  files: PdfFingerprint[];
}

export function isPdfFileName(name: string) {
  return name.toLocaleLowerCase().endsWith(".pdf");
}

export function groupDuplicatePdfs(files: PdfFingerprint[]): DuplicatePdfGroup[] {
  const filesByHash = new Map<string, PdfFingerprint[]>();

  for (const file of files) {
    const group = filesByHash.get(file.hash) || [];
    group.push(file);
    filesByHash.set(file.hash, group);
  }

  return Array.from(filesByHash.entries())
    .filter(([, group]) => group.length > 1)
    .map(([hash, group]) => ({
      hash,
      files: [...group].sort((a, b) => a.relativePath.localeCompare(b.relativePath, "pt-BR")),
    }))
    .sort((a, b) => a.files[0].relativePath.localeCompare(b.files[0].relativePath, "pt-BR"));
}
