// Renders every launcher / splash bitmap for PlanteraGo.
//
// Source of truth:
//   design/source/logo_reference.webp  – the approved logo (blue tile, white artwork)
//   design/logo/logo_background.svg    – vector background layer (108x108 adaptive canvas)
// Step 1 extracts the white artwork from the reference into a transparent foreground
// (blue figures / pin become holes that show the background), placed inside the 66dp safe zone.
//
// Usage (sharp lives outside the repo):
//   $env:NODE_PATH="D:\Claude-Temp\icon-tools\node_modules"; node design/render_icons.js
const fs = require('fs');
const path = require('path');
const sharp = require('sharp');

const ROOT = path.resolve(__dirname, '..');
const LOGO = path.join(__dirname, 'logo');
const EXPORT = path.join(__dirname, 'export');
const RES = path.join(ROOT, 'android', 'app', 'src', 'main', 'res');
const IOS = path.join(ROOT, 'ios', 'Runner', 'Assets.xcassets');

// Artwork bounds inside the reference image (px) and how big it sits on the 108dp canvas.
const ART = { x0: 221, y0: 179, x1: 976, y1: 961 };
const ART_HEIGHT_DP = 61; // farthest point stays ~32dp from centre -> inside the 33dp safe radius
const CANVAS = 1080; // foreground master: 10 px per dp

const ensureDir = (f) => fs.mkdirSync(path.dirname(f), { recursive: true });
const log = (f, w, h = w) => console.log('  ', path.relative(ROOT, f), `${w}x${h}`);

async function extractArtwork() {
  const pad = 6;
  const left = ART.x0 - pad, top = ART.y0 - pad;
  const width = ART.x1 - ART.x0 + 2 * pad, height = ART.y1 - ART.y0 + 2 * pad;
  const { data, info } = await sharp(path.join(__dirname, 'source', 'logo_reference.webp'))
    .removeAlpha()
    .extract({ left, top, width, height })
    .raw()
    .toBuffer({ resolveWithObject: true });

  // Red channel separates white (~250) from every blue in the tile (<110, gloss included).
  const LO = 110, HI = 225;
  const out = Buffer.alloc(info.width * info.height * 4);
  for (let i = 0, j = 0; i < data.length; i += 3, j += 4) {
    const a = Math.min(1, Math.max(0, (data[i] - LO) / (HI - LO)));
    out[j] = out[j + 1] = out[j + 2] = 255;
    out[j + 3] = Math.round(a * 255);
  }
  return sharp(out, { raw: { width: info.width, height: info.height, channels: 4 } }).png().toBuffer();
}

