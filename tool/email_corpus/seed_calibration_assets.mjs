// Install a synthetic asset in the same offline store both captures read.
import fs from 'node:fs';
import path from 'node:path';
import { assetsDir, readJson, writeJson } from './common.mjs';

if (!process.env.EMAIL_CORPUS_STORE) throw new Error('Set EMAIL_CORPUS_STORE to a calibration scratch directory');
const url = 'https://assets.example.test/workshop-badge.png';
const file = 'calibration-workshop-badge.png';
const png = 'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAALUlEQVR4AYXBMQEAIAzEwBAnnXGBO1RWCmww/t2Yax+Kr4HikUACCSSQQAIJLh6VAyZABeZ7AAAAAElFTkSuQmCC';
fs.mkdirSync(assetsDir, { recursive: true });
fs.writeFileSync(path.join(assetsDir, file), Buffer.from(png, 'base64'));
const index = path.join(assetsDir, 'index.json');
writeJson(index, { ...readJson(index, {}), [url]: { file, type: 'image/png' } });
