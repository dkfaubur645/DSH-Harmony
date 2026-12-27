# DSH Harmony Mobile

![DSH Harmony](AppScope/resources/base/media/app_icon.svg)

[简体中文](README.md)

The HarmonyOS native project lives here. The repository root README covers the product, login, plugin and notifications; this page focuses on builds and signing.

## Products

| Product | Push Kit | Background notifications | Use |
| --- | --- | --- | --- |
| `community` | Included | Delivered by Push Kit | Community self-signed and local-install build; no restricted FIDO2 ACL |
| `passkey` | Included | Delivered by Push Kit | Explicit Passkey build; its signing Profile must include the FIDO2 ACL |
| `store` | Push Kit SDK excluded | Optional monitoring for active tasks | AppGallery and regular developer builds |
| `mock` | Excluded | Not applicable | Frontend development and device automation; deterministic local data with no network |

`community`, `passkey` and `mock` display **DSH Harmony**; the `store` product displays
**DSH Mobile**. Each target owns its display name through
`ProductCapabilities.appDisplayName`. The build script synchronizes the launcher
`app_name` resource and restores the source resource after the build. The bundle
name defaults to `io.github.stlin256.dshharmony`. Register this app in Huawei
Developer Console before requesting app signing or Push Kit capabilities. This
repository does not contain signing material, service accounts or developer
credentials.

Self-signers can pass their own name at compile time:

```powershell
.\scripts\build-harmony.ps1 -Product community -BuildMode release `
  -BundleName io.github.example.dshharmony
```

`-BundleName` temporarily updates `AppScope/app.json5` and any product
`bundleName` in the ignored `build-profile.json5`, then restores both files
byte-for-byte on success or failure. The name is compiled into
`ets/modules.abc`, so changing only the packed `module.json` afterward is
unsupported. Local `signingConfigs` must use a Profile issued for the new name,
or be cleared together with each product's `signingConfig` to produce an
unsigned HAP. See [release packaging](../docs/RELEASE-PACKAGING.md) for
standalone signing without DevEco Studio, restricted permissions,
certificate-chain order and HAP ZIP rules.

The community build reuses the HarmonyOS `default` target internally so existing
signing material and upgrade paths keep working. Product scripts expose it as
`community`. The main manifest requests only `INTERNET` and
`KEEP_BACKGROUND_RUNNING`, allowing ordinary debug certificates to re-sign and
install it. `passkey` has its own capability root and temporarily stages the
manifest that requests `ACCESS_FIDO2_ONLINEAUTH`. A certificate or Profile
without that restricted ACL cannot install the `passkey` build.

## Build locally

1. Install DevEco Studio with SDK 26.
2. Copy `build-profile.example.json5` to the ignored local `build-profile.json5` and configure signing. Keep private keys outside Git.
3. Run the product build script from the repository root. It synchronizes the
   launcher name, checks Mock coverage and restores temporary resource changes:

```powershell
.\scripts\build-harmony.ps1 -Product community -BuildMode release
.\scripts\build-harmony.ps1 -Product passkey -BuildMode release
.\scripts\build-harmony.ps1 -Product store -BuildMode release
.\scripts\build-harmony.ps1 -Product mock -BuildMode release
```

Append `-BundleName io.github.example.dshharmony` to use your own bundle name.
The parameter also works with `-BuildMode debug` and `-AssembleApp`.

To use the DevEco CLI directly, run from the Harmony project directory. The
community, store and mock builds use their safe default manifests. The
`passkey` product must be built through
`scripts/build-harmony.ps1 -Product passkey` because the wrapper stages its
permission manifest before compilation:

```sh
devecocli signature generate --product default
devecocli signature generate --product store
devecocli signature generate --product mock
devecocli build --product default --build-mode release
devecocli build --product store --build-mode release
devecocli build --product mock --build-mode release
```

Install on the connected device with `devecocli run --module entry@default --product default --build-mode release --skip-build`. The Mock artifact is `entry/build/mock/outputs/mock/entry-mock-signed.hap`.

Every build must pass:

```sh
node ../scripts/verify-mock-coverage.mjs
```

Every user-visible frontend feature must add a deterministic Mock state, a visual or interaction driver, an entry in `docs/testing/mock-feature-manifest.json`, and device E2E rows. The coverage gate rejects production UI work without that evidence.

## Notifications

The server plugin stores task names and a status-only projection. The `community` build uses Push Kit for completion, failure and approval reminders. The `store` build does not request Push Kit tokens. If the user enables “Monitor active tasks in background,” it requests a visible long-running task only while a task is active, polls the status, then stops. Tapping a notification opens its session.

Never commit real service URLs, credentials, signing profiles or Push Kit service-account files.
