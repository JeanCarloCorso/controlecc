"use client";

import React, { ChangeEvent, useRef, useState } from "react";
import { Files, FolderOpen, ShieldCheck, TriangleAlert } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { InlineFeedback } from "@/components/inline-feedback";
import { LoadingSpinner } from "@/components/ui/loader";
import { calculatePdfHash } from "@/lib/utils";
import { DuplicatePdfGroup, groupDuplicatePdfs, isPdfFileName, PdfFingerprint } from "@/lib/pdf-duplicates";

interface AnalysisResult {
  directoryName: string;
  totalFileCount: number;
  pdfCount: number;
  groups: DuplicatePdfGroup[];
  invalidFiles: InvalidFile[];
}

interface InvalidFile {
  name: string;
  relativePath: string;
  reason: string;
}

function formatFileSize(size: number) {
  if (size < 1024) return `${size} B`;
  if (size < 1024 * 1024) return `${(size / 1024).toLocaleString("pt-BR", { maximumFractionDigits: 1 })} KB`;
  return `${(size / (1024 * 1024)).toLocaleString("pt-BR", { maximumFractionDigits: 1 })} MB`;
}

async function hasPdfSignature(file: File) {
  const signatureBytes = new Uint8Array(await file.slice(0, 5).arrayBuffer());
  return String.fromCharCode(...signatureBytes) === "%PDF-";
}

