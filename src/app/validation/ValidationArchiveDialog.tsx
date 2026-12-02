import React from "react";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";

interface ValidationArchiveDialogProps {
  showArchiveDialog: boolean;
  setShowArchiveDialog: (v: boolean) => void;
  handleArchiveFile: () => void;
  activityCount?: number;
  loading?: boolean;
}

const ValidationArchiveDialog: React.FC<ValidationArchiveDialogProps> = ({
  showArchiveDialog,
  setShowArchiveDialog,
  handleArchiveFile,
  activityCount = 1,
  loading = false,
}) => {
  const isBulkArchive = activityCount > 1;

  return (
    <AlertDialog open={showArchiveDialog}>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>
            {isBulkArchive ? `Arquivar ${activityCount} atividades` : "Arquivar atividade"}
          </AlertDialogTitle>
          <AlertDialogDescription>
            {isBulkArchive ? "As atividades deixarão" : "A atividade deixará"} de aparecer na listagem padrão, mas {isBulkArchive ? "continuarão disponíveis" : "continuará disponível"} nos filtros de arquivadas.
          </AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel disabled={loading} onClick={() => setShowArchiveDialog(false)}>
            Cancelar
          </AlertDialogCancel>
          <AlertDialogAction disabled={loading} className="bg-destructive text-white hover:bg-[#b50909]" onClick={handleArchiveFile}>
            {loading ? "Arquivando…" : "Arquivar"}
          </AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
};

export default React.memo(ValidationArchiveDialog);
