#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
APP_ENV="${APP_ENV_FILE:-$APP_DIR/.env}"
FIREBASE_ENV="${FIREBASE_ENV_FILE:-$SCRIPT_DIR/.env.firebase}"
MODE="--execute"
ALLOW_UNKNOWN="false"

usage() {
  cat <<'USAGE'
Uso:
  ./migrate-firebase.sh [--execute] [--allow-unknown-collections]
  ./migrate-firebase.sh --dry-run [--allow-unknown-collections]

Por padrão, o script executa a migração real.

Opções:
  --execute                    migra arquivos e dados (padrão)
  --dry-run                    valida tudo sem gravar no destino
  --allow-unknown-collections  ignora coleções Firestore sem mapeamento
  --help                       mostra esta ajuda

Configuração:
  ../../.env       PostgreSQL e MinIO/S3 da aplicação
  .env.firebase    projeto e bucket Firebase de origem

Sobrescritas opcionais:
  APP_ENV_FILE       caminho para o .env da aplicação
  FIREBASE_ENV_FILE  caminho para o .env do Firebase
USAGE
}

for argument in "$@"; do
  case "$argument" in
    --execute) MODE="--execute" ;;
    --dry-run) MODE="--dry-run" ;;
    --allow-unknown-collections) ALLOW_UNKNOWN="true" ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'ERRO: opção desconhecida: %s\n' "$argument" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ ! -f "$APP_ENV" ]]; then
  printf 'ERRO: .env da aplicação não encontrado em %s\n' "$APP_ENV" >&2
  exit 1
fi
if [[ ! -f "$FIREBASE_ENV" ]]; then
  printf 'ERRO: configuração Firebase não encontrada em %s\n' "$FIREBASE_ENV" >&2
  printf 'Crie o arquivo a partir de: %s/.env.firebase.example\n' "$SCRIPT_DIR" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  printf 'ERRO: Node.js 20 ou superior não foi encontrado.\n' >&2
  exit 1
fi
NODE_MAJOR="$(node -p 'Number(process.versions.node.split(".")[0])')"
if (( NODE_MAJOR < 20 )); then
  printf 'ERRO: Node.js 20 ou superior é obrigatório; versão atual: %s.\n' "$(node --version)" >&2
  exit 1
fi
if ! command -v npm >/dev/null 2>&1; then
  printf 'ERRO: npm não foi encontrado.\n' >&2
  exit 1
fi

# O parser nativo do Node aceita o mesmo formato dotenv usado pela aplicação,
# inclusive valores com espaços que não podem ser carregados com `source`.
FIREBASE_PROJECT_ID="$(node --env-file="$APP_ENV" --env-file="$FIREBASE_ENV" -p 'process.env.FIREBASE_PROJECT_ID || ""')"
if [[ -z "$FIREBASE_PROJECT_ID" ]]; then
  printf 'ERRO: FIREBASE_PROJECT_ID não foi definido em %s.\n' "$FIREBASE_ENV" >&2
  exit 1
fi

cd "$APP_DIR"
if ! node -e "require.resolve('pg'); require.resolve('@aws-sdk/client-s3')" >/dev/null 2>&1; then
  printf 'ERRO: dependências da aplicação ausentes. Execute npm ci em %s.\n' "$APP_DIR" >&2
  exit 1
fi

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/controlecc-firebase-migration.XXXXXX")"
cleanup() {
  rm -rf -- "$TEMP_DIR"
}
trap cleanup EXIT INT TERM
export FIREBASE_AUTH_EXPORT="$TEMP_DIR/firebase-auth-export.json"

printf 'Validando acesso ao projeto Firebase %s...\n' "$FIREBASE_PROJECT_ID"
if command -v firebase >/dev/null 2>&1; then
  FIREBASE_CLI=(firebase)
else
  FIREBASE_CLI=(npx --yes firebase-tools)
fi

"${FIREBASE_CLI[@]}" projects:list >/dev/null
printf 'Exportando Firebase Authentication para uma área temporária...\n'
"${FIREBASE_CLI[@]}" auth:export "$FIREBASE_AUTH_EXPORT" \
  --project "$FIREBASE_PROJECT_ID" \
  --format=json
chmod 600 "$FIREBASE_AUTH_EXPORT"

