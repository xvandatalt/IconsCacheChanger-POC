# IconsCacheChanger-POC

Proof-of-Concept TrollStore app for changing the **Safari** (`com.apple.mobilesafari`) icon directly inside iOS's `com.apple.IconsCache` (`store.index` + `.isdata` files) without WebClips and without modifying app bundles.

## How It Works
1. Uses private `IconServices.framework` (`[[ISIcon alloc] initWithBundleIdentifier:@"com.apple.mobilesafari"]` -> `[icon digest]`) to obtain Safari's 16-byte `key_uuid`.
2. Scans `/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache/store.index` for all active entries matching `key_uuid` to find every `.isdata` variant (`60x60 @3x`, `29x29 @3x`, masked & unmasked).
3. Backs up each original `.isdata` file, keeps its 32-byte header intact, renders the replacement image as uncompressed RGBA8888, preserves Apple's original squircle alpha mask for masked variants, and atomically writes the file via a TrollStore `root` helper (`persona-mgmt`).
4. Restarts `iconservicesagent` + `SpringBoard` (Respring) to reload the icon.

## Usage (TrollStore)
1. Download `IconsCacheChanger-POC.tipa` (or `.ipa`) from the **Actions** tab.
2. Install it via **TrollStore**.
3. Open **IconsCache POC**:
   - Tap **1. Scan Safari in IconsCache** to verify it locates and decodes Safari's cached `.isdata` files.
   - *(Optional)* Tap **2. Pick Custom Icon (Photos)** to pick your own image, or use the built-in purple/gold `POC` test icon.
   - Tap **3. Apply Icon to Safari Cache**.
   - Tap **Respring** to see Safari's new icon on the Home Screen & Settings.
   - Tap **Restore Backup** + **Respring** anytime to revert.
