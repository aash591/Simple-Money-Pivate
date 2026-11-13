# Brand icon sources

CRED uses the original transparent vertical light/dark SVG logos from its
[official brand kit](https://newsroom.cred.club/brand/), with the shield and
wordmark preserved.

Prime Video uses the transparent blue logo from
[Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Prime_Video_logo_(2024).svg),
with original paths and color preserved.

JioHotstar uses the transparent star symbol from
[Dashboard Icons](https://github.com/homarr-labs/dashboard-icons/blob/main/png/jiohotstar.png).
ZEE5 uses mark paths from its
[official SVG](https://www.zee5.com/images/ZEE5_logo.svg?ver=7.1.7), without the
background rectangle, in monochrome black and white theme variants.

The mark-only bank assets use high-resolution transparent symbol artwork from
[CompaniesLogo](https://companieslogo.com/) where available. The BCA, BTN, and
Mandiri vectors are isolated from original logo SVGs hosted by
[Wikimedia Commons](https://commons.wikimedia.org/); their wordmark paths are
excluded from the generated assets.

The mark-only `uco`, `ksfe`, and `manappuram` vectors were reconstructed from
high-resolution original logo references found through image search. The
`keralagramin` SVG embeds isolated source artwork from the same research.

Bajaj Finance uses the standalone symbol from
[CompaniesLogo](https://companieslogo.com/bajaj-finance/logo/). The source's
blue tile is removed and its white reverse mark is rendered in the same
official blue as a 256px transparent WebP. Regenerate it from `app/` with
`node tool/fetch_brand_icons.mjs --only bajajfinance`.

The Equitas and Kotak 811 marks were recreated from high-resolution bank and
press references. Amazon and Kotak Mahindra use transparent symbol assets from
CompaniesLogo. The OpenAI Blossom follows OpenAI's current official design
guidelines and uses a mark-only Wikimedia vector. Flipkart, Microsoft, Adobe,
Domino's, and Myntra are transparent mark-only reconstructions; no wordmark
fallbacks are offered in the picker.

All other SVGs in this directory are from [Simple Icons](https://github.com/simple-icons/simple-icons), licensed CC0.
Brand names and marks remain their respective owners' trademarks and are used
only to identify a user's selected financial institution or service.

Meesho uses the transparent symbol SVG from
[CompaniesLogo](https://companieslogo.com/meesho/logo/).
Disney+ uses the transparent original logo from
[Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Disney%2B_2024.svg).
Both use transparent 256px lossy WebP canvases (quality 90, alpha quality 100).
Regenerate only these assets with `node tool/fetch_brand_icons.mjs --only meesho disneyplus`
from `app/`, and retain copies in `icons/icon_packs_raw/brands/`.

## Indian internet providers

These original logos are sourced from the providers' own websites:
- [Kerala Vision Broadband](https://keralavisionisp.com/) (`assets/logo-Dnpp9r7N.png`).
- [ACT Fibernet](https://www.actcorp.in/) (`themes/custom/actcorp/logo.svg`); the visible white canvas is removed, preserving the mark and clipping path.
- [Excitel](https://www.excitel.com/) (`wp-content/uploads/2022/07/logo-excitel.png`).
- [Hathway](https://www.hathway.com/) (`home_images/logo.svg`).
- [Tata Play Fiber](https://www.tataplayfiber.com/) (`themes/custom/tpf_combine/logo.svg`); monochrome black for light surfaces, original white for dark surfaces.
- [YOU Broadband](https://youbroadband.in/) (`images/logo.png`), preserving its original badge artwork.

Assets use 256px lossy WebP (q90, alpha_q100); copies are retained under
`icons/icon_packs_raw/brands/`. Regenerate from `app/`:
`node tool/fetch_brand_icons.mjs --only keralavision actfibernet excitel hathway tataplayfiber youbroadband`.

Kerala Vision and Excitel now use only their original standalone symbols,
isolated from the horizontal source artwork. ACT uses only its original A
path (excluding the C and T). Symbol isolation is reproducible in the fetch
script, allowing these marks to fill square tiles without tiny side text.

The latest Kerala Vision and Excitel assets are clean vector reconstructions
of their symbols in `MARK_ONLY_SVGS`, replacing the earlier raster crops.
Kerala Vision's metallic ring is simplified to a flat outline for small tiles.
ACT retains its complete official ACT wordmark on a transparent square canvas,
replacing the isolated A. These treatments supersede the earlier crop notes.

Latest source correction: hand-drawn Kerala Vision and Excitel reconstructions
have been removed. Kerala Vision uses the 512px original emblem from its
[Google Play listing](https://play.google.com/store/apps/details?id=com.nexge.kcclvoip),
with the cyan background and Voice label excluded. Excitel uses the original
symbol isolated from its [3840px official banner](https://www.excitel.com/wp-content/uploads/2025/04/Excitel_1920x720_2-1-1.png),
rendered in the official orange. Original downloads are retained in
`icons/isp_sources/`; crop/background processing is in the fetch script.
This supersedes the reconstruction notes above.

The reviewed worldwide-bank batch is generated from the original Commons and
Simple Icons sources recorded per institution in
`app/tool/fetch_brand_icons.mjs`. It contains no favicon, initials, or generated
logo fallbacks; raw WebP masters mirror the approved bundled assets.
Horizontal and stacked source lockups are reduced to their standalone identity
symbols. The reproducible crops remove bank names, slogans, presentation
rectangles, and unrelated source backgrounds while retaining intentional
original badges such as BAAC, CIMB Thai, and GTBank.

The second worldwide-bank batch (Ethiopia, the Gulf, Sri Lanka,
Tanzania, Thailand and US banks) uses the same `renderVisual` pipeline in
`app/tool/fetch_brand_icons.mjs`: edge-connected white is removed, the artwork
is trimmed, and lockups are cropped to the main symbol via `VISUAL_CROPS`.
Original downloads are retained in `icons/bank_sources/`; the 256px WebP masters
here mirror the bundled assets.