NODE_ARGUMENTS=("$MODE")
if [[ "$ALLOW_UNKNOWN" == "true" ]]; then
  NODE_ARGUMENTS+=("--allow-unknown-collections")
fi

node --env-file="$APP_ENV" --env-file="$FIREBASE_ENV" --input-type=module - "${NODE_ARGUMENTS[@]}" <<'MIGRATION_NODE'
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import pg from "pg";
import { HeadBucketCommand, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";

const { Pool } = pg;
const KNOWN_COLLECTIONS = new Set(["users", "courses", "eventTypes", "files"]);
const UUID_NAMESPACE = "6ba7b811-9dad-11d1-80b4-00c04fd430c8";
const MIGRATED_PASSWORD_HASH = "$argon2id$v=19$m=65536,p=4,t=3$yVKLU95GHLH767YsMCPN7A$jae+TciAvAkgm6YejIODUi8PN/QuORwLqZbPMEqJJiU";

function options(argv) {
  const args = argv.slice(2);
  const execute = args.includes("--execute");
  const dryRun = args.includes("--dry-run");
  if (execute === dryRun) throw new Error("Informe exatamente um modo de execução");
  return { execute, dryRun, allowUnknown: args.includes("--allow-unknown-collections") };
}

function required(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Variável obrigatória ausente: ${name}`);
  return value;
}

function databaseUrl() {
  if (process.env.MIGRATION_DATABASE_URL) return process.env.MIGRATION_DATABASE_URL;
  const url = new URL(required("DATABASE_URL"));
  if (url.hostname === "postgres") {
    url.hostname = "127.0.0.1";
    if (!url.port) url.port = "5432";
  }
  return url.toString();
}

function s3Endpoint() {
  const configured = process.env.MIGRATION_S3_ENDPOINT || process.env.S3_PUBLIC_ENDPOINT || required("S3_ENDPOINT");
  const url = new URL(configured);
  if (url.hostname === "minio") url.hostname = "127.0.0.1";
  return url.toString().replace(/\/$/, "");
}

function uuidToBytes(uuid) {
  return Buffer.from(uuid.replaceAll("-", ""), "hex");
}

function deterministicUuid(kind, legacyId) {
  const digest = createHash("sha1")
    .update(uuidToBytes(UUID_NAMESPACE))
    .update(`${kind}:${legacyId}`, "utf8")
    .digest()
    .subarray(0, 16);
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = digest.toString("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

function asDate(value, fallback = new Date()) {
  if (!value) return fallback;
  if (typeof value.seconds === "number") return new Date(value.seconds * 1000);
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? fallback : parsed;
}

function requiredText(value, field, min = 1) {
  const text = String(value ?? "").trim();
  if (text.length < min) throw new Error(`${field} ausente ou inválido`);
  return text;
}

function normalizeStatus(value) {
  return ["approved", "rejected", "pending"].includes(value) ? value : "pending";
}

function normalizeDateOnly(value, field) {
  if (typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value)) return value;
  const date = asDate(value, new Date("invalid"));
  if (Number.isNaN(date.getTime())) throw new Error(`${field} ausente ou inválido`);
  return date.toISOString().slice(0, 10);
}

async function readJson(path, label) {
  try {
    return JSON.parse(await readFile(path, "utf8"));
  } catch (error) {
    throw new Error(`Não foi possível ler ${label} (${path}): ${error.message}`);
  }
}

function firebaseCliConfigPath() {
  return process.env.FIREBASE_CLI_CONFIG || join(homedir(), ".config", "configstore", "firebase-tools.json");
}

async function oauthAccessToken() {
  const config = await readJson(firebaseCliConfigPath(), "sessão do Firebase CLI");
  const token = config.tokens?.access_token;
  if (!token) throw new Error("Sessão Firebase ausente; execute npx firebase-tools login --no-localhost");
  return token;
}

async function googleJson(url, token, init = {}) {
  const response = await fetch(url, {
    ...init,
    headers: { Authorization: `Bearer ${token}`, ...init.headers },
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(`Google API ${response.status}: ${body.error?.message || response.statusText}`);
  return body;
}

function firestoreValue(value = {}) {
  if ("nullValue" in value) return null;
  if ("booleanValue" in value) return value.booleanValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("timestampValue" in value) return new Date(value.timestampValue);
  if ("stringValue" in value) return value.stringValue;
  if ("bytesValue" in value) return Buffer.from(value.bytesValue, "base64");
  if ("referenceValue" in value) return value.referenceValue;
  if ("geoPointValue" in value) return value.geoPointValue;
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(firestoreValue);
  if ("mapValue" in value) return firestoreFields(value.mapValue.fields || {});
  return undefined;
}

function firestoreFields(fields) {
  return Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, firestoreValue(value)]));
}

async function listCollection(projectId, name, token) {
  const documents = [];
  let pageToken;
  do {
    const url = new URL(`https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/${encodeURIComponent(name)}`);
    url.searchParams.set("pageSize", "1000");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const page = await googleJson(url, token);
    for (const document of page.documents || []) {
      documents.push({ legacyId: decodeURIComponent(document.name.split("/").at(-1)), ...firestoreFields(document.fields || {}) });
    }
    pageToken = page.nextPageToken;
  } while (pageToken);
  return documents;
}

async function listRootCollections(projectId, token) {
  const collections = [];
  let pageToken;
  do {
    const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:listCollectionIds`;
    const page = await googleJson(url, token, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ pageSize: 1000, ...(pageToken ? { pageToken } : {}) }),
    });
    collections.push(...(page.collectionIds || []));
    pageToken = page.nextPageToken;
  } while (pageToken);
  return collections;
}

