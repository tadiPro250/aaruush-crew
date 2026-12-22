"""Turns the traced logo (lib/brand_paths.dart) and the pictures from test/art.dart into every icon the two phones need.
Run through tool/art.sh. Needs Pillow."""
import re
from pathlib import Path
from PIL import Image, ImageDraw

src = Path('lib/brand_paths.dart').read_text()
ring, a = (re.search(rf"const {n} = '([^']+)'", src)[1] for n in ('markRing', 'markA'))
rays = re.findall(r"'([^']+)'", re.search(r'const markRays = \[(.*?)\];', src, re.S)[1])
H = float(re.search(r'markHeight = ([\d.]+)', src)[1])
ORANGE, YELLOW = '#F26722', '#FFE400'
res, ios = Path('android/app/src/main/res'), Path('ios/Runner/Assets.xcassets')


def vector(name, w, h, view, width, x, y, colors, bold=0):
    """The mark, [width] units wide with its top left corner at x, y. [bold] thickens the rays for very small sizes."""
    thick = f'android:strokeColor="{colors[0]}" android:strokeWidth="{bold}" android:strokeLineJoin="round" ' if bold else ''
    paths = ''.join(f'        <path {t}android:fillColor="{c}" android:pathData="{d}"/>\n' for d, c, t in [(p, colors[0], thick) for p in rays] + [(ring, colors[0], ''), (a, colors[1], '')])
    (res / 'drawable').mkdir(exist_ok=True)
    (res / f'drawable/{name}.xml').write_text(
        f'<!-- Made by tool/art.py from the official logo. -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{w}dp" android:height="{h}dp"\n'
        f'    android:viewportWidth="{view[0]}" android:viewportHeight="{view[1]}">\n'
        f'    <group android:scaleX="{width / 200:.4f}" android:scaleY="{width / 200:.4f}" android:translateX="{x:.2f}" android:translateY="{y:.2f}">\n{paths}    </group>\n</vector>\n')


tall = lambda w: w * H / 200
white = ('#FFFFFF', '#FFFFFF')
vector('ic_sun', 24, 24, (24, 24), 24, 0, (24 - tall(24)) / 2, white, bold=6)  # status bar
vector('sun', 40, 22, (40, tall(40)), 40, 0, 0, (ORANGE, YELLOW))  # rides on the countdown bar
vector('splash', 288, 288, (288, 288), 132, 78, (288 - tall(132)) / 2, (ORANGE, YELLOW))  # same size and place as the app's own loading screen
base, w = (180 - 15 - 48 - 1) * .6, 60  # where test/art.dart has the horizon, in Android's 108 units
cx = float(re.search(r'_center = Offset\(([\d.]+)', Path('lib/brand.dart').read_text())[1]) * w / 200
for name, colors in (('ic_launcher_foreground', (ORANGE, YELLOW)), ('ic_launcher_monochrome', white)):
    vector(name, 108, 108, (108, 108), w, 54 - cx, base - tall(w), colors)

(res / 'drawable-nodpi').mkdir(exist_ok=True)
Image.open('build/art/sky.png').convert('RGB').save(res / 'drawable-nodpi/ic_launcher_sky.png', optimize=True)
icon = Image.open('build/art/icon.png').convert('RGB')
for folder, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):  # Android 7 and older
    mask = Image.new('L', (px * 4, px * 4))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, px * 4 - 1, px * 4 - 1), px, fill=255)
    out = icon.resize((px, px), Image.LANCZOS).convert('RGBA')
    out.putalpha(mask.resize((px, px), Image.LANCZOS))
    out.save(res / f'mipmap-{folder}/ic_launcher.png', optimize=True)
for f in (ios / 'AppIcon.appiconset').glob('*.png'):
    px = Image.open(f).size
    icon.resize(px, Image.LANCZOS).save(f, optimize=True)
mark = Image.open('build/art/mark.png')
for suffix, k in (('', 1), ('@2x', 2), ('@3x', 3)):
    mark.resize((132 * k, 74 * k), Image.LANCZOS).save(ios / f'LaunchImage.imageset/LaunchImage{suffix}.png', optimize=True)
