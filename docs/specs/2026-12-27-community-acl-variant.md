# Community ACL-safe product and explicit Passkey variant

Date: 2026-12-27

## Permission matrix

| Product | Manifest | FIDO2 ACL | Passkey capability | Ordinary debug signing |
| --- | --- | --- | --- | --- |
| `community` / `default` | main | No | `false` | Supported |
| `passkey` | `variants/passkey/module.json5` | Yes | `true` | Requires an ACL-authorized Profile |
| `store` | `variants/store/module.json5` | No | `false` | Supported |
| `mock` | main | No | `false` | Supported |

Every manifest retains `ohos.permission.INTERNET` and
`ohos.permission.KEEP_BACKGROUND_RUNNING`. No product may silently add a
different permission through a target-specific source root, because Hvigor
uses the shared `entry/src/main/module.json5` for module metadata.

## Source and build contract

The canonical main manifest is ACL-safe. It serves `community` through the
existing `default` target and serves `mock`. `store` continues to stage
`variants/store/module.json5`. The opt-in `passkey` product uses a new
`entry/src/passkey` capability root with Passkey and Push Kit enabled, and stages
`variants/passkey/module.json5`.

`scripts/build-harmony.ps1` stages only the manifest for the selected product:

- `store` stages the store manifest;
- `passkey` stages the Passkey manifest;
- `community`, `default` and `mock` use the canonical main manifest.

The previous bytes of `entry/src/main/module.json5` are restored in the outer
`finally` block after both successful and failed builds. The existing display
name staging and restore behavior remains unchanged.

`harmony/entry/build-profile.json5` adds the `passkey` target with
`./src/passkey`. `harmony/build-profile.example.json5` adds the matching
`passkey` product and target mapping. A local ignored `build-profile.json5`
created before this change must merge the two entries and assign its existing
authorized signing configuration to the `passkey` product. Existing
`community`, `store` and `mock` entries do not change.

The Passkey product keeps the existing bundle name so an authorized
self-signed install can replace or update a community install without changing
the application identity. Ordinary community users never need the restricted
permission. Store compliance is unchanged because the store manifest still
omits FIDO2.

## Verification

`scripts/verify-harmony-product-variants.mjs` parses all three module manifests
and asserts exact permission sets, matches each product capability to its
manifest, verifies Passkey and store-review isolation, checks the new target
mappings, and checks the wrapper's Passkey staging plus finally-based restore.
`scripts/verify-mock-coverage.mjs` continues to accept the Mock build gate.

Run `node scripts/verify-harmony-product-variants.mjs` and
`node scripts/verify-mock-coverage.mjs` after this change. A complete native
change builds `community`, `store` and `mock`; `passkey` builds when the local
Profile includes the FIDO2 ACL. Device installation, Store login visibility,
Passkey visibility with an authorized Profile, and AppGallery acceptance
remain environment-bound until a matching HAP provides evidence. Track those
rows in
[`2026-12-27-community-acl-variant-e2e.md`](../testing/2026-12-27-community-acl-variant-e2e.md).