async function listStorage(bucket, token) {
  const files = [];
  let pageToken;
  do {
    const url = new URL(`https://storage.googleapis.com/storage/v1/b/${encodeURIComponent(bucket)}/o`);
    url.searchParams.set("maxResults", "1000");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const page = await googleJson(url, token);
    for (const item of page.items || []) {
      files.push({
        name: item.name,
        contentType: item.contentType || "application/octet-stream",
        async download() {
          const media = new URL(`https://storage.googleapis.com/storage/v1/b/${encodeURIComponent(bucket)}/o/${encodeURIComponent(item.name)}`);
          media.searchParams.set("alt", "media");
          const response = await fetch(media, { headers: { Authorization: `Bearer ${token}` } });
          if (!response.ok) throw new Error(`Storage ${response.status} ao baixar ${item.name}`);
          return Buffer.from(await response.arrayBuffer());
        },
      });
    }
    pageToken = page.nextPageToken;
  } while (pageToken);
  return files;
}

async function loadSource(allowUnknown) {
  const projectId = required("FIREBASE_PROJECT_ID");
  const token = await oauthAccessToken();
  const exported = await readJson(required("FIREBASE_AUTH_EXPORT"), "exportação do Firebase Auth");
  const authUsers = new Map((exported.users || []).map((user) => [user.localId, {
    uid: user.localId,
    email: user.email,
    emailVerified: user.emailVerified === true,
    displayName: user.displayName,
    createdAt: user.createdAt ? new Date(Number(user.createdAt)) : undefined,
  }]));
  const roots = await listRootCollections(projectId, token);
  const unknown = roots.filter((name) => !KNOWN_COLLECTIONS.has(name));
  if (unknown.length && !allowUnknown) {
    throw new Error(`Coleções sem mapeamento: ${unknown.join(", ")}. Revise ou use --allow-unknown-collections.`);
  }
  const [userDocs, courses, eventTypes, files, storageFiles] = await Promise.all([
    listCollection(projectId, "users", token),
    listCollection(projectId, "courses", token),
    listCollection(projectId, "eventTypes", token),
    listCollection(projectId, "files", token),
    listStorage(required("FIREBASE_STORAGE_BUCKET"), token),
  ]);
  return { authUsers, userDocs, courses, eventTypes, files, storageFiles, unknown };
}

