# DAWN Brand & Icon Design Guidelines

**Document version:** 1.1\
**Status:** Brand direction approved; blue-and-gold icon palette is the current preferred direction\
**Scope:** DAWN brand concept and the first two product icons: DAWN
Wallet and DAWN Trade

------------------------------------------------------------------------

## 1. Brand overview

### Brand name

**DAWN**

"Dawn" means the beginning of a new day: a fresh start, a new horizon,
and a sense of possibility.

### Brand ambition

DAWN is intended to grow beyond a single crypto wallet into a minimal,
capable digital-asset superapp.

The first product is **DAWN Wallet**. Over time, the product family may
expand to include trading, earning, discovery, payments, and other
digital-asset experiences.

The brand should remain relevant even if the product scope expands or
the terminology and trends of the crypto industry change.

### Brand positioning

A simple, powerful, user-centred home for digital assets.

The intended experience combines:

-   **Minimal:** clear, calm, uncluttered, and easy to understand.
-   **Powerful:** capable enough for advanced digital-asset use cases.
-   **User-controlled:** built around users' ownership and control of
    their assets.
-   **Extensible:** able to support multiple products and services under
    one coherent brand.

### Brand character

-   Modern, not trendy
-   Confident, not loud
-   Premium, not ornamental
-   Approachable, not childish
-   Technological, but not excessively "cyberpunk"
-   Simple on the surface, powerful underneath

### Brand line / messaging territory

A possible brand expression is:

> A new dawn for digital assets.

This is a working tagline, not a mandatory part of every product lockup.

The acronym expansion of DAWN is deliberately not fixed. The name should
primarily function as a standalone brand rather than depend on an
artificial expansion.

------------------------------------------------------------------------

## 2. Product-family architecture

DAWN is the parent brand. Product names follow a consistent
`DAWN + product` pattern.

  -----------------------------------------------------------------------
  Product                 Primary role            Icon metaphor
  ----------------------- ----------------------- -----------------------
  DAWN Wallet             Assets, ownership,      Three coins inside the
                          wallet management       DAWN "D"

  DAWN Trade              Trading, markets, price Three candlesticks
                          movement                inside the DAWN "D"

  DAWN Earn               Staking, lending, yield To be designed
                          and asset growth        

  DAWN Explore            Discovery of assets,    To be designed
                          applications and        
                          opportunities           

  DAWN Pay                Payments and transfers  To be designed

  DAWN Apps               Application ecosystem   To be designed
                          and extensions          
  -----------------------------------------------------------------------

The names above describe possible product-family directions. Only **DAWN
Wallet** and **DAWN Trade** have an agreed initial icon direction.

------------------------------------------------------------------------

## 3. Core icon-family concept

### Central principle

Every DAWN product icon should be recognisably part of the same family
while communicating a distinct product purpose.

The shared **D-shaped visual motif** is the family's visual DNA. The
symbol inside or formed by the D changes according to the product.

Do not simply duplicate one D logo and swap a tiny pictogram. Each icon
should have its own balanced composition and meaningful negative space
while preserving the same overall visual language.

### Shared visual attributes

1.  A deep navy app-icon background.
2.  A distinctive folded/ribbon-like D-shaped form.
3.  A blue-led palette: vivid blue, ice white and cyan for the shared D motif; warm metallic gold is reserved for product-specific symbols.
4.  Soft gradients and restrained luminous highlights.
5.  Rounded, polished, subtly dimensional surfaces.
6.  Clear silhouettes that remain legible at small app-icon sizes.

### Product-specific attributes

The internal symbol should express the product's purpose at a glance:

-   Wallet: coins / stored value / ownership.
-   Trade: candlesticks / markets / trading.
-   Future products: use similarly simple, recognisable metaphors.

------------------------------------------------------------------------

## 4. Approved icon directions

### 4.1 DAWN Wallet --- D + three coins

**Status:** Approved as the current design direction.

The existing Wallet icon uses the DAWN D-shaped ribbon motif. The
previous small white circular detail is replaced with **three coins**.

The coins should read as a compact stack or cluster of digital-asset
tokens. They communicate assets, value, holding and management.

Design intent:

-   Preserve the existing D silhouette and overall composition.
-   Replace the single white dot with three clearly recognisable coin
    forms.
-   Keep the coins visually integrated into the D rather than looking
    like a separate badge pasted on top.
-   Use warm metallic gold for the coins, with subtle highlights and dimensional edges.
-   Keep the shared D body blue-led: vivid blue, ice white and cyan gradients. Gold must not spill into the D body or its lower-left section.
-   Ensure the three coins remain distinguishable at small sizes; avoid
    excessive tiny details.

