// SPDX-License-Identifier: Apache-2.0
// Loads each generated HTML page in Chromium and records what the browser actually used:
// font faces and their load state, computed sizes and spacing, and the header background.
// Usage: node check-html.mjs <petrol-output-dir>
import { createRequire } from 'node:module';
import { writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const out = resolve(process.argv[2]);
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 640, height: 420 }, deviceScaleFactor: 2 });
const result = {};
for (const step of ['0-original', '1-edited', '2-tile', '3-surface']) {
  for (const mode of ['light', 'dark']) {
    await page.goto('file://' + join(out, step, `${mode}.html`));
    await page.evaluate(() => document.fonts.ready);
    result[`${step}/${mode}`] = await page.evaluate(() => {
      const px = (el, prop) => parseFloat(getComputedStyle(el)[prop]);
      const p = document.querySelector('main p');
      const h1 = document.querySelector('main h1');
      const head = document.querySelector('main thead tr');
      return {
        faces: [...document.fonts].map(f => ({ family: f.family, weight: f.weight, status: f.status })),
        sourceSansRendered: document.fonts.check('16px "Source Sans 3"'),
        body: { fontFamily: getComputedStyle(p).fontFamily, fontSizePx: px(p, 'fontSize'),
                lineHeightPx: px(p, 'lineHeight'), marginBottomPx: px(p, 'marginBottom'), color: getComputedStyle(p).color },
        h1: { fontSizePx: px(h1, 'fontSize'), color: getComputedStyle(h1).color },
        paper: getComputedStyle(document.documentElement).backgroundColor,
        headerRow: { backgroundColor: getComputedStyle(head).backgroundColor,
                     backgroundImage: getComputedStyle(head).backgroundImage.slice(0, 48),
                     backgroundSize: getComputedStyle(head).backgroundSize },
      };
    });
    // What the browser actually drew each element with: family, PostScript name, custom or system.
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('DOM.enable');
    await cdp.send('CSS.enable');
    const { root } = await cdp.send('DOM.getDocument');
    const used = {};
    for (const [name, selector] of [['paragraph', 'main p'], ['strong', 'main p strong'], ['emphasis', 'main p em'], ['headerCell', 'main thead th'], ['heading1', 'main h1']]) {
      const { nodeId } = await cdp.send('DOM.querySelector', { nodeId: root.nodeId, selector });
      const { fonts } = await cdp.send('CSS.getPlatformFontsForNode', { nodeId });
      used[name] = fonts.map(f => ({ familyName: f.familyName, postScriptName: f.postScriptName, custom: f.isCustomFont, glyphs: f.glyphCount }));
    }
    result[`${step}/${mode}`].platformFonts = used;
    result[`${step}/${mode}`].headerCellColor = await page.evaluate(() => getComputedStyle(document.querySelector('main thead th')).color);
    // Every cell's drawn borders: [top, right, bottom, left] as "width style color", "none" when absent.
    result[`${step}/${mode}`].tableBorders = await page.evaluate(() => [...document.querySelectorAll('main th, main td')].map(cell => {
      const s = getComputedStyle(cell);
      return ['Top', 'Right', 'Bottom', 'Left'].map(side => s[`border${side}Style`] === 'none' ? 'none'
        : `${s[`border${side}Width`]} ${s[`border${side}Style`]} ${s[`border${side}Color`]}`);
    }));
    // The header tile on a 48 px square and Typst's SVG swatch, both at device scale 2.
    await page.evaluate(() => {
      const head = getComputedStyle(document.querySelector('main thead tr'));
      const swatch = document.createElement('div');
      swatch.id = 'swatch';
      Object.assign(swatch.style, { width: '48px', height: '48px', position: 'fixed', left: '0', top: '0',
        backgroundColor: head.backgroundColor, backgroundImage: head.backgroundImage, backgroundSize: head.backgroundSize,
        backgroundRepeat: head.backgroundRepeat, backgroundPosition: '0 0', zIndex: '10' });
      document.body.appendChild(swatch);
    });
    await page.locator('#swatch').screenshot({ path: join(out, step, `swatch-${mode}-css.png`) });
    await page.evaluate(() => document.getElementById('swatch').remove());
    await cdp.detach();
    await page.screenshot({ path: join(out, step, `${mode}-chromium.png`) });
  }
}
for (const step of ['0-original', '1-edited', '2-tile', '3-surface']) {
  for (const mode of ['light', 'dark']) {
    await page.goto('file://' + join(out, step, `swatch-${mode}.svg`));
    await page.locator('svg').first().screenshot({ path: join(out, step, `swatch-${mode}-svg.png`) });
  }
}
await browser.close();
writeFileSync(join(out, 'loaded-chromium.json'), JSON.stringify(result, null, 2) + '\n');
console.log(`chromium: ${Object.keys(result).length} pages`);