(async () => {
  // 1) Foreground master (1080x1080 = 108dp canvas) + trimmed logo mark.
  console.log('Foreground');
  const art = await extractArtwork();
  const artMeta = await sharp(art).metadata();
  const artH = ART_HEIGHT_DP * (CANVAS / 108);
  const artW = Math.round((artMeta.width / artMeta.height) * artH);
  const artScaled = await sharp(art).resize(artW, Math.round(artH)).png().toBuffer();
  const fgMaster = path.join(LOGO, 'logo_foreground.png');
  await sharp({ create: { width: CANVAS, height: CANVAS, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite([{ input: artScaled, left: Math.round((CANVAS - artW) / 2), top: Math.round((CANVAS - artH) / 2) }])
    .png()
    .toFile(fgMaster);
  log(fgMaster, CANVAS);
  const fgUri = 'data:image/png;base64,' + fs.readFileSync(fgMaster).toString('base64');

  const bg = fs.readFileSync(path.join(LOGO, 'logo_background.svg'), 'utf8')
    .replace(/^[\s\S]*?<svg[^>]*>/, '')
    .replace(/<\/svg>\s*$/, '');
  const fg = `<image href="${fgUri}" x="0" y="0" width="108" height="108"/>`;

  // viewBox 12..96 keeps the artwork at ~73% of the tile, like the reference logo.
  const composite = ({ clip = 'none', viewBox = '12 12 84 84', withFg = true, withBg = true } = {}) => {
    const [vx, vy, vw] = viewBox.split(' ').map(Number);
    let clipDef = '', clipAttr = '';
    if (clip === 'squircle') {
      clipDef = `<clipPath id="c"><rect x="${vx}" y="${vy}" width="${vw}" height="${vw}" rx="${vw * 0.225}"/></clipPath>`;
      clipAttr = ' clip-path="url(#c)"';
    } else if (clip === 'circle') {
      clipDef = `<clipPath id="c"><circle cx="54" cy="54" r="${vw / 2}"/></clipPath>`;
      clipAttr = ' clip-path="url(#c)"';
    }
    return Buffer.from(
      `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${viewBox}"><defs>${clipDef}</defs>` +
        `<g${clipAttr}>${withBg ? bg : ''}${withFg ? fg : ''}</g></svg>`
    );
  };
  const render = async (svg, size, out, { flatten = false } = {}) => {
    ensureDir(out);
    let img = sharp(svg, { density: 1200 }).resize(size, size);
    if (flatten) img = img.flatten({ background: '#0066FA' });
    await img.png({ compressionLevel: 9 }).toFile(out);
    log(out, size);
  };

  // 2) Android adaptive foreground bitmaps (108dp per density). Also used for the
  //    monochrome (themed) layer and the splash icon.
  console.log('Android adaptive foreground');
  const dens = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
  for (const [d, s] of Object.entries(dens)) {
    const out = path.join(RES, `drawable-${d}`, 'ic_launcher_foreground.png');
    ensureDir(out);
    await sharp(fgMaster).resize(108 * s, 108 * s).png({ compressionLevel: 9 }).toFile(out);
    log(out, 108 * s);
  }

  // 3) Legacy launcher icons (Android 7.x).
  console.log('Android legacy mipmaps');
  for (const [d, s] of Object.entries(dens)) {
    await render(composite({ clip: 'squircle' }), 48 * s, path.join(RES, `mipmap-${d}`, 'ic_launcher.png'));
    await render(composite({ clip: 'circle' }), 48 * s, path.join(RES, `mipmap-${d}`, 'ic_launcher_round.png'));
  }

  // 4) Store / iOS (opaque, no rounding — the platforms mask them).
  console.log('Store + iOS AppIcon');
  await render(composite(), 512, path.join(EXPORT, 'play_store_512.png'), { flatten: true });
  const appIcon = path.join(IOS, 'AppIcon.appiconset');
  for (const f of fs.readdirSync(appIcon).filter((n) => n.endsWith('.png'))) {
    const { width } = await sharp(path.join(appIcon, f)).metadata();
    await render(composite(), width, path.join(appIcon, f), { flatten: true });
  }

  // 5) Flutter assets + iOS launch image (white artwork only, transparent).
  console.log('Flutter assets + iOS LaunchImage');
  const markOut = path.join(ROOT, 'assets', 'images', 'logo_mark.png');
  ensureDir(markOut);
  await sharp(art).resize({ height: 640 }).png().toFile(markOut);
  log(markOut, Math.round((artMeta.width / artMeta.height) * 640), 640);
  await render(composite({ clip: 'squircle' }), 1024, path.join(ROOT, 'assets', 'images', 'app_icon.png'));
  const launch = path.join(IOS, 'LaunchImage.imageset');
  for (const [suffix, s] of [['', 1], ['@2x', 2], ['@3x', 3]]) {
    const out = path.join(launch, `LaunchImage${suffix}.png`);
    await sharp(art).resize(126 * s, 130 * s, { fit: 'contain', background: { r: 0, g: 0, b: 0, alpha: 0 } }).png().toFile(out);
    log(out, 126 * s, 130 * s);
  }

  // 6) Layer previews.
  console.log('Previews');
  await render(composite({ viewBox: '0 0 108 108' }), 432, path.join(EXPORT, 'adaptive_full_canvas.png'));
  await render(composite({ viewBox: '0 0 108 108', withBg: false }), 432, path.join(EXPORT, 'adaptive_foreground.png'));
  await render(composite({ viewBox: '0 0 108 108', withFg: false }), 432, path.join(EXPORT, 'adaptive_background.png'));
  for (const old of ['adaptive_monochrome.png']) fs.rmSync(path.join(EXPORT, old), { force: true });
  console.log('Done.');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