### 4.2 DAWN Trade --- D + three candlesticks

**Status:** Selected and approved as the current design direction.

Use the independent DAWN Trade concept featuring the D-shaped ribbon
motif with **three rising candlestick bars** inside it.

Design intent:

-   Preserve the D-shaped brand silhouette.
-   Use three candlestick-style forms with visible bodies and subtle
    wicks.
-   Arrange them in a rising sequence to suggest market movement.
-   Keep the candlesticks crisp and legible, not overly detailed.
-   Use warm metallic gold for the candlesticks, with subtle highlights and dimensional edges.
-   Keep the shared D body blue-led: vivid blue, ice white and cyan gradients, matching DAWN Wallet.

**Important:** The selected Trade icon is the D-shaped design with three
candlesticks. The earlier family-sheet Trade concept made from three
standalone slanted panels is not the selected final direction and should
not be used alongside it.

------------------------------------------------------------------------

## 5. Visual design system

### Colour direction

The current preferred direction is **blue + gold**, replacing the earlier
blue-purple palette. The D-shaped brand structure should feel bright,
clean and technological; gold should communicate the specific product
function rather than colour the whole logo.

| Role | Direction | Notes |
|---|---|---|
| Shared D body | Vivid / electric blue | Dominant brand colour; establishes family recognition |
| D highlights | Ice white and pale blue | Keeps the form bright, clean and dimensional |
| D edge accents | Cyan | Adds crisp digital highlights and contrast |
| Wallet symbol | Warm metallic gold | Used for the three coins only |
| Trade symbol | Warm metallic gold | Used for the three candlesticks only |
| Earlier palette | Purple / lavender | Superseded for the current icon direction; do not reintroduce by default |

**Important colour rule:** Gold is an accent, not a base colour. Do not
colour the lower-left portion of the D, the outer D silhouette, or large
background areas gold. The shared D structure should remain blue, ice
white and cyan. Gold should be visually confined to the coins in Wallet
and the candlesticks in Trade. This avoids a muddy, overly warm overall
appearance and makes the product symbols immediately legible.

These are visual directions, not final production colour tokens. Exact
HEX, RGB and gradient-stop values should be sampled and standardised
during the vector-asset production stage.

For the app UI colour palette actually in use (theme seed, surface
containers, accents, etc.), **`app/lib/main.dart` (`ThemeData` in
`DawnApp.build`) is the single source of truth** — this document covers
icon/brand direction only.

### Background gradient (in-app screens) — "sunrise coast"

**Approved (老板 2026-12-06, 经多轮对比选定):** three-stop linear gradient,
`Alignment.topLeft → Alignment.bottomRight`, used as the shared background
for all in-app screens (wizard / assets / lock), via
`lib/widgets/brand_gradient_background.dart` (`BrandGradientBackground.decoration`).

| Stop | Position | HEX | Role |
|---|---|---|---|
| Amber gold | 0.0 | `#FFB930` | Warm dawn light; the wealth anchor (老板坚持金色为资产应用主色之一) |
| Bright cyan | 0.48 | `#7BD0E8` | Harmony bridge between gold and blue; keeps the transition clean |
| Electric blue | 1.0 | `#2E6BFF` | Cool sea; the brand primary that anchors family recognition |

