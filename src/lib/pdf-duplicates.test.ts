import assert from "node:assert/strict";
import test from "node:test";
import { groupDuplicatePdfs, isPdfFileName, PdfFingerprint } from "./pdf-duplicates";

const pdf = (relativePath: string, hash: string): PdfFingerprint => ({
  name: relativePath.split("/").at(-1) || relativePath,
  relativePath,
  size: 123,
  hash,
});

test("identifica extensão PDF sem diferenciar maiúsculas e minúsculas", () => {
  assert.equal(isPdfFileName("certificado.pdf"), true);
  assert.equal(isPdfFileName("CERTIFICADO.PDF"), true);
  assert.equal(isPdfFileName("certificado.pdf.exe"), false);
});

test("agrupa somente PDFs com o mesmo conteúdo e preserva os diferentes", () => {
  const groups = groupDuplicatePdfs([
    pdf("Documentos/pdf02.pdf", "conteudo-a"),
    pdf("Documentos/outro.pdf", "conteudo-b"),
    pdf("Documentos/pdf01.pdf", "conteudo-a"),
    pdf("Documentos/pdf03.pdf", "conteudo-c"),
  ]);

  assert.equal(groups.length, 1);
  assert.equal(groups[0].hash, "conteudo-a");
  assert.deepEqual(groups[0].files.map((file) => file.name), ["pdf01.pdf", "pdf02.pdf"]);
});

test("retorna todos os grupos de duplicatas", () => {
  const groups = groupDuplicatePdfs([
    pdf("Pasta/a.pdf", "a"),
    pdf("Pasta/b.pdf", "a"),
    pdf("Pasta/c.pdf", "b"),
    pdf("Pasta/subpasta/d.pdf", "b"),
  ]);

  assert.equal(groups.length, 2);
  assert.deepEqual(groups.map((group) => group.files.length), [2, 2]);
});
