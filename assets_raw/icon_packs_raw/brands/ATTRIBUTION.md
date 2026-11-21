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
from `app/`, and retain copies in `assets_raw/icon_packs_raw/logos/`.

## Indian internet providers

These original logos are sourced from the providers' own websites:
- [Kerala Vision Broadband](https://keralavisionisp.com/) (`assets/logo-Dnpp9r7N.png`).
- [ACT Fibernet](https://www.actcorp.in/) (`themes/custom/actcorp/logo.svg`); the visible white canvas is removed, preserving the mark and clipping path.
- [Excitel](https://www.excitel.com/) (`wp-content/uploads/2022/07/logo-excitel.png`).
- [Hathway](https://www.hathway.com/) (`home_images/logo.svg`).
- [Tata Play Fiber](https://www.tataplayfiber.com/) (`themes/custom/tpf_combine/logo.svg`); monochrome black for light surfaces, original white for dark surfaces.
- [YOU Broadband](https://youbroadband.in/) (`images/logo.png`), preserving its original badge artwork.

Assets use 256px lossy WebP (q90, alpha_q100); copies are retained under
`assets_raw/icon_packs_raw/logos/`. Regenerate from `app/`:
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

Theme-specific companions are provided only for marks that lose contrast on
the app's dark surfaces. Banque Saudi Fransi, Goldman Sachs, Investec, and
Morgan Stanley retain their normal transparent artwork in light mode and use
white-on-transparent `_dark.webp` companions in dark mode.

ESAF Small Finance Bank uses the blue community emblem and red ESAF wordmark from the
[original Wikimedia Commons SVG](https://commons.wikimedia.org/wiki/File:ESAF_Bank_Logo.svg).
The original paths are stacked symbol-over-wordmark so both remain large and
readable on the square picker tile; the long bank name and tagline are excluded.
The reproducible composition is in `app/tool/fetch_brand_icons.mjs`, and the
downloaded SVG is retained under `icons/bank_sources/`.

### Major banks: United States, United Kingdom, Indonesia, and Africa

The November 2026 regional expansion adds major consumer and institutional
banks from the United States and United Kingdom, Indonesia's next five largest
banks beyond the existing top five, and African groups represented in the
2026 top-30 ranking. The exact source URL or Wikimedia filename for every bank
is recorded beside its stable key in `app/tool/fetch_brand_icons.mjs`.

Most originals come from official bank sites, Simple Icons, CompaniesLogo, or
Wikimedia's 500px standard thumbnail service. Official-site sources include
FNB, Nedbank, Northern Trust, and Crédit Populaire d’Algérie. Standalone marks
from wide lockups are isolated reproducibly with `VISUAL_CROPS`; no initials,
AI artwork, favicon, or hand-drawn replacement is used. Compact official
identities that have no separate symbol remain intact. Santander UK and HSBC
USA reuse the corresponding approved Santander and HSBC artwork, while
Standard Chartered UK reuses the existing Standard Chartered mark.

All outputs are transparent 256px WebPs (q90, alpha_q100), mirrored from the
approved bundled assets, and reviewed as square tiles on light and dark
surfaces. The full institution list is maintained by the generator catalog.

### Square-tile corrections

Bancoagrícola's standalone three-bar mark and Lloyds' black-horse emblem come
from their official Google Play app artwork:
[Bancoagrícola](https://play.google.com/store/apps/details?id=com.bancoagricola.bancamovil)
and [Lloyds](https://play.google.com/store/apps/details?id=com.grppl.android.shell.CMBlloydsTSB73).
BRAC Bank, Zemen Bank, Emirates NBD, UOB, SABB, Saudi National Bank, National
Savings Bank, KCB, Virgin Money, Bank of Scotland, Opay, and Santander UK use
the standalone symbols isolated from the original sources recorded in
`app/tool/fetch_brand_icons.mjs`. Side wordmarks, slogans, app labels, and
presentation backgrounds are excluded.
Emirates NBD uses its blue standalone brandmark from the bank's
[official brand-assets page](https://www.emiratesnbd.com/en/brand-assets),
replacing the obsolete 216px horizontal JPEG.
Bancoagrícola, Lloyds, Emirates NBD, and Bank of Scotland have white reverse
companions for dark tiles. Virgin Money's dark companion restores the white
knockout wordmark inside its original red circle.

### Cutoff audit corrections

The November 2026 edge audit replaces the truncated CPA Algeria website
lockup with the complete emblem from the bank's
[official CPA Mobile Google Play listing](https://play.google.com/store/apps/details?id=com.beyn.sela.cpa).
FirstBank Nigeria, M&T, Mandiri, BTN, Zenith Bank, First Abu Dhabi Bank,
Commercial Bank of Ceylon, and Jaiz Bank use corrected retained-source crops
and transparent export margins. The transformations are recorded in
`app/tool/fetch_brand_icons.mjs`; no logo was redrawn or generated with AI.


### Brokers and investing platforms (Portfolio)

The Portfolio screen offers a logo for each broker or platform. None of these
has a vector source in Simple Icons, and where Wikimedia Commons has one it is
an older logo than the one the broker uses today, so each uses the **official app icon from the broker's own Google Play listing**,
downloaded at original size (the 512px files are kept in
`icons/broker_sources/`) and exported unchanged to a 256px WebP by
`tool/fetch_brand_icons.mjs` (`source: 'raster'`). They are registered as banks
under their country, so they appear in the same per-country picker sections.

- Groww (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.nextbillion.groww)
- Upstox (India): [Google Play listing](https://play.google.com/store/apps/details?id=in.upstox.app)
- Angel One (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.msf.angelmobile)
- ICICI Direct (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.icicidirect.idirectsuper)
- HDFC Securities (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.cloudtradetech.sky)
- Kotak Neo (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.kotak.neo)
- Dhan (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.dhan.live)
- Paytm Money (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.paytmmoney)
- Fidelity Investments (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.fidelity.android)
- E*TRADE (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.etrade.mobilepro.activity)
- Vanguard (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.vanguard)
- Interactive Brokers (United States): [Google Play listing](https://play.google.com/store/apps/details?id=atws.app)
- Webull (United States): [Google Play listing](https://play.google.com/store/apps/details?id=org.dayup.stocks)
- Merrill Edge (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.ml.mobile.edge)
- SoFi (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.sofi.mobile)
- Trading 212 (United Kingdom): [Google Play listing](https://play.google.com/store/apps/details?id=com.avuscapital.trading212)
- AJ Bell (United Kingdom): [Google Play listing](https://play.google.com/store/apps/details?id=com.apadmi.AJBell)
- eToro (Israel): [Google Play listing](https://play.google.com/store/apps/details?id=com.etoro.openbook)
- Trade Republic (Germany): [Google Play listing](https://play.google.com/store/apps/details?id=de.traderepublic.app)
- DEGIRO (Germany): [Google Play listing](https://play.google.com/store/apps/details?id=nl.degiro.trader)
- Questrade (Canada): [Google Play listing](https://play.google.com/store/apps/details?id=com.questrade.questmobile)
- Wealthsimple (Canada): [Google Play listing](https://play.google.com/store/apps/details?id=com.wealthsimple.trade)
- CommSec (Australia): [Google Play listing](https://play.google.com/store/apps/details?id=au.com.commsec.android.CommSec)
- Stake (Australia): [Google Play listing](https://play.google.com/store/apps/details?id=com.stake.stake)
- Tiger Brokers (Singapore): [Google Play listing](https://play.google.com/store/apps/details?id=com.tigerbrokers.stock)
- XP Investimentos (Brazil): [Google Play listing](https://play.google.com/store/apps/details?id=br.com.xp.carteira)

Notes:
- The app tiles are full-bleed squares, so they keep their tile exactly as the
  publisher drew it; nothing was cropped, recoloured, or redrawn.
- XP Investimentos' tile is black with white lettering and would vanish on
  dark surfaces, so it has a `_dark` companion with the two swapped (the
  brand's white-tile form); see `tool/generate_brand_dark_variants.mjs`.
- Listings were checked by app name and publisher before use. A first guess
  for Vanguard resolved to an unrelated app and 5paisa's listing carried an
  outdated icon, so those were replaced or left out.
- Zerodha and Robinhood were already bundled (Simple Icons) and are unchanged.

Crypto exchanges, wallets and more brokers (official Google Play app icons, full-bleed tiles kept as drawn; listings checked by app name):
- Kraken (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.kraken.invest.app)
- Bybit (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.bybit.app)
- OKX (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.okinc.okex.gp)
- KuCoin (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.kubi.kucoin)
- Bitget (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.bitget.exchange)
- Gemini (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.gemini.android.app)
- Crypto.com (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=co.mona.android)
- Bitstamp (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=net.bitstamp.app)
- MEXC (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.mexcpro.client)
- Gate (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.gateio.gateio)
- HTX (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=pro.huobi)
- Bitpanda (Austria): [Google Play listing](https://play.google.com/store/apps/details?id=com.bitpanda.bitpanda)
- Upbit (South Korea): [Google Play listing](https://play.google.com/store/apps/details?id=com.dunamu.exchange)
- Bithumb (South Korea): [Google Play listing](https://play.google.com/store/apps/details?id=com.btckorea.bithumb)
- Coincheck (Japan): [Google Play listing](https://play.google.com/store/apps/details?id=jp.coincheck.android)
- CoinDCX (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.coindcx.btc)
- WazirX (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.wrx.wazirx)
- CoinSwitch (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.coinswitch.kuber)
- VALR (South Africa): [Google Play listing](https://play.google.com/store/apps/details?id=com.valr.app)
- Mercado Bitcoin (Brazil): [Google Play listing](https://play.google.com/store/apps/details?id=br.com.mercadobitcoin.android)
- MetaMask (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=io.metamask)
- Trust Wallet (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.wallet.crypto.trustapp)
- Ledger (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.ledger.live)
- Trezor (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=io.trezor.suite)
- Phantom (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=app.phantom)
- Exodus (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=exodusmovement.exodus)
- Coinbase Wallet (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=org.toshi)
- Rainbow (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=me.rainbow)
- SafePal (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=io.safepal.wallet)
- Atomic Wallet (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=io.atomicwallet)
- Bitcoin.com Wallet (crypto exchange / wallet, worldwide): [Google Play listing](https://play.google.com/store/apps/details?id=com.bitcoin.mwallet)
- moomoo (Hong Kong): [Google Play listing](https://play.google.com/store/apps/details?id=com.moomoo.trade)
- Futubull (Hong Kong): [Google Play listing](https://play.google.com/store/apps/details?id=cn.futu.trader)
- Firstrade (United States): [Google Play listing](https://play.google.com/store/apps/details?id=com.firstrade.android)
- Motilal Oswal (India): [Google Play listing](https://play.google.com/store/apps/details?id=com.mosl.mobile)
- INDmoney (India): [Google Play listing](https://play.google.com/store/apps/details?id=in.indwealth)
- Black tiles (OKX, Bybit, Ledger, INDmoney) have a `_dark` companion with black and white swapped.

More brokers and exchanges (second batch):
- Play Store app icons: Public, FYERS, interactive investor, IIFL, Kuvera, tastytrade, Plus500 (futures app icon), BingX, Bitfinex; same treatment as above. Sharekhan (rebranded Mirae Asset) and 5paisa (generic "Alpha" card art) were tried and left out because their icons don't read as the brand.
- Wikimedia Commons originals, cropped to fit a square tile: Saxo (Saxo Bank logo.svg, the tile as drawn), IG (IG Group logo.svg), Hargreaves Lansdown (Hargreaves Lansdown logo.svg, its two-line wordmark, as it has no symbol), Scalable Capital (Scalable Capital Logo 2024.svg, the teal S on its dark tile, wordmark dropped), Bitso (Logo de Bitso.svg, symbol only). Crops live in `BANK_MARK_CROPS` in `tool/fetch_brand_icons.mjs`.
- Dark companions: Bitso and Hargreaves Lansdown (white), Plus500 and others need none.
- Not found: Freetrade, Mudrex, Luno, Bitkub (no usable large original).
