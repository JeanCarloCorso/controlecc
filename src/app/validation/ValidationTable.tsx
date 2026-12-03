import React from "react";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { FileBadge, FileDownIcon, ArchiveIcon } from "lucide-react";
import {
  Tooltip,
  TooltipContent,
  TooltipTrigger,
} from "@/components/ui/tooltip";
import { LoadingSpinner } from "@/components/ui/loader";
import { StatusBadge } from "@/components/status-badge";
import { EmptyState } from "@/components/empty-state";
import { Checkbox } from "@/components/ui/checkbox";

interface ValidationTableProps {
  filteredFilesList: any[];
  loading: boolean;
  downloadLoadingFiles: Record<string, boolean>;
  setDrawerVisibleView: (v: boolean) => void;
  setPdfPath: (v: string) => void;
  setPdfLoading: (v: boolean) => void;
  setCurrentFile: (v: any) => void;
  setFormValidation: (v: any) => void;
  handleOpenPdf: (path: string, uid: string) => void;
  setShowArchiveDialog: (v: boolean) => void;
  selectedFileIds: Set<string>;
  setFileSelected: (fileId: string, selected: boolean) => void;
  setAllVisibleSelected: (selected: boolean) => void;
  statuses: Record<string, string>;
}

const ValidationTable: React.FC<ValidationTableProps> = ({
  filteredFilesList,
  loading,
  downloadLoadingFiles,
  setDrawerVisibleView,
  setPdfPath,
  setPdfLoading,
  setCurrentFile,
  setFormValidation,
  handleOpenPdf,
  setShowArchiveDialog,
  selectedFileIds,
  setFileSelected,
  setAllVisibleSelected,
  statuses,
}) => {
  const archivableFiles = filteredFilesList.filter(
    (file: any) =>
      !file.archived && ["approved", "rejected"].includes(file.status)
  );
  const selectedVisibleCount = archivableFiles.filter((file: any) =>
    selectedFileIds.has(file.uid)
  ).length;
  const allVisibleSelected =
    archivableFiles.length > 0 &&
    selectedVisibleCount === archivableFiles.length;

  return (
    <Table>
      <TableHeader>
        <TableRow>
          <TableHead className="w-[44px]">
            <Checkbox
              aria-label="Selecionar todas as atividades que podem ser arquivadas"
              checked={
                allVisibleSelected
                  ? true
                  : selectedVisibleCount > 0
                  ? "indeterminate"
                  : false
              }
              disabled={archivableFiles.length === 0}
              onCheckedChange={(checked) =>
                setAllVisibleSelected(checked === true)
              }
            />
          </TableHead>
          <TableHead>Aluno</TableHead>
          <TableHead>Descrição</TableHead>
          <TableHead>Data de envio</TableHead>
          <TableHead>Carga horária</TableHead>
          <TableHead>Status</TableHead>
          <TableHead className="w-[100px]">Ações</TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {loading ? (
          <TableRow>
            <TableCell colSpan={7} data-table-state className="py-10 text-center">
              <div className="flex w-full items-center justify-center gap-3" aria-live="polite">
                <LoadingSpinner /> Carregando atividades…
              </div>
            </TableCell>
          </TableRow>
        ) : filteredFilesList.length > 0 ? (
          filteredFilesList.map((file: any) => (
            <TableRow key={file.uid}>
              <TableCell data-label="Selecionar">
                <Checkbox
                  aria-label={`Selecionar atividade de ${file.user.fullname}`}
                  checked={selectedFileIds.has(file.uid)}
                  disabled={
                    file.archived ||
                    !["approved", "rejected"].includes(file.status)
                  }
                  onCheckedChange={(checked) =>
                    setFileSelected(file.uid, checked === true)
                  }
                />
              </TableCell>
              <TableCell data-label="Aluno">{file.user.fullname}</TableCell>
              <TableCell data-label="Descrição">{file.description}</TableCell>
              <TableCell data-label="Envio" className="font-medium">
                {file.createdAt && typeof file.createdAt.seconds === "number"
                  ? new Date(
                      file.createdAt.seconds * 1000 +
                        (file.createdAt.nanoseconds
                          ? file.createdAt.nanoseconds / 1000000
                          : 0)
                    ).toLocaleString("pt-BR")
                  : "Data não disponível"}
              </TableCell>
              <TableCell data-label="Carga horária">{file.workload}h</TableCell>
              <TableCell data-label="Status">
                <div className="flex items-center gap-2">
                  <StatusBadge status={file.archived ? "archived" : file.status} />
                </div>
              </TableCell>
              <TableCell data-label="Ações">
                <div className="flex items-center gap-1">
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button
                      aria-label={`Validar arquivo de ${file.user.fullname}`}
                      variant={"ghost"}
                      onClick={() => {
                        setDrawerVisibleView(true);
                        setPdfPath(file.pathFile);
                        setPdfLoading(true);
                        setCurrentFile(file);
                        setFormValidation({
                          status: file.status,
                          workload: file.workload,
                          observation: file.observation || "",
                        });
                      }}
                    >
                      <FileBadge size={18} />
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>Validar arquivo</TooltipContent>
                </Tooltip>
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button
                      aria-label={`Baixar arquivo de ${file.user.fullname}`}
                      variant={"ghost"}
                      disabled={downloadLoadingFiles[file.uid] || false}
                      onClick={() => {
                        setCurrentFile(file);
                        handleOpenPdf(file.pathFile, file.uid);
                      }}
                    >
                      {downloadLoadingFiles[file.uid] ? (
                        <LoadingSpinner className="bg-dark" />
                      ) : (
                        <FileDownIcon size={18} />
                      )}
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>Baixar arquivo</TooltipContent>
                </Tooltip>
                <Tooltip>
                  <TooltipTrigger asChild>
                    <Button
                      aria-label={`Arquivar arquivo de ${file.user.fullname}`}
                      variant="ghost"
                      disabled={
                        !["approved", "rejected"].includes(file.status) ||
                        file.archived
                      }
                      onClick={() => {
                        if (
                          !["approved", "rejected"].includes(file.status) ||
                          file.archived
                        )
                          return;
                        setCurrentFile(file);
                        setShowArchiveDialog(true);
                      }}
                    >
                      <ArchiveIcon
                        size={18}
                        aria-hidden="true"
                      />
                    </Button>
                  </TooltipTrigger>
                  <TooltipContent>
                    {file.status === "pending" && !file.archived
                      ? "Atividade ainda pendente"
                      : file.archived
                      ? "Arquivo já arquivado"
                      : "Arquivar arquivo"}
                  </TooltipContent>
                </Tooltip>
                </div>
              </TableCell>
            </TableRow>
          ))
        ) : (
          <TableRow>
            <TableCell colSpan={7} data-table-state className="p-0"><EmptyState title="Nenhuma atividade encontrada" description="Revise os filtros aplicados ou aguarde novos envios dos estudantes." /></TableCell>
          </TableRow>
        )}
      </TableBody>
    </Table>
  );
};

export default React.memo(ValidationTable);
