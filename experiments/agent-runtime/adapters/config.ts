import { isAbsolute } from 'node:path';

const isolatedDataDir = process.env.OMB_DATA_DIR;
if (!isolatedDataDir || !isAbsolute(isolatedDataDir)) {
  throw new Error('The experiment requires an absolute OMB_DATA_DIR for synthetic data');
}

export const DATA_DIR = isolatedDataDir;
