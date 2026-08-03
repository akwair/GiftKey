import { existsSync } from 'node:fs';

import { buildApp } from './app.js';
import { loadConfig } from './config.js';

if (existsSync('.env')) process.loadEnvFile('.env');
const config = loadConfig();

const app = buildApp({ config, logger: true });
await app.listen({ port: config.port, host: config.host });
