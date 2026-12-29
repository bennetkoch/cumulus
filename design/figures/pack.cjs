// Render the author's custom C++ relief geometry at both text sizes.
const sharp = require('sharp');
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
const widths = fs.readFileSync(path.join(root, 'metrics.tsv'), 'utf8')
  .trim().split('\n').map(line => Number(line.split('\t')[1]));
async function build() {
  if (widths.length !== 20) throw Error("Incomplete glyph metrics");
  for (const [index, width] of widths.entries()) {
    for (const [directory, ppem] of [['', 180], ['small', 84]]) {
      const filename = path.join(root, directory, String(index));
      const buffer = fs.readFileSync(filename + '.rgba');
      const left = Math.round((300 - width * 3) / 2) - (index === 1 ? 15 : 0);
      await sharp(buffer, {raw:{width:300,height:384,channels:4}})
        .extract({left,top:0,width:width * 3,height:384})
        .resize(Math.round(width * ppem / 120), Math.round(128 * ppem / 120), {fit:'fill'})
        .png({palette:true,colours:256,dither:0,effort:9})
        .toFile(filename + '.png');
    }
  }
}
build().catch(e=>{console.error(e);process.exitCode=1});
