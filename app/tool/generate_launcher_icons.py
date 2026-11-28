"""Builds the Android launcher icon from assets_raw/app_icon_master.png.

Run from app/:  python tool/generate_launcher_icons.py

Writes, per density:
  drawable-*/ic_launcher_foreground.png   the wallet, inset into the adaptive
                                          icon's safe zone (white background
                                          comes from @color/ic_launcher_background)
  drawable-*/ic_launcher_monochrome.png   its silhouette, for themed icons
  drawable-*/ic_notification_foreground.png  the wallet small, behind
                                          ic_notification_app (status bar)
  mipmap-*/ic_launcher_wallet2.png        a white rounded tile, for Android 7

The launcher icon is called ic_launcher_wallet2 on purpose. ColorOS keeps the
icon it first drew for a given icon resource, through reinstalls and new
version codes; a new name is the one thing that makes it draw it again. Bump
the name (ic_launcher_wallet3, ...) together with the manifest whenever the
icon changes and the phone still shows the old one.
  mipmap-*/ic_app_art.png                 the bare transparent wallet, for the
                                          home screen widgets
  drawable-nodpi/splash_icon_light.png    the splash picture: the wallet
  drawable-nodpi/splash_icon_dark.png     floating over a faint shadow,
                                          straight on the page colour

flutter_launcher_icons is not used for these: it would put the bare artwork
back full-bleed, which launchers stretch into a purple square.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

APP = Path(__file__).resolve().parent.parent
RES = APP / 'android/app/src/main/res'
MASTER = APP.parent / 'assets_raw/app_icon_master.png'

DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}

# Adaptive layers are 108dp, of which launchers show the middle 72dp, ColorOS
# included. The wallet's longest side takes 46% of the layer: about 50dp, 69%
# of the visible tile, in line with the icons around it. A launcher that draws
# all 108dp shows it smaller, never cropped.
ADAPTIVE_DP = 108
ADAPTIVE_ART = .46
# The legacy icon is 48dp: a white tile with the wallet at 70% of it.
LEGACY_DP = 48
LEGACY_ART = .70


def art(visible_only: bool = False) -> Image.Image:
    """The master artwork cropped to its bounds. The master has a faint glow
    around the wallet; [visible_only] crops to the wallet itself, so sizes
    given for it mean the wallet and not the glow."""
    image = Image.open(MASTER).convert('RGBA')
    alpha = image.getchannel('A')
    if visible_only:
        alpha = alpha.point(lambda v: 255 if v >= 64 else 0)
    return image.crop(alpha.getbbox())


def fit(source: Image.Image, canvas: int, share: float) -> Image.Image:
    """[source] scaled so its longest side is [share] of a square [canvas],
    centred on a transparent square."""
    scale = canvas * share / max(source.size)
    size = (round(source.width * scale), round(source.height * scale))
    scaled = source.resize(size, Image.LANCZOS)
    out = Image.new('RGBA', (canvas, canvas))
    out.alpha_composite(
        scaled, ((canvas - size[0]) // 2, (canvas - size[1]) // 2)
    )
    return out


def monochrome(foreground: Image.Image) -> Image.Image:
    """White silhouette; the white S and highlights are cut out of it, so the
    themed icon still reads as the wallet with its S."""
    out = Image.new('RGBA', foreground.size)
    pixels = foreground.load()
    target = out.load()
    for y in range(foreground.height):
        for x in range(foreground.width):
            r, g, b, a = pixels[x, y]
            light = min(r, g, b) > 170
            target[x, y] = (255, 255, 255, 0 if light else a)
    return out


def legacy(source: Image.Image, size: int) -> Image.Image:
    # Drawn at 4x and reduced, for smooth corners.
    big = size * 4
    tile = Image.new('RGBA', (big, big))
    inset = round(big / LEGACY_DP)  # The 1dp margin legacy icons keep.
    ImageDraw.Draw(tile).rounded_rectangle(
        (inset, inset, big - inset - 1, big - inset - 1),
        radius=round(big * .22),
        fill=(255, 255, 255, 255),
    )
    tile.alpha_composite(fit(source, big, LEGACY_ART))
    return tile.resize((size, size), Image.LANCZOS)


# The splash picture. The system draws a 288dp square but shows only the
# 192dp circle in its middle, so everything stays inside that. Drawn at 4x;
# the sizes below are in dp from the square's top.
DP = 4
SPLASH_PX = 288 * DP
WALLET_W, WALLET_TOP = 96, 94
SHADOW_Y, SHADOW_W, SHADOW_H = 196, 54, 5


def soft_oval(width: float, height: float, blur: float, colour: tuple,
              alpha: float) -> Image.Image:
    """A blurred oval on the splash square, centred at the shadow's height."""
    shape = Image.new('L', (SPLASH_PX, SPLASH_PX), 0)
    cx, cy = SPLASH_PX / 2, SHADOW_Y * DP
    ImageDraw.Draw(shape).ellipse(
        (cx - width * DP / 2, cy - height * DP / 2,
         cx + width * DP / 2, cy + height * DP / 2),
        fill=round(255 * alpha),
    )
    out = Image.new('RGBA', shape.size, colour + (0,))
    out.putalpha(shape.filter(ImageFilter.GaussianBlur(blur * DP)))
    return out


def splash_icon(wallet: Image.Image, dark: bool) -> Image.Image:
    canvas = Image.new('RGBA', (SPLASH_PX, SPLASH_PX))
    # The gap between wallet and shadow is what lifts it into the air; the
    # shadow itself is only a hint. On the dark page, where a dark shadow
    # can't be seen, a faint glow of the wallet's colour stands in.
    colour = (128, 85, 232) if dark else (52, 32, 112)
    canvas.alpha_composite(
        soft_oval(SHADOW_W, SHADOW_H, 3.5, colour, .3 if dark else .14)
    )
    width = WALLET_W * DP
    height = round(wallet.height * width / wallet.width)
    canvas.alpha_composite(
        wallet.resize((width, height), Image.LANCZOS),
        ((SPLASH_PX - width) // 2, WALLET_TOP * DP),
    )
    return canvas


def main() -> None:
    source = art(visible_only=True)
    full = art()
    for name, scale in DENSITIES.items():
        adaptive = round(ADAPTIVE_DP * scale)
        foreground = fit(source, adaptive, ADAPTIVE_ART)
        foreground.save(RES / f'drawable-{name}/ic_launcher_foreground.png')
        monochrome(foreground).save(
            RES / f'drawable-{name}/ic_launcher_monochrome.png'
        )
        size = round(LEGACY_DP * scale)
        legacy(source, size).save(RES / f'mipmap-{name}/ic_launcher_wallet2.png')
        fit(full, adaptive, .45).save(
            RES / f'drawable-{name}/ic_notification_foreground.png'
        )
        # The bare artwork, as the launcher icon was before.
        fit(source, size, 1).save(RES / f'mipmap-{name}/ic_app_art.png')
    out = RES / 'drawable-nodpi'
    out.mkdir(exist_ok=True)
    for dark in (False, True):
        splash_icon(source, dark).save(
            out / f"splash_icon_{'dark' if dark else 'light'}.png"
        )
    print('Launcher icons written to', RES)


if __name__ == '__main__':
    main()
