// Usage: node tool/shot.cjs <name>   Grabs the emulator screen into WebDoc/assets/app/<name>.webp (540x1200).
const { execFileSync } = require('child_process');
const path = require('path');
const sharp = require(path.resolve(__dirname, '..', 'app', 'node_modules', 'sharp'));
const png = execFileSync('adb', ['exec-out', 'screencap', '-p'], { maxBuffer: 1 << 28 });
sharp(png).resize(540, 1200).webp({ quality: 82 }).toFile(path.resolve(__dirname, '..', 'WebDoc', 'assets', 'app', process.argv[2] + '.webp'))
  .then(() => console.log('saved', process.argv[2]));
