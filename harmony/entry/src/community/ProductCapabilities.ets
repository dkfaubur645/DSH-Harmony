/** Ordinary community build: no restricted FIDO2 ACL is requested. */
export class ProductCapabilities {
  static readonly appDisplayName: string = 'DSH Harmony';
  static readonly supportsPasskey: boolean = false;
  static readonly supportsMockFixtures: boolean = false;
  static readonly supportsStoreReview: boolean = false;
  static readonly storeReviewOrigin: string = '';
  static readonly storeReviewCredentialSha256: string = '';
}
