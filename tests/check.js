// Syntax + ASCII check for every .lua file, then run Lua tests in fengari.
// Usage: node check.js <pluginDir> [testFile.lua | testsFolder]
// A folder runs every test_*.lua in it, each in a fresh Lua (npm test does this).
const fs = require('fs');
const path = require('path');
const luaparse = require('luaparse');

const pluginDir = path.resolve(process.argv[2]);
let bad = 0;
function walk(dir) {
  for (const name of fs.readdirSync(dir)) {
    const p = path.join(dir, name);
    if (fs.statSync(p).isDirectory()) walk(p);
    else if (p.endsWith('.lua')) {
      const src = fs.readFileSync(p, 'utf8');
      try { luaparse.parse(src, { luaVersion: '5.3' }); } catch (e) { bad++; console.log('SYNTAX', p, e.message); }
      const lines = src.split('\n');
      lines.forEach((l, i) => { if (/[^\x00-\x7f]/.test(l)) { bad++; console.log('NON-ASCII', p + ':' + (i + 1), l); } });
    }
  }
}
walk(pluginDir);
console.log(bad === 0 ? 'syntax + ascii OK' : bad + ' problems');

// Runs one test file in a fresh Lua state. Returns true if it passed
// (a test calls error() when a check fails).
function runTest(testFile) {
  const { lua, lauxlib, lualib, to_luastring } = require('fengari');
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  // Modules load from the plugin folder, then the test's own folder (for
  // shared test helpers such as fakegame.lua).
  const testDir = path.dirname(path.resolve(testFile));
  const luaPath = [pluginDir, testDir].map(d => d.replace(/\\/g, '/') + '/?.lua').join(';');
  const setup = `package.path = ${JSON.stringify(luaPath)}`;
  lauxlib.luaL_dostring(L, to_luastring(setup));
  const status = lauxlib.luaL_dofile(L, to_luastring(path.resolve(testFile).replace(/\\/g, '/')));
  if (status !== lua.LUA_OK) {
    console.log('LUA ERROR:', lua.lua_tojsstring(L, -1));
    return false;
  }
  return true;
}

const target = process.argv[3];
if (target) {
  let testFiles = [target];
  if (fs.statSync(target).isDirectory()) {
    testFiles = fs.readdirSync(target)
      .filter(name => /^test_.*\.lua$/.test(name))
      .sort()
      .map(name => path.join(target, name));
  }
  const failed = [];
  for (const testFile of testFiles) {
    if (testFiles.length > 1) console.log('== ' + path.basename(testFile));
    if (!runTest(testFile)) failed.push(path.basename(testFile));
  }
  if (testFiles.length > 1) {
    console.log(failed.length === 0
      ? 'all ' + testFiles.length + ' test files passed'
      : 'FAILED: ' + failed.join(', '));
  }
  if (failed.length > 0) bad++;
}
process.exit(bad === 0 ? 0 : 1);
