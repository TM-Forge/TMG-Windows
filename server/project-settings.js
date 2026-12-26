// Owner: Time And Time Studio
'use strict';
const fs = require('fs');
const files = require('./file-system');
const { validateBuildConfig } = require('../TME/tme/src/build/build-config');
function read(project) {
  const filename = files.resolveSafe(project, '.tmeconfig');
  if (!fs.existsSync(filename)) return { config: { exclude: [] }, warning: '' };
  try { return { config: validateBuildConfig(JSON.parse(fs.readFileSync(filename, 'utf8'))), warning: '' }; }
  catch (error) {
    if (error.code) throw error;
    return { config: { exclude: [] }, warning: 'The existing .tmeconfig is invalid. Saving replaces it with the paths below. ' + error.message };
  }
}
function save(project, exclude, studioName) {
  const previous = read(project).config;
  const config = { ...previous, exclude };
  if (studioName !== undefined) {
    const value = String(studioName ?? '').trim();
    if (value === '.' || value === '..' || /[\\/\0\r\n]/.test(value)) {
      const error = new Error('Studio Name must be a single folder name without path separators.');
      error.statusCode = 400;
      throw error;
    }
    if (value) {
      const native = config.native && typeof config.native === 'object' && !Array.isArray(config.native) ? { ...config.native } : {};
      native.studioName = value;
      config.native = native;
    } else if (config.native && typeof config.native === 'object' && !Array.isArray(config.native)) {
      const native = { ...config.native };
      delete native.studioName;
      if (Object.keys(native).length > 0) config.native = native;
      else delete config.native;
    }
  }
  const validated = validateBuildConfig(config);
  files.writeFile(project, '.tmeconfig', JSON.stringify(validated, null, 2) + '\n');
  return validated;
}
module.exports = { read, save };
