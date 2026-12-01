"use client";

import PdfDuplicateChecker from "@/components/pdf-duplicate-checker";
import { PageHeader } from "@/components/page-header";
import ResponsiveMenu from "@/components/responsive-menu";
import withAuthorization from "@/components/with-authorization";

function LocalPdfValidationPage() {
  return (
    <div>
      <ResponsiveMenu />
      <main id="main-content" className="container py-8 md:py-10">
        <PageHeader
          eyebrow="Administração"
          title="Validar PDFs localmente"
          description="Analise os PDFs de uma pasta do computador e identifique arquivos com conteúdo idêntico."
        />
        <PdfDuplicateChecker />
      </main>
    </div>
  );
}

export default withAuthorization(LocalPdfValidationPage, ["admin"]);