export default function PdfDuplicateChecker() {
  const inputRef = useRef<HTMLInputElement | null>(null);
  const [scanning, setScanning] = useState(false);
  const [progress, setProgress] = useState({ current: 0, total: 0 });
  const [result, setResult] = useState<AnalysisResult | null>(null);
  const [unexpectedError, setUnexpectedError] = useState(false);

  async function analyzeDirectory(event: ChangeEvent<HTMLInputElement>) {
    const selectedFiles = Array.from(event.target.files || []);
    const pdfFiles = selectedFiles.filter((file) => isPdfFileName(file.name));
    const firstRelativePath = selectedFiles[0]?.webkitRelativePath || "";
    const directoryName = firstRelativePath.split("/")[0] || "Pasta selecionada";

    setUnexpectedError(false);
    setResult(null);
    setProgress({ current: 0, total: pdfFiles.length });

    const invalidFiles: InvalidFile[] = selectedFiles
      .filter((file) => !isPdfFileName(file.name))
      .map((file) => ({
        name: file.name,
        relativePath: file.webkitRelativePath || file.name,
        reason: "Extensão diferente de .pdf",
      }));

    if (pdfFiles.length === 0) {
      setResult({
        directoryName,
        totalFileCount: selectedFiles.length,
        pdfCount: 0,
        groups: [],
        invalidFiles,
      });
      if (inputRef.current) inputRef.current.value = "";
      return;
    }

    setScanning(true);
    const fingerprints: PdfFingerprint[] = [];

    try {
      for (let index = 0; index < pdfFiles.length; index += 1) {
        const file = pdfFiles[index];
        const relativePath = file.webkitRelativePath || file.name;

        try {
          if (!file.size || !(await hasPdfSignature(file))) {
            invalidFiles.push({
              name: file.name,
              relativePath,
              reason: "PDF vazio ou sem assinatura válida",
            });
          } else {
            fingerprints.push({
              name: file.name,
              relativePath,
              size: file.size,
              hash: await calculatePdfHash(file),
            });
          }
        } catch {
          invalidFiles.push({
            name: file.name,
            relativePath,
            reason: "Não foi possível ler o arquivo",
          });
        }

        setProgress({ current: index + 1, total: pdfFiles.length });
      }

      setResult({
        directoryName,
        totalFileCount: selectedFiles.length,
        pdfCount: fingerprints.length,
        groups: groupDuplicatePdfs(fingerprints),
        invalidFiles,
      });
    } catch (error) {
      console.error("Erro ao analisar a pasta de PDFs:", error);
      setUnexpectedError(true);
    } finally {
      setScanning(false);
      if (inputRef.current) inputRef.current.value = "";
    }
  }

  const duplicateFileCount = result?.groups.reduce((total, group) => total + group.files.length, 0) || 0;

  return (
    <div className="space-y-5 pt-4">
      <Card>
        <CardHeader>
          <div className="flex items-start gap-3">
            <span className="mt-0.5 flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-[#edf5ff] text-[#1351b4]" aria-hidden="true">
              <FolderOpen size={22} />
            </span>
            <div>
              <CardTitle as="h2">Selecionar pasta para análise</CardTitle>
              <CardDescription className="mt-2">
                Selecione uma pasta do computador. A análise acontece somente neste navegador e os arquivos não são enviados ao sistema.
              </CardDescription>
            </div>
          </div>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="rounded-sm border border-[#d8d8d8] bg-[#f8f8f8] p-4 text-sm text-[#555555]">
            <p className="flex items-center gap-2 font-semibold text-[#333333]"><ShieldCheck size={18} aria-hidden="true" /> Como a comparação funciona</p>
            <p className="mt-1">O conteúdo binário completo de cada PDF é comparado por uma impressão digital SHA-256. Nomes diferentes não interferem no resultado.</p>
          </div>

          <div>
            <Input
              ref={(element) => {
                inputRef.current = element;
                if (element) element.setAttribute("webkitdirectory", "");
              }}
              type="file"
              multiple
              disabled={scanning}
              onChange={analyzeDirectory}
              aria-label="Selecionar pasta com arquivos PDF"
              className="sr-only"
            />
            <Button type="button" onClick={() => inputRef.current?.click()} disabled={scanning}>
              {scanning ? <LoadingSpinner className="mr-2" /> : <FolderOpen className="mr-2" size={18} aria-hidden="true" />}
              {scanning ? `Analisando ${progress.current} de ${progress.total} PDFs…` : "Selecionar pasta"}
            </Button>
          </div>
        </CardContent>
      </Card>

      {unexpectedError ? (
        <InlineFeedback variant="error" title="Não foi possível concluir a análise" description="Selecione a pasta novamente. Se o problema continuar, verifique se os arquivos podem ser abertos." />
      ) : null}

      {result ? (
        <section aria-live="polite" className="space-y-4">
          <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
            <Card><CardContent className="p-4 md:p-5"><p className="text-sm text-[#555555]">Pasta analisada</p><p className="mt-1 truncate font-semibold text-[#333333]" title={result.directoryName}>{result.directoryName}</p></CardContent></Card>
            <Card><CardContent className="p-4 md:p-5"><p className="text-sm text-[#555555]">Total de arquivos</p><p className="mt-1 text-2xl font-semibold text-[#333333]">{result.totalFileCount}</p></CardContent></Card>
            <Card><CardContent className="p-4 md:p-5"><p className="text-sm text-[#555555]">PDFs válidos</p><p className="mt-1 text-2xl font-semibold text-[#333333]">{result.pdfCount}</p></CardContent></Card>
            <Card><CardContent className="p-4 md:p-5"><p className="text-sm text-[#555555]">Arquivos inválidos</p><p className="mt-1 text-2xl font-semibold text-[#b50909]">{result.invalidFiles.length}</p></CardContent></Card>
            <Card><CardContent className="p-4 md:p-5"><p className="text-sm text-[#555555]">Arquivos repetidos</p><p className="mt-1 text-2xl font-semibold text-[#333333]">{duplicateFileCount}</p></CardContent></Card>
          </div>

          {result.pdfCount === 0 ? (
            <InlineFeedback title="Nenhum PDF válido encontrado" description="A pasta selecionada não contém arquivos PDF válidos para comparação." />
          ) : result.groups.length === 0 ? (
            <InlineFeedback variant="success" title="Nenhum conteúdo repetido encontrado" description={`Os ${result.pdfCount} PDFs válidos possuem conteúdos diferentes.`} />
          ) : (
            <div className="space-y-3">
              <div className="flex items-center gap-2 text-[#333333]">
                <Files size={20} aria-hidden="true" />
                <h2 className="text-xl font-semibold">{result.groups.length} {result.groups.length === 1 ? "grupo duplicado" : "grupos duplicados"}</h2>
              </div>
              {result.groups.map((group, groupIndex) => (
                <Card key={group.hash} className="overflow-hidden">
                  <CardHeader className="border-b border-[#dddddd] bg-[#fff8e8] p-4 md:p-5">
                    <CardTitle as="h3" className="flex items-center gap-2 text-lg"><TriangleAlert className="text-[#a05a00]" size={20} aria-hidden="true" /> Grupo {groupIndex + 1}: {group.files.length} arquivos idênticos</CardTitle>
                  </CardHeader>
                  <CardContent className="divide-y divide-[#e6e6e6] p-0 md:p-0">
                    {group.files.map((file) => (
                      <div key={file.relativePath} className="flex flex-col gap-1 px-4 py-3 sm:flex-row sm:items-center sm:justify-between md:px-5">
                        <div className="min-w-0">
                          <p className="truncate font-semibold text-[#333333]" title={file.name}>{file.name}</p>
                          <p className="break-all text-sm text-[#666666]">{file.relativePath}</p>
                        </div>
                        <span className="shrink-0 text-sm text-[#555555]">{formatFileSize(file.size)}</span>
                      </div>
                    ))}
                  </CardContent>
                </Card>
              ))}
            </div>
          )}

          {result.invalidFiles.length > 0 ? (
            <Card className="overflow-hidden">
              <CardHeader className="border-b border-[#e5b8b8] bg-[#fff4f4] p-4 md:p-5">
                <CardTitle as="h2" className="flex items-center gap-2 text-lg text-[#8b0000]">
                  <TriangleAlert size={20} aria-hidden="true" />
                  {result.invalidFiles.length} {result.invalidFiles.length === 1 ? "arquivo inválido" : "arquivos inválidos"}
                </CardTitle>
                <CardDescription>Estes arquivos não foram incluídos na comparação de PDFs.</CardDescription>
              </CardHeader>
              <CardContent className="divide-y divide-[#e6e6e6] p-0 md:p-0">
                {result.invalidFiles.map((file) => (
                  <div key={file.relativePath} className="flex flex-col gap-1 px-4 py-3 sm:flex-row sm:items-center sm:justify-between md:px-5">
                    <div className="min-w-0">
                      <p className="truncate font-semibold text-[#333333]" title={file.name}>{file.name}</p>
                      <p className="break-all text-sm text-[#666666]">{file.relativePath}</p>
                    </div>
                    <span className="shrink-0 text-sm font-medium text-[#8b0000]">{file.reason}</span>
                  </div>
                ))}
              </CardContent>
            </Card>
          ) : null}
        </section>
      ) : null}
    </div>
  );
}
