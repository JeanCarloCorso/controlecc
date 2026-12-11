# Migração do Firebase para o ControleCC

Script de uso único para migrar Firebase Authentication, Firestore e Storage para o PostgreSQL e MinIO do ControleCC.

O script usa:

- `.env` da raiz da aplicação para PostgreSQL e MinIO;
- `.env.firebase` desta pasta para o projeto Firebase;
- login local do Firebase CLI para acessar a conta Google.

## 1. Instalar as dependências

Na raiz do ControleCC:

```bash
cd /caminho/para/controlecc
npm ci
chmod 700 tools/firebase-migration/migrate-firebase.sh
```

Requer Node.js 20 ou superior.

## 2. Configurar PostgreSQL e MinIO

Confirme que o arquivo `.env` da raiz possui as conexões corretas:

```dotenv
DATABASE_URL=postgresql://usuario:senha@postgres:5432/controlecc
DATABASE_SSL=false

S3_ENDPOINT=http://minio:9000
S3_PUBLIC_ENDPOINT=http://127.0.0.1:9000
S3_REGION=us-east-1
S3_BUCKET=certificados
S3_ACCESS_KEY=usuario-minio
S3_SECRET_KEY=senha-minio
```

Para PostgreSQL ou MinIO remotos, adicione:

```dotenv
MIGRATION_DATABASE_URL=postgresql://usuario:senha@servidor:5432/controlecc
MIGRATION_S3_ENDPOINT=https://endereco-do-minio
```

O banco deve estar com as migrações `001` a `004` aplicadas e o bucket informado em `S3_BUCKET` deve existir.

## 3. Configurar o Firebase

```bash
cd tools/firebase-migration
cp .env.firebase.example .env.firebase
chmod 600 .env.firebase
```

Edite `.env.firebase`:

```dotenv
FIREBASE_PROJECT_ID=projeto-antigo
FIREBASE_STORAGE_BUCKET=projeto-antigo.appspot.com
```

Use o ID e o bucket reais do projeto Firebase.

## 4. Fazer login na conta Google

Em cada computador novo, execute:

```bash
npx firebase-tools login --no-localhost
npx firebase-tools projects:list
```

Entre com uma conta que tenha permissão para exportar Authentication e ler Firestore e Storage.

## 5. Testar sem gravar

Com PostgreSQL e MinIO iniciados:

```bash
cd tools/firebase-migration
./migrate-firebase.sh --dry-run
```

O comando conecta aos serviços, baixa e valida os dados, mas não grava no PostgreSQL nem no MinIO.

Confira as quantidades exibidas no final. Não continue se houver erros ou contagens inesperadas.

## 6. Executar a migração

Antes de executar:

- interrompa novas alterações no Firebase antigo;
- faça backup do PostgreSQL e MinIO;
- confirme novamente os arquivos `.env` e `.env.firebase`.

Execute:

```bash
./migrate-firebase.sh --execute
```

Sem argumentos, o script também executa a migração real:

```bash
./migrate-firebase.sh
```

## 7. Conferir o resultado

Confira as contagens no PostgreSQL:

```sql
SELECT COUNT(*) FROM users;
SELECT COUNT(*) FROM activities;
```

O script migra usuários, atividades e seus PDFs. Coleções `courses` e `eventTypes` e os campos de projeto, tipo de evento e data de realização são ignorados.

Depois:

- abra alguns PDFs no ControleCC;
- confira os arquivos no MinIO;
- teste um usuário e um administrador;
- teste a recuperação de senha.

As senhas do Firebase não são migradas. Os usuários devem usar **Esqueci minha senha** no primeiro acesso.

Mantenha o Firebase ativo até concluir a conferência. Depois da homologação, remova `.env.firebase` e esta pasta de migração.

## Erros comuns

Refazer o login Google:

```bash
npx firebase-tools login --no-localhost --reauth
npx firebase-tools projects:list
```

Usar arquivos de configuração em outros caminhos:

```bash
APP_ENV_FILE=/caminho/app.env \
FIREBASE_ENV_FILE=/caminho/firebase.env \
./migrate-firebase.sh --dry-run
```

Ignorar uma coleção Firestore desconhecida somente depois de analisar seu conteúdo:

```bash
./migrate-firebase.sh --dry-run --allow-unknown-collections
./migrate-firebase.sh --execute --allow-unknown-collections
```
