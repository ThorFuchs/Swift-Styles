// SPDX-License-Identifier: Apache-2.0
// Prints a local HTML file to PDF with Chromium: node print-chromium.js <in.html> <out.pdf>
const { chromium } = require('playwright');
const { pathToFileURL } = require('url');

(async () => {
  const [input, output] = process.argv.slice(2);
  const browser = await chromium.launch();
  const page = await browser.newPage();
  await page.goto(pathToFileURL(input).href);
  await page.pdf({ path: output, preferCSSPageSize: true, printBackground: true });
  await browser.close();
})().catch((error) => { console.error(error); process.exit(1); });