**Why the cyan stop exists:** gold and blue are near-complementary
(~180° apart on the hue wheel); a direct two-stop RGB interpolation
crosses the wheel centre and produces a muddy grey-brown band with a
luminance dip in the middle (the earlier gold→blue version read "grey and
dirty" — 老板 2026-12-06). The bright-cyan midpoint keeps the interpolation
path along the bright, saturated rim of the wheel. Cyan is also the icon
family's accent colour (see Colour direction above), so the screen
background stays consistent with the D motif.

**Rejected alternatives (do not reintroduce without老板 approval):**
lavender-pink (too close to einz's palette, loses DAWN identity);
dark-navy→blue→gold ("too deep"); mint-green→gold→coral ("too bright").

**Rule:** any new DAWN screen must use `BrandGradientBackground` — do not
re-declare gradient colours locally. Colour changes happen in the one
file only.

### Form and geometry

-   Prefer rounded, continuous curves over sharp aggressive angles.
-   The D motif should feel folded, layered or ribbon-like.
-   Keep the overall icon visually centred and balanced.
-   Use consistent corner radii and comparable symbol scale across the
    family.
-   Avoid unnecessary outlines, micro-details and decorative elements.

### Material and lighting

-   Subtle 3D depth is acceptable and part of the current concept.
-   Use soft gradients, restrained glow and clean specular highlights.
-   Avoid excessive glass effects, heavy bloom or noisy textures.
-   The icon should remain recognisable when rendered flat or at reduced
    resolution.

### Background and app-icon container

-   Keep the D motif itself blue-led, with ice-white and cyan highlights.
-   A deep navy or transparent presentation background may be used depending on the target platform and asset use.
-   Use a rounded-square app-icon composition for platform mockups.
-   Keep the central symbol within safe margins so it is not clipped by
    platform-specific masks.
-   Do not bake product names or labels into the actual app icon.

------------------------------------------------------------------------

## 6. Consistency rules for future DAWN icons

When designing a new product icon:

1.  Start from the shared DAWN D motif and visual language.
2.  Define one primary metaphor that clearly represents the product.
3.  Integrate that metaphor into the D composition.
4.  Preserve the shared blue / ice-white / cyan D body and lighting style; reserve gold for the product-specific symbol.
5.  Make the icon distinguishable from Wallet and Trade at a glance.
6.  Test the silhouette at small sizes, including 16, 24, 32, 48 and App
    Store-scale previews.
7.  Check that the icon works on both dark and light device interfaces.
8.  Avoid introducing a completely unrelated colour scheme or
    illustration style for an individual product.

The goal is **family resemblance without sameness**.

------------------------------------------------------------------------

## 7. Product and brand naming conventions

Use the following written forms consistently:

-   Parent brand: **DAWN**
-   Wallet product: **DAWN Wallet**
-   Trading product: **DAWN Trade**
-   Other products: **DAWN Earn**, **DAWN Explore**, **DAWN Pay**,
    **DAWN Apps**

Use "DAWN" in uppercase when referring to the parent brand. Use title
case for product names.

The app icon itself should contain the symbol only, without "DAWN
Wallet" or "DAWN Trade" text.

------------------------------------------------------------------------

## 8. Asset-production requirements

The current generated images are concept references, not
production-ready brand assets.

For implementation, create each icon as an independent asset.

Recommended deliverables:

-   Editable vector master (preferably SVG; source file may also be
    provided in the design tool's native format).
-   High-resolution transparent PNG of the standalone symbol, if needed.
-   Platform-ready app-icon exports with the appropriate background and
    safe area.
-   Light/dark presentation variants where useful.
-   Monochrome variant for constrained UI contexts.
-   A shared colour-token and geometry specification.

Do not assume that an AI-generated raster image is a clean vector
master. Rebuild and refine the approved design with precise geometry
before shipping.

### Suggested asset naming

``` text
dawn-wallet-icon-master.svg
dawn-wallet-icon-1024.png
dawn-trade-icon-master.svg
dawn-trade-icon-1024.png
dawn-brand-colors.md
dawn-icon-guidelines.md
```

------------------------------------------------------------------------

## 9. Current decisions and open items

### Decisions made

-   The brand name is **DAWN**.
-   The initial product is **DAWN Wallet**.
-   The longer-term ambition is a minimal digital-asset superapp.
-   The icon family will share a D-shaped visual motif.
-   The visual style is dark navy, cool gradients, polished depth and
    restrained glow.
-   **DAWN Trade** uses the D shape with three rising candlesticks.
-   **DAWN Wallet** keeps its existing D shape, with the single white
    dot replaced by three coins.

### Still to be finalised

-   Exact colour values and gradient stops.
-   Precise vector geometry and proportions of the D motif.
-   Final coin arrangement and candlestick geometry.
-   Platform-specific export sizes and safe areas.
-   Typography and broader brand identity beyond app icons.
-   Final tagline and product messaging.
-   Trademark, domain, app-store and market-name clearance.

------------------------------------------------------------------------

## 10. Guidance for future design and development agents

Treat this document as the current source of truth for DAWN's brand and
icon direction.

When proposing changes:

-   Preserve the approved decisions unless explicitly asked to revisit
    them.
-   Do not silently substitute a different Trade concept.
-   Do not change the shared D motif, palette or material language
    without explaining the impact on family consistency.
-   Show new product icons alongside Wallet and Trade so the family
    resemblance can be evaluated.
-   Distinguish concept explorations from approved designs.
-   Do not claim that names, trademarks or domains are available unless
    they have been independently checked.

**North star:** DAWN should feel like one coherent, minimal, premium
product family---not a collection of unrelated crypto tools.