async function inspectTarget(pool) {
  const schema = await pool.query(`
    SELECT to_regclass('public.users') users,
           to_regclass('public.courses') courses,
           to_regclass('public.projects') projects,
           to_regclass('public.event_types') event_types,
           to_regclass('public.activities') activities
  `);
  if (Object.values(schema.rows[0]).some((value) => value === null)) {
    throw new Error("O PostgreSQL não possui todas as tabelas esperadas; aplique as migrações 001 a 004");
  }
  const [users, courses, projects, eventTypes, activities] = await Promise.all([
    pool.query("SELECT id, lower(email) email FROM users"),
    pool.query("SELECT id, name FROM courses"),
    pool.query("SELECT id, course_id, name, year FROM projects"),
    pool.query("SELECT id, name FROM event_types"),
    pool.query("SELECT id, file_hash FROM activities"),
  ]);
  return {
    userByEmail: new Map(users.rows.map((row) => [row.email, row.id])),
    courseByName: new Map(courses.rows.map((row) => [row.name.toLocaleLowerCase("pt-BR"), row.id])),
    projects: projects.rows,
    eventByName: new Map(eventTypes.rows.map((row) => [row.name.toLocaleLowerCase("pt-BR"), row.id])),
    activityByHash: new Map(activities.rows.map((row) => [row.file_hash, row.id])),
  };
}

function normalize(source, target) {
  const firestoreUsers = new Map(source.userDocs.map((user) => [user.legacyId, user]));
  const legacyUserIds = new Set([...source.authUsers.keys(), ...firestoreUsers.keys()]);
  const users = [];
  const userIds = new Map();
  for (const legacyId of legacyUserIds) {
    const auth = source.authUsers.get(legacyId);
    const doc = firestoreUsers.get(legacyId) || {};
    const email = requiredText(doc.email || auth?.email, `users/${legacyId}.email`).toLowerCase();
    const id = target.userByEmail.get(email) || deterministicUuid("user", legacyId);
    userIds.set(legacyId, id);
    users.push({
      id,
      email,
      fullName: requiredText(doc.fullname || doc.name || auth?.displayName || email.split("@")[0], `users/${legacyId}.fullname`, 2),
      registrationNumber: requiredText(doc.registrationNumber || doc.registration || doc.matricula || `LEGACY-${legacyId}`, `users/${legacyId}.registrationNumber`, 2),
      role: doc.role === "admin" ? "admin" : "student",
      emailVerifiedAt: auth?.emailVerified ? asDate(auth.createdAt) : null,
      createdAt: asDate(doc.createdAt || auth?.createdAt),
    });
  }

  const courses = [];
  const projects = [];
  const projectIds = new Map();
  for (const course of source.courses) {
    const name = requiredText(course.name, `courses/${course.legacyId}.name`, 2);
    const courseId = target.courseByName.get(name.toLocaleLowerCase("pt-BR")) || deterministicUuid("course", course.legacyId);
    courses.push({ id: courseId, name, createdAt: asDate(course.createdAt) });
    for (const [index, project] of (Array.isArray(course.projects) ? course.projects : []).entries()) {
      const legacyProjectId = String(project.uid || project.id || `${course.legacyId}-${index}`);
      const projectName = requiredText(project.name, `courses/${course.legacyId}.projects[${index}].name`, 2);
      const year = Number(project.year);
      if (!Number.isInteger(year) || year < 1900 || year > 2200) throw new Error(`Ano inválido em courses/${course.legacyId}.projects[${index}]`);
      const existing = target.projects.find((item) => item.course_id === courseId && item.name === projectName && Number(item.year) === year);
      const id = existing?.id || deterministicUuid("project", `${course.legacyId}:${legacyProjectId}`);
      projects.push({ id, courseId, name: projectName, year });
      projectIds.set(legacyProjectId, id);
      projectIds.set(`${course.legacyId}:${legacyProjectId}`, id);
    }
  }

  const eventTypes = [];
  const eventTypeIds = new Map();
  for (const eventType of source.eventTypes) {
    const name = requiredText(eventType.name, `eventTypes/${eventType.legacyId}.name`, 2);
    const id = target.eventByName.get(name.toLocaleLowerCase("pt-BR")) || deterministicUuid("eventType", eventType.legacyId);
    eventTypeIds.set(eventType.legacyId, id);
    eventTypes.push({ id, name, createdAt: asDate(eventType.createdAt) });
  }

  const activities = source.files.map((file) => {
    const userId = userIds.get(String(file.userId));
    if (!userId) throw new Error(`files/${file.legacyId} referencia usuário inexistente: ${file.userId}`);
    const workload = Number(file.workload);
    if (!Number.isFinite(workload) || workload < 0 || workload > 10000) throw new Error(`Carga horária inválida em files/${file.legacyId}`);
    const id = deterministicUuid("activity", file.legacyId);
    const legacyProjectId = file.projectId || file.project?.uid || file.project?.id;
    const legacyEventId = file.eventTypeId || file.eventType?.uid || file.eventType?.id;
    const projectId = legacyProjectId ? projectIds.get(String(legacyProjectId)) : null;
    const eventTypeId = legacyEventId ? eventTypeIds.get(String(legacyEventId)) : null;
    if (legacyProjectId && !projectId) throw new Error(`files/${file.legacyId} referencia projeto inexistente: ${legacyProjectId}`);
    if (legacyEventId && !eventTypeId) throw new Error(`files/${file.legacyId} referencia tipo inexistente: ${legacyEventId}`);
    return {
      id,
      userId,
      projectId,
      eventTypeId,
      name: requiredText(file.name || file.description, `files/${file.legacyId}.name`, 2).slice(0, 255),
      description: requiredText(file.description, `files/${file.legacyId}.description`, 2),
      workload,
      completionDate: normalizeDateOnly(file.completionDate || file.createdAt, `files/${file.legacyId}.completionDate`),
      status: normalizeStatus(file.status),
      observation: file.observation ? String(file.observation).slice(0, 2000) : null,
      sourceKey: requiredText(file.pathFile, `files/${file.legacyId}.pathFile`),
      fileKey: `${userId}/${id}.pdf`,
      archived: file.archived === true,
      createdAt: asDate(file.createdAt),
    };
  });
  return { users, courses, projects, eventTypes, activities };
}

