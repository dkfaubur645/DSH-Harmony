import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const mainManifest = readFileSync(join(root, 'harmony/entry/src/main/module.json5'), 'utf8');
const passkeyManifest = readFileSync(
  join(root, 'harmony/variants/passkey/module.json5'),
  'utf8',
);
const storeManifest = readFileSync(join(root, 'harmony/variants/store/module.json5'), 'utf8');
const communityCapabilities = readFileSync(
  join(root, 'harmony/entry/src/community/ProductCapabilities.ets'),
  'utf8',
);
const passkeyCapabilities = readFileSync(
  join(root, 'harmony/entry/src/passkey/ProductCapabilities.ets'),
  'utf8',
);
const passkeyPushKit = readFileSync(
  join(root, 'harmony/entry/src/passkey/PushKitAdapter.ets'),
  'utf8',
);
const storeCapabilities = readFileSync(
  join(root, 'harmony/entry/src/store/ProductCapabilities.ets'),
  'utf8',
);
const mockCapabilities = readFileSync(
  join(root, 'harmony/entry/src/mock/ProductCapabilities.ets'),
  'utf8',
);
const buildInfo = readFileSync(
  join(root, 'harmony/entry/src/main/ets/services/BuildInfo.ets'),
  'utf8',
);
const appStrings = JSON.parse(
  readFileSync(join(root, 'harmony/AppScope/resources/base/element/string.json'), 'utf8'),
);
const buildScript = readFileSync(join(root, 'scripts/build-harmony.ps1'), 'utf8');
const entryBuildProfile = readFileSync(
  join(root, 'harmony/entry/build-profile.json5'),
  'utf8',
);
const exampleBuildProfile = readFileSync(
  join(root, 'harmony/build-profile.example.json5'),
  'utf8',
);
const appConfig = readFileSync(join(root, 'harmony/AppScope/app.json5'), 'utf8');
const indexSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/pages/Index.ets'),
  'utf8',
);
const showcaseSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/services/StoreShowcaseClient.ets'),
  'utf8',
);
const workspaceSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativeWorkspace.ets'),
  'utf8',
);
const launchSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativeLaunchSurface.ets'),
  'utf8',
);
const reviewDriver = readFileSync(
  join(root, 'scripts/device-ui-store-review-e2e.ps1'),
  'utf8',
);
const nativeExperienceSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/services/NativeExperience.ets'),
  'utf8',
);
const fileBrowserSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativeFileBrowser.ets'),
  'utf8',
);
const pluginsSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativePluginsSurface.ets'),
  'utf8',
);
const automationSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativeAutomationSurface.ets'),
  'utf8',
);
const settingsSource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/components/NativeSettings.ets'),
  'utf8',
);
const entrySource = readFileSync(
  join(root, 'harmony/entry/src/main/ets/entryability/EntryAbility.ets'),
  'utf8',
);
const layeredImage = JSON.parse(
  readFileSync(
    join(root, 'harmony/AppScope/resources/base/media/app_layered_image.json'),
    'utf8',
  ),
);
const fido = 'ohos.permission.ACCESS_FIDO2_ONLINEAUTH';
const internet = 'ohos.permission.INTERNET';
const background = 'ohos.permission.KEEP_BACKGROUND_RUNNING';
const failures = [];
function appDisplayName(source) {
  return source.match(/appDisplayName\s*:\s*string\s*=\s*(['"])(.*?)\1/)?.[2] || '';
}
function declaredPermissions(source, label) {
  try {
    return (JSON.parse(source).module?.requestPermissions || [])
      .map((entry) => entry.name);
  } catch (error) {
    failures.push(`${label} must remain valid JSON: ${error.message}`);
    return null;
  }
}
function requireExactPermissions(label, declared, expected) {
  if (!declared) return;
  const actualSorted = [...declared].sort();
  const expectedSorted = [...expected].sort();
  if (JSON.stringify(actualSorted) !== JSON.stringify(expectedSorted)) {
    failures.push(
      `${label} permissions must be exactly [${expectedSorted.join(', ')}], ` +
      `found [${actualSorted.join(', ')}]`,
    );
  }
}

const communityName = appDisplayName(communityCapabilities);
const passkeyName = appDisplayName(passkeyCapabilities);
const storeName = appDisplayName(storeCapabilities);
const mockName = appDisplayName(mockCapabilities);

requireExactPermissions(
  'main manifest (community/default/mock)',
  declaredPermissions(mainManifest, 'main manifest'),
  [internet, background],
);
requireExactPermissions(
  'Passkey manifest',
  declaredPermissions(passkeyManifest, 'Passkey manifest'),
  [internet, fido, background],
);
requireExactPermissions(
  'Store manifest',
  declaredPermissions(storeManifest, 'Store manifest'),
  [internet, background],
);
for (const [name, source] of [
  ['community', communityCapabilities],
  ['store', storeCapabilities],
  ['mock', mockCapabilities],
]) {
  if (!/supportsPasskey:\s*boolean\s*=\s*false/.test(source)) {
    failures.push(`${name} product must not advertise unsupported Passkey access`);
  }
}
if (!/supportsPasskey:\s*boolean\s*=\s*true/.test(passkeyCapabilities)) {
  failures.push('passkey product must advertise the Passkey capability it requests');
}
if (!indexSource.includes(
  "this.mode = ProductCapabilities.supportsPasskey && savedLoginMode === 'passkey' ? 'passkey' : 'native';",
) ||
    !indexSource.includes(
      "if (!ProductCapabilities.supportsPasskey && savedLoginMode === 'passkey')",
    ) ||
    !indexSource.includes("this.store.putSync('mode', 'native');") ||
    !indexSource.includes(
      "if (!ProductCapabilities.supportsPasskey && this.mode === 'passkey') this.mode = 'native';",
    ) ||
    !indexSource.includes('showPasskey: ProductCapabilities.supportsPasskey,')) {
  failures.push('login flow must hide and downgrade Passkey when the product lacks that permission');
}
if (!launchSource.includes('@Prop showPasskey: boolean = false;') ||
    !/if\s*\(this\.showPasskey\)\s*\{[\s\S]*?modeButton\('Pocket ID · Passkey'/.test(launchSource)) {
  failures.push('launch surface must render Passkey only behind showPasskey');
}
if (!/supported:\s*boolean\s*=\s*true/.test(passkeyPushKit)) {
  failures.push('passkey product must retain the community Push Kit capability');
}
if (!/supportsMockFixtures:\s*boolean\s*=\s*false/.test(communityCapabilities) ||
    !/supportsMockFixtures:\s*boolean\s*=\s*false/.test(passkeyCapabilities) ||
    !/supportsMockFixtures:\s*boolean\s*=\s*false/.test(storeCapabilities)) {
  failures.push('community, passkey and store products must not auto-select Mock fixtures');
}
if (!/supportsMockFixtures:\s*boolean\s*=\s*true/.test(mockCapabilities)) {
  failures.push('mock product must auto-select Mock fixtures');
}
if (!/supportsStoreReview:\s*boolean\s*=\s*true/.test(storeCapabilities) ||
    !storeCapabilities.includes("storeReviewOrigin: string = 'https://dsh.dshoh.com'") ||
    !storeCapabilities.includes(
      "'121101C4D6652D089DBED9904A2D3C07E9C4DC28503B92027178493696ECC51F'",
    )) {
  failures.push('store product must expose the exact review capability contract');
}
for (const [name, source] of [
  ['community', communityCapabilities],
  ['passkey', passkeyCapabilities],
  ['mock', mockCapabilities],
]) {
  if (!/supportsStoreReview:\s*boolean\s*=\s*false/.test(source) ||
      !/storeReviewOrigin:\s*string\s*=\s*''/.test(source) ||
      !/storeReviewCredentialSha256:\s*string\s*=\s*''/.test(source)) {
    failures.push(`${name} product must not expose the store review path`);
  }
}
if (!indexSource.includes("import { cryptoFramework } from '@kit.CryptoArchitectureKit'") ||
    !indexSource.includes('storeReviewCredentialMatches') ||
    !indexSource.includes("encoder.encodeInto(origin + '\\n' + credential.trim())") ||
    !indexSource.includes("new StoreShowcaseClient('showcase-plan', true)") ||
    !indexSource.includes("putSync('storeReviewMode', true)") ||
    !indexSource.includes("putSync('storeReviewMode', false)")) {
  failures.push('Index must hash, enter and clear the store review path');
}
if (!entrySource.includes('if (ProductCapabilities.supportsMockFixtures)') ||
    entrySource.includes('storeShowcase === true') ||
    !entrySource.includes("AppStorage.setOrCreate<boolean>('storeShowcase', false)")) {
  failures.push('exported Want parameters must not bypass store review credentials');
}
if (!indexSource.includes('this.storeReviewCredentialMatches(next, this.accessKey)') ||
    !indexSource.includes("getSync('storeReviewMode', false) === true") ||
    !indexSource.includes("AppStorage.setOrCreate<boolean>('nativeUserReduceMotion'") ||
    !indexSource.includes("AppStorage.setOrCreate<boolean>('nativeReduceTransparency'") ||
    !indexSource.includes('NativeExperience.refresh(this.context)')) {
  failures.push('Store review restore, runtime presentation and logout reset must be wired');
}
const reviewCheck = indexSource.indexOf('storeReviewCredentialMatches(next, this.accessKey)');
const realClient = indexSource.indexOf('this.nativeClient = new NativeHarnessClient(next)');
if (reviewCheck < 0 || realClient < 0 || reviewCheck > realClient) {
  failures.push('store review credentials must be checked before any real Host client is created');
}
if (!/private reviewMode:\s*boolean/.test(showcaseSource) ||
    !showcaseSource.includes("new NativeHttpError(402, 'insufficient_balance')") ||
    !/setTimeout\(resolve,\s*1200\)/.test(showcaseSource) ||
    !showcaseSource.includes("this.settingsNamespaceJson('ui-chat')") ||
    !showcaseSource.includes("this.settingsNamespaceJson('ui-conversation')") ||
    !showcaseSource.includes("this.settingsNamespaceJson('permission')") ||
    !showcaseSource.includes("settings_revision_conflict") ||
    !showcaseSource.includes('invalid_settings_revision')) {
  failures.push('store showcase client is missing review balance or mutable settings semantics');
}
const showcaseClass = showcaseSource.slice(
  showcaseSource.indexOf('export class StoreShowcaseClient'),
);
if (!/async uploadAttachment\(/.test(showcaseClass) ||
    showcaseClass.includes('super.uploadAttachment') ||
    showcaseClass.includes("this.origin + '/pocket/api/native/upload'") ||
    !showcaseClass.includes('new NativeUploadResult()')) {
  failures.push('store showcase uploads must remain in memory and never inherit network upload');
}
for (const required of [
  'bundle.installed = true',
  'bundle.installed = false',
  'this.pluginInventory.plugins = this.pluginInventory.plugins.filter',
  'this.automationCatalog.items.push(task)',
  'this.automationCatalog.items = this.automationCatalog.items.filter',
  'schedule_conflict',
]) {
  if (!showcaseClass.includes(required)) {
    failures.push(`store showcase admin state is not mutable: ${required}`);
  }
}
if (!workspaceSource.includes("error.status === 402") ||
    !workspaceSource.includes("error.code === 'insufficient_balance'") ||
    !workspaceSource.includes("this.error = '账户余额不足，请充值后重试'")) {
  failures.push('workspace must map the structured insufficient-balance error');
}
if (!launchSource.includes(".id('launch-login-address')") ||
    !launchSource.includes(".id('launch-login-access-key')")) {
  failures.push('store review login inputs need stable device E2E ids');
}
if (!reviewDriver.includes("$FixtureState = 'showcase-plan'") ||
    !reviewDriver.includes('uitest uiInput click') ||
    !reviewDriver.includes('Query-Node') ||
    !reviewDriver.includes('DSH_STORE_REVIEW_ACCESS_KEY') ||
    !reviewDriver.includes('hdc -t $Device file send') ||
    !reviewDriver.includes('$(cat ') ||
    !reviewDriver.includes('finally') ||
    !reviewDriver.includes('Remove-Item -LiteralPath $localSecret') ||
    reviewDriver.includes('inputText $($key.x) $($key.y) $accessKey')) {
  failures.push('store review device driver must cover entry, interaction and secret handoff');
}
for (const command of [
  'file browser directory and preview mutation',
  'plugin open, toggle, install, update and remove',
  'automation run, pause, create, edit and delete',
  'local persistence and in-session DSH settings mutation',
  'settings revision conflict (executable contract)',
  'structured balance error and draft retention',
  'review restore',
  'logout clearing and cold-relaunch rejection',
]) {
  if (!reviewDriver.includes(command)) {
    failures.push(`store review device driver is missing ${command}`);
  }
}
if (!nativeExperienceSource.includes("'nativeUserReduceMotion'") ||
    !nativeExperienceSource.includes("'nativeReduceTransparency'")) {
  failures.push('review runtime presentation keys must be consumed by NativeExperience');
}
for (const [name, source, required] of [
  ['file browser', fileBrowserSource, [
    ".id('file-entry-' + entry.name)",
    "controlId: 'file-browser-close'",
  ]],
  ['plugins', pluginsSource, [
    ".id('plugin-bundle-toggle-' + bundle.name)",
    ".id('plugin-install-' + bundle.name)",
    ".id('plugin-update')",
    ".id('plugin-remove')",
  ]],
  ['automation', automationSource, [
    "controlId: 'automation-create'",
    ".id('automation-active')",
    ".id('automation-run')",
    ".id('automation-delete')",
  ]],
  ['settings', settingsSource, [
    ".id('settings-open-' + page)",
    ".id('settings-notification-' + category + '-' + levelValue)",
    ".id('settings-action-' + command)",
    "controlId: 'settings-back'",
  ]],
]) {
  for (const token of required) {
    if (!source.includes(token)) failures.push(`${name} review driver target is missing: ${token}`);
  }
}
if (communityName !== 'DSH Harmony') {
  failures.push('community product display name must be DSH Harmony');
}
if (passkeyName !== 'DSH Harmony') {
  failures.push('passkey product display name must be DSH Harmony');
}
if (mockName !== 'DSH Harmony') {
  failures.push('mock product display name must be DSH Harmony');
}
if (!storeName || /harmony/i.test(storeName)) {
  failures.push('store product display name must be non-empty and must not contain Harmony');
}
if (!buildInfo.includes('ProductCapabilities.appDisplayName') ||
    !/static\s+readonly\s+appName\s*:\s*string\s*=\s*ProductCapabilities\.appDisplayName/.test(buildInfo)) {
  failures.push('BuildInfo must derive the display name from ProductCapabilities');
}
if (!Array.isArray(appStrings.string) ||
    appStrings.string.find((entry) => entry.name === 'app_name')?.value !== 'DSH Harmony') {
  failures.push('source launcher name must remain the default DSH Harmony value');
}
if (!buildScript.includes('appDisplayName') ||
    !buildScript.includes("$capabilityRoot = if ($buildProduct -eq 'default') { 'community' }") ||
    !buildScript.includes('AppScope/resources/base/element/string.json') ||
    !buildScript.includes('restoreAppStrings') ||
    !buildScript.includes('[IO.File]::WriteAllBytes($appStrings, $restoreAppStrings)') ||
    !/try\s*\{[\s\S]*?ReadAllBytes\(\$appStrings\)[\s\S]*?\}\s*finally\s*\{[\s\S]*?WriteAllBytes\(\$appStrings, \$restoreAppStrings\)/s.test(buildScript)) {
  failures.push('build script must sync and restore the launcher name from the selected product');
}
const manifestStageIndex = buildScript.indexOf(
  "if ($buildProduct -eq 'store' -or $buildProduct -eq 'passkey')",
);
const manifestRestoreIndex = buildScript.indexOf(
  '[IO.File]::WriteAllBytes($manifest, $restoreManifest)',
);
const manifestFinallyIndex = buildScript.lastIndexOf(
  '} finally {',
  manifestRestoreIndex,
);
if (!buildScript.includes("'community','default','passkey','store','mock'") ||
    !buildScript.includes('variants/passkey/module.json5') ||
    !buildScript.includes("$variantManifest = if ($buildProduct -eq 'store') { $storeManifest } else { $passkeyManifest }") ||
    manifestStageIndex < 0 ||
    manifestFinallyIndex <= manifestStageIndex ||
    manifestRestoreIndex <= manifestStageIndex ||
    !buildScript.includes('[IO.File]::ReadAllBytes($manifest)') ||
    !buildScript.includes('Copy-Item -LiteralPath $variantManifest -Destination $manifest -Force')) {
  failures.push('build script must stage and restore the store and passkey manifests');
}
if (!entryBuildProfile.includes('"name": "passkey"') ||
    !entryBuildProfile.includes('./src/passkey')) {
  failures.push('entry build profile must declare the passkey target and source root');
}
if ((exampleBuildProfile.match(/"name": "passkey"/g) || []).length < 2) {
  failures.push('example build profile must declare the passkey product and target');
}
if (!entryBuildProfile.includes('"name": "mock"') ||
    !entryBuildProfile.includes('./src/mock')) {
  failures.push('entry build profile must declare the mock target and source root');
}
if (!exampleBuildProfile.includes('"name": "mock"')) {
  failures.push('example build profile must declare the mock product and target');
}
if (!appConfig.includes('"icon": "$media:app_layered_image"')) {
  failures.push('app config must reference the layered launcher icon');
}
for (const manifest of [mainManifest, passkeyManifest, storeManifest]) {
  if (!manifest.includes('"icon": "$media:app_layered_image"')) {
    failures.push('entry Ability must reference the layered launcher icon');
  }
}
if (
  layeredImage['layered-image']?.foreground !== '$media:app_icon_foreground' ||
  layeredImage['layered-image']?.background !== '$media:app_icon_background'
) {
  failures.push('layered icon must reference its foreground and background PNGs');
}

if (failures.length) {
  console.error(failures.join('\n'));
  process.exit(1);
}

console.log('HarmonyOS product capability contract passed');
