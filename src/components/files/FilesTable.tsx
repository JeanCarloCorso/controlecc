import React from 'react';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { Button } from '@/components/ui/button';
import { FileBadge } from 'lucide-react';
import { LoadingSpinner } from '@/components/ui/loader';
import { Tooltip, TooltipContent, TooltipTrigger } from "@/components/ui/tooltip";
import { StatusBadge } from "@/components/status-badge";
import { EmptyState } from "@/components/empty-state";
import { formatDateOnlyPtBr } from "@/lib/date";


interface FilesTableProps {
  filesList: any[];
  loading: boolean;
  setDrawerVisibleView: (open: boolean) => void;
  setPdfPath: (path: string) => void;
  setPdfLoading: (loading: boolean) => void;
}

const FilesTable: React.FC<FilesTableProps> = ({
  filesList,
  loading,
  setDrawerVisibleView,
  setPdfPath,
  setPdfLoading,
}) => {
  return (
    <Table className="lg:w-full lg:table-fixed">
      <colgroup>
        <col className="lg:w-[14%]" />
        <col className="lg:w-[16%]" />
        <col className="lg:w-[11%]" />
        <col className="lg:w-[14%]" />
        <col className="lg:w-[11%]" />
        <col className="lg:w-[10%]" />
        <col className="lg:w-[16%]" />
        <col className="lg:w-[8%]" />
      </colgroup>
      <TableHeader>
        <TableRow>
          <TableHead className="lg:whitespace-normal">Nome</TableHead>
          <TableHead className="lg:whitespace-normal">Descrição</TableHead>
          <TableHead className="lg:whitespace-normal">Data de realização</TableHead>
          <TableHead className="lg:whitespace-normal">Data de envio</TableHead>
          <TableHead className="lg:whitespace-normal">Carga horária</TableHead>
          <TableHead className="lg:whitespace-normal">Status</TableHead>
          <TableHead className="lg:whitespace-normal">Observação do avaliador</TableHead>
          <TableHead className="lg:whitespace-normal">Arquivo</TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {loading ? (
            <TableRow>
              <TableCell colSpan={8} data-table-state className="py-10 text-center">
                <div className="flex items-center justify-center gap-3" aria-live="polite"><LoadingSpinner /> Carregando atividades…</div>
              </TableCell>
            </TableRow>
          ) : filesList.length > 0 ? (
            filesList?.map((file: any) => (
              <TableRow key={file.pathFile}>
                <TableCell data-label="Nome" className="break-words whitespace-normal">{file.name ?? 'Sem nome'}</TableCell>
                <TableCell data-label="Descrição" className="break-words whitespace-normal">{file.description ?? 'Sem Descrição'}</TableCell>
                <TableCell data-label="Realização">{formatDateOnlyPtBr(file.completionDate)}</TableCell>
                <TableCell data-label="Envio" className="font-medium">{file.createdAt?.seconds ? new Date(file.createdAt.seconds * 1000 + (file.createdAt.nanoseconds || 0) / 1000000).toLocaleString("pt-BR") : "Não informada"}</TableCell>
                <TableCell data-label="Carga horária">{file.workload}h</TableCell>
                <TableCell data-label="Status">
                  <StatusBadge status={file.status} />
                </TableCell>
                <TableCell data-label="Observação" className="max-w-xs break-words whitespace-normal">
                  {typeof file.observation === "string" && file.observation.trim()
                    ? file.observation
                    : file.status === "pending"
                      ? "Aguardando avaliação"
                      : "Sem observação"}
                </TableCell>
                <TableCell data-label="Arquivo">
                  <Tooltip>
                    <TooltipTrigger asChild>
                      <Button
                        aria-label={`Visualizar arquivo de ${file.name || "atividade"}`}
                        variant={"ghost"}
                        onClick={() => {
                          setPdfLoading(true);
                          setDrawerVisibleView(true);
                          setPdfPath(file.pathFile)
                        }}
                      >
                        <FileBadge size={18} />
                      </Button>
                    </TooltipTrigger>
                    <TooltipContent>Visualizar arquivo</TooltipContent>
                  </Tooltip>
                </TableCell>
              </TableRow>
            ))
          ) : (
            <TableRow>
              <TableCell colSpan={8} data-table-state className="p-0"><EmptyState title="Nenhuma atividade cadastrada" description="Use o botão “Adicionar atividade” para enviar seu primeiro comprovante." /></TableCell>
            </TableRow>
          )}
      </TableBody>
    </Table>
  );
};

export default FilesTable; 