function destinationS3() {
  return new S3Client({
    endpoint: s3Endpoint(),
    region: required("S3_REGION"),
    forcePathStyle: true,
    credentials: { accessKeyId: required("S3_ACCESS_KEY"), secretAccessKey: required("S3_SECRET_KEY") },
  });
}

async function migrateFiles(source, data, target, s3, execute) {
  const bucket = required("S3_BUCKET");
  await s3.send(new HeadBucketCommand({ Bucket: bucket }));
  const filesByName = new Map(source.storageFiles.map((file) => [file.name, file]));
  const referenced = new Set(data.activities.map((activity) => activity.sourceKey));
  const missing = [...referenced].filter((key) => !filesByName.has(key));
  if (missing.length) throw new Error(`Arquivos ausentes no Firebase Storage: ${missing.join(", ")}`);

  const sourceHashOwners = new Map();
  for (const [index, activity] of data.activities.entries()) {
    const buffer = await filesByName.get(activity.sourceKey).download();
    if (buffer.subarray(0, 5).toString("ascii") !== "%PDF-") throw new Error(`${activity.sourceKey} não é um PDF válido`);
    activity.fileHash = createHash("sha256").update(buffer).digest("hex");
    const sourceOwner = sourceHashOwners.get(activity.fileHash);
    if (sourceOwner && sourceOwner !== activity.id) throw new Error(`PDF duplicado na origem: ${activity.sourceKey}`);
    sourceHashOwners.set(activity.fileHash, activity.id);
    const targetOwner = target.activityByHash.get(activity.fileHash);
    if (targetOwner && targetOwner !== activity.id) throw new Error(`Hash de ${activity.sourceKey} conflita com a atividade ${targetOwner}`);
    if (execute) {
      await s3.send(new PutObjectCommand({
        Bucket: bucket,
        Key: activity.fileKey,
        Body: buffer,
        ContentType: "application/pdf",
        Metadata: { "firebase-path": encodeURIComponent(activity.sourceKey) },
      }));
    }
    console.log(`[${index + 1}/${data.activities.length}] ${execute ? "migrado" : "validado"}: ${activity.sourceKey}`);
  }

  const orphans = source.storageFiles.filter((file) => !referenced.has(file.name));
  for (const file of execute ? orphans : []) {
    const buffer = await file.download();
    await s3.send(new PutObjectCommand({
      Bucket: bucket,
      Key: `legacy-unreferenced/${file.name}`,
      Body: buffer,
      ContentType: file.contentType,
      Metadata: { "firebase-path": encodeURIComponent(file.name) },
    }));
  }
  return orphans.length;
}

