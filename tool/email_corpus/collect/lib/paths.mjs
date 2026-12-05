import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { repoDir, storeDir } from '../../common.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
// tool/email_corpus/collect/lib -> repo root
export const REPO_ROOT = repoDir;
export const STORE_DIR = storeDir;
export const RAW_DIR = path.join(STORE_DIR, '_raw');
export const PILOT_DIR = path.join(STORE_DIR, 'pilot');
export const COLLECT_DIR = path.resolve(here, '..');
