# Resource provenance and redistribution review

Scope: candidate source after security hardening, baseline `d0d7e5b317f687382cc5ded107ddeaf1a2653780`. The repository MIT license is not evidence that third-party assets are licensed under MIT.

| Resource | Evidence | Candidate disposition |
| --- | --- | --- |
| OpenSans.ttf | Git blob c9cf7ed9ed1108d475c2fef9a37357db997a108f; initial commit 13650ea439d960a9e544f1f89655091d6eb47220. Existing short Apache-2.0 notice is not independent proof of this binary's origin or complete license. | Removed from current source copies and candidate bundle; use system font. Original remains in Git history and previous releases. |
| img_keyboard_bg.png | Git blob 80f26c9aace6ad8d1eb46ba8bca8f1901a438826; initial commit above. Origin and redistribution permission not established. | Removed from current copies and candidate bundle; use CSS geometry/background. |
| logo.svg | Blob 1e4c5f469cab6834d50ba542eec026ff59d86ca1; first recorded change 9530fe4c254f3baf88a93a2d3b983d5afe875df6. Source SVG is present; authorship not independently established. | Retained; maintainer provenance confirmation required before release. |
| Keyrox.icns / app_icon.svg | Blobs 8aac46336de5f4aa4ad63b76d4ea821974f264e8 / 1f01b87c883cc54e64ed06acf095a29c500c44ee. Source SVG exists; binary generation and ownership not independently established. | ICNS retained; SVG not copied into bundle. Confirm origin before release. |
| keys.json / ui/keys.js | Layout data and hardware mappings present in Git; keys.json introduced in initial commit. No independent proof of original data source or redistribution terms. | Keep working keys.js unchanged. Confirm provenance and protocol evidence before release. |
| docs/screenshot.png | Historical project screenshot; may depict previous assets. | Not copied into application bundle. Confirm rights before public distribution claims. |

Do not infer infringement from missing provenance. Obtain source URLs, licenses, author confirmation or original generation records for retained resources. If evidence cannot be established, replace affected resources with independently authored equivalents. No Git history rewrite or modification of historical releases was performed. The prior notice is available in the baseline Git tree.

The new bundle allowlist copies only the necessary icon, logo, UI source, launch agent template and licensing/provenance documents. The CSS-rendered keyboard retains existing key positions and HID indices. Physical device validation is separate. This is a technical inventory, not legal certification.