async function writeDatabase(pool, data) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    for (const user of data.users) await client.query(
      `INSERT INTO users(id,email,password_hash,full_name,registration_number,role,email_verified_at,created_at,updated_at)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8,$8)
       ON CONFLICT(id) DO UPDATE SET email=excluded.email,full_name=excluded.full_name,
       registration_number=excluded.registration_number,role=excluded.role,
       email_verified_at=coalesce(users.email_verified_at,excluded.email_verified_at),updated_at=now()`,
      [user.id, user.email, MIGRATED_PASSWORD_HASH, user.fullName, user.registrationNumber, user.role, user.emailVerifiedAt, user.createdAt],
    );
    for (const course of data.courses) await client.query(
      "INSERT INTO courses(id,name,created_at) VALUES($1,$2,$3) ON CONFLICT(id) DO UPDATE SET name=excluded.name",
      [course.id, course.name, course.createdAt],
    );
    for (const project of data.projects) await client.query(
      "INSERT INTO projects(id,course_id,name,year) VALUES($1,$2,$3,$4) ON CONFLICT(id) DO UPDATE SET course_id=excluded.course_id,name=excluded.name,year=excluded.year",
      [project.id, project.courseId, project.name, project.year],
    );
    for (const eventType of data.eventTypes) await client.query(
      "INSERT INTO event_types(id,name,created_at) VALUES($1,$2,$3) ON CONFLICT(id) DO UPDATE SET name=excluded.name",
      [eventType.id, eventType.name, eventType.createdAt],
    );
    for (const activity of data.activities) await client.query(
      `INSERT INTO activities(id,user_id,project_id,event_type_id,name,description,workload,completion_date,status,observation,file_key,file_hash,archived,created_at)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)
       ON CONFLICT(id) DO UPDATE SET user_id=excluded.user_id,project_id=excluded.project_id,event_type_id=excluded.event_type_id,
       name=excluded.name,description=excluded.description,workload=excluded.workload,completion_date=excluded.completion_date,
       status=excluded.status,observation=excluded.observation,file_key=excluded.file_key,file_hash=excluded.file_hash,
       archived=excluded.archived,created_at=excluded.created_at`,
      [activity.id, activity.userId, activity.projectId, activity.eventTypeId, activity.name, activity.description, activity.workload, activity.completionDate, activity.status, activity.observation, activity.fileKey, activity.fileHash, activity.archived, activity.createdAt],
    );
    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

async function verify(pool, data) {
  const ids = data.activities.map((activity) => activity.id);
  if (!ids.length) return;
  const result = await pool.query("SELECT count(*)::int count FROM activities WHERE id = ANY($1::uuid[])", [ids]);
  if (result.rows[0].count !== ids.length) throw new Error(`Verificação final falhou: ${result.rows[0].count}/${ids.length} atividades`);
}

async function main() {
  const run = options(process.argv);
  const pool = new Pool({
    connectionString: databaseUrl(),
    ssl: process.env.DATABASE_SSL === "true"
      ? { rejectUnauthorized: true, ca: process.env.DATABASE_SSL_CA?.replace(/\\n/g, "\n") }
      : undefined,
    max: 2,
  });
  try {
    console.log("Conectando ao Firebase, PostgreSQL e MinIO...");
    const source = await loadSource(run.allowUnknown);
    const target = await inspectTarget(pool);
    const data = normalize(source, target);
    const s3 = destinationS3();
    const orphanCount = await migrateFiles(source, data, target, s3, run.execute);
    console.log(`Origem: ${data.users.length} usuários, ${data.courses.length} cursos, ${data.projects.length} projetos, ${data.eventTypes.length} tipos e ${data.activities.length} atividades.`);
    console.log(`Storage: ${data.activities.length} PDFs vinculados e ${orphanCount} arquivo(s) sem referência.`);
    if (source.unknown.length) console.warn(`Coleções ignoradas: ${source.unknown.join(", ")}`);
    if (run.dryRun) {
      console.log("Validação concluída. Nenhuma alteração foi feita.");
      return;
    }
    await writeDatabase(pool, data);
    await verify(pool, data);
    console.log("Migração concluída e validada com sucesso.");
    console.log("Os usuários migrados devem redefinir a senha no primeiro acesso.");
  } finally {
    await pool.end();
  }
}

main().catch((error) => {
  console.error(`ERRO: ${error.message}`);
  process.exitCode = 1;
});
MIGRATION_NODE
