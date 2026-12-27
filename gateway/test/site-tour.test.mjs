import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { test } from 'node:test';
import { groups, highlight, imagePath, scenes } from '../../site/tour.js';

const site = new URL('../../site/', import.meta.url);
const html = readFileSync(new URL('index.html', site), 'utf8');
const themes = ['light', 'dark'];

function bilingual(pair) {
  assert.equal(pair.length, 2);
  assert.match(pair[0], /\p{Script=Han}/u);
  assert.match(pair[1], /[a-z]/i);
  assert.doesNotMatch(pair[1], /\p{Script=Han}/u);
}

test('the tour has ten distinct screens with ordered groups and bilingual controls', () => {
  assert.equal(scenes.length, 10);
  assert.equal(new Set(scenes.map(scene => scene.id)).size, scenes.length);
  const headings = scenes.filter((scene, i) => scene.group !== scenes[i - 1]?.group);
  assert.deepEqual(headings.map(scene => scene.group), groups.map((_, i) => i));
  groups.forEach(bilingual);
  for (const scene of scenes) {
    bilingual(scene.title);
    bilingual(scene.description);
    assert.equal(scene.targets.length, 3, scene.id);
    for (const target of scene.targets) {
      bilingual(target.name);
      bilingual(target.note);
    }
  }
});

test('each theme has a complete set of cropped 840 × 1772 WebP screenshots', () => {
  const paths = scenes.flatMap(scene => themes.map(theme => imagePath(scene, theme)));
  const files = readdirSync(new URL('assets/tour/', site));
  assert.deepEqual(paths.sort(), files.map(file => 'assets/tour/' + file).sort());
  for (const path of paths) {
    const data = readFileSync(new URL(path, site));
    assert.equal(data.toString('ascii', 0, 4), 'RIFF', path);
    assert.equal(data.readUInt32LE(4) + 8, data.length, path);
    // These opaque, lossy images use a simple VP8 key frame.
    assert.equal(data.toString('ascii', 8, 16), 'WEBPVP8 ', path);
    assert.equal(data.readUInt16LE(26) & 0x3fff, 840, path);
    assert.equal(data.readUInt16LE(28) & 0x3fff, 1772, path);
  }
});

test('highlights use the cropped viewport and stay inside both theme images', () => {
  for (const scene of scenes) {
    for (const theme of themes) {
      for (const [i, { bounds }] of scene.targets.entries()) {
        const { left, top, width, height } = highlight(scene, i, theme);
        const label = [scene.id, theme, i].join(' ');
        assert.ok(left >= 0 && width > 0 && left + width <= 1, label);
        assert.ok(top >= 0 && height > 0 && top + height <= 1, label);
        const originY = scene.id === 'process' && theme === 'dark' ? 139 : 126;
        const pixels = [left * 1260, top * 2658 + originY,
          (left + width) * 1260, (top + height) * 2658 + originY];
        assert.deepEqual(pixels.map(Math.round), bounds, label);
      }
    }
  }
});

test('the homepage introduces the native app before the tour and links its community release', () => {
  const home = html.slice(html.indexOf('<main'), html.indexOf('id="product"'));
  assert.equal(html.match(/<h1\b/g)?.length, 1);
  const title = home.match(/<h1\b[^>]*>(.*?)<\/h1>/s)?.[1];
  assert.equal(title?.replace(/<[^>]+>/g, ''), 'DSH Harmony');
  assert.match(home, /DeepSeek Harness 的 HarmonyOS 原生客户端/);
  assert.match(home, /Native HarmonyOS client for DeepSeek Harness/);
  assert.match(home, /href="#product"/);
  assert.match(home, /href="https:\/\/github\.com\/stlin256\/DSH-Harmony\/releases"/);
  const [, illustration] = home.match(/<img src="(assets\/[^"]+\.svg)"/);
  assert.match(readFileSync(new URL(illustration, site), 'utf8'), /<svg\b/);
  const app = readFileSync(new URL('../harmony/AppScope/app.json5', site), 'utf8');
  const [, version] = app.match(/"versionName"\s*:\s*"([^"]+)"/);
  assert.ok(home.includes(`href="https://github.com/stlin256/DSH-Harmony/releases/tag/v${version}"`));
  assert.ok(home.includes(`v${version}`));
  const header = html.slice(html.indexOf('<header'), html.indexOf('</header>'));
  for (const section of ['top', 'product', 'start']) assert.ok(header.includes(`href="#${section}"`));
});

test('the static landing page keeps the first scene, public anchors and install instructions', () => {
  assert.ok(html.includes(`src="${imagePath(scenes[0], 'light')}"`));
  assert.ok(html.includes(scenes[0].title[0]));
  assert.ok(html.includes(scenes[0].description[0]));
  const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map(match => match[1]);
  assert.equal(new Set(ids).size, ids.length);
  for (const id of ['top', 'main', 'product', 'features', 'start', 'open-source']) {
    assert.ok(ids.includes(id), id);
  }
  for (const [, id] of html.matchAll(/href="#([^"]+)"/g)) assert.ok(ids.includes(id), id);
  assert.match(html, /href="#start"/);
  const repo = 'https://github.com/stlin256/DSH-Harmony';
  for (const path of ['/releases', '/blob/main/docs/PLUGIN-INSTALL.md', '/blob/main/docs/DEPLOYMENT.md']) {
    assert.ok(html.includes(`href="${repo}${path}"`), path);
  }
  const plugin = JSON.parse(readFileSync(new URL('../plugins/dsh-harmony/package.json', site), 'utf8'));
  const tarball = `${repo}/releases/download/plugin-v${plugin.version}/dsh-harmony-plugin-${plugin.version}.tgz`;
  assert.ok(html.includes(`<code>dsh plugin --profile web add ${tarball}</code>`));
  assert.equal(html.split('DeepSeek Harness ' + plugin.engines.dsh).length - 1, 2);
});
