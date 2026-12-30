# make.py FRAMES OUT: out of the frames a moving picture and a strip of eight moments for every state of the Taby
import os, subprocess, sys
from PIL import Image, ImageDraw, ImageFont
frames, out = sys.argv[1:]
font = ImageFont.load_default(17)
names = sorted({f.rsplit('_', 1)[0] for f in os.listdir(frames)})
total = 0
for name in names:
    files = sorted(f for f in os.listdir(frames) if f.rsplit('_', 1)[0] == name)
    gif, strip = f'{out}/taby-{name}.gif', f'{out}/taby-{name}-moments.png'
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-framerate', '25', '-i', f'{frames}/{name}_%03d.png', '-filter_complex',
        # A long scene is slow, and gets by with fewer pictures
        f'fps={8.33 if len(files) > 250 else 12.5},scale=304:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=32:stats_mode=full:reserve_transparent=1[p];[b][p]paletteuse=dither=none:diff_mode=rectangle',
        '-loop', '0', gif], check=True)
    w, h = 304, 187
    sheet = Image.new('RGB', (4 * w + 12, 2 * (h + 26) + 4), (0x17, 0x14, 0x11)); draw = ImageDraw.Draw(sheet)
    for i in range(8):
        # Not the very last picture: it is the first one again
        at = round(i * (len(files) - 1) / 8); x, y = i % 4 * (w + 4), i // 4 * (h + 26 + 4)
        sheet.paste(Image.open(f'{frames}/{files[at]}').convert('RGB').resize((w, h), Image.LANCZOS), (x, y))
        draw.text((x + w / 2, y + h + 13), f'{at / 25:.2f} s', font=font, fill='#b8afa2', anchor='mm')
    sheet.quantize(64, dither=0).save(strip, optimize=True)
    a, b = os.path.getsize(gif), os.path.getsize(strip); total += a + b
    print(f'{name:10} {len(files):4} frames  {a // 1024:5} KB  moments {b // 1024:4} KB')
print('all', total // 1024, 'KB')
