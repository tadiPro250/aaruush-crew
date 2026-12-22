"""Puts rendered screens side by side: python3 tool/montage.py out.png today_dark today_light ..."""
import sys
from PIL import Image
imgs = [Image.open(f'build/shots/{n}.png').convert('RGB') for n in sys.argv[2:]]
w, h = sum(i.width for i in imgs) + 16 * (len(imgs) - 1), max(i.height for i in imgs)
out = Image.new('RGB', (w, h), (120, 120, 120)); x = 0
for i in imgs: out.paste(i, (x, 0)); x += i.width + 16
if w > 3000: out = out.resize((3000, round(h * 3000 / w)), Image.LANCZOS)
out.save(sys.argv[1])
