# Community installability and explicit Passkey variant E2E

| ID | Scenario | Expected | Evidence |
| --- | --- | --- | --- |
| ACL2-01 | Inspect all source manifests and product capabilities | `community/default`, `store` and `mock` request only `INTERNET` and `KEEP_BACKGROUND_RUNNING`; only `passkey` requests FIDO2 and advertises Passkey | Passed static contract; `node scripts/verify-harmony-product-variants.mjs` |
| ACL2-02 | Build `community`, `store`, `mock` and authorized `passkey` artifacts and inspect packaged `module.json` | First three contain the two safe permissions; Passkey additionally contains `ACCESS_FIDO2_ONLINEAUTH` | Pending; requires fresh product builds and an ACL-authorized Passkey Profile |
| ACL2-03 | Re-sign the community Release HAP with an ordinary debug certificate and install it | Installation completes without `9568289` or a permission grant failure | Pending; requires a physical device |
| ACL2-04 | Launch the installed community HAP | Login offers only native access-key mode; a persisted Passkey selection resolves to native | Pending; requires the ACL2-03 HAP |
| ACL2-05 | Build and install with an ACL-authorized Profile, then launch the Passkey product | Passkey option is visible and a real system verification can sign in | Pending; requires an authorized Profile and physical device |
| ACL2-06 | Launch the rebuilt Store product | Only native login is offered; a persisted Passkey selection resolves to native | Pending; requires a fresh Store HAP and physical device |
| ACL2-07 | Run the Store package check | The `.app` permission list matches the release Profile and the FIDO2 item is absent | Pending; requires the rebuilt Store `.app` and AppGallery upload |

No device row may be promoted from source checks, Mock coverage, a static HAP
inspection or an artifact produced before the 2026-12-27 permission split.
