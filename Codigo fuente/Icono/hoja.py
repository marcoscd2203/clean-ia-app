# Junta los cuadros de turbina.py en Turbina.png:  python hoja.py <carpeta de los cuadros> <Turbina.png>
import sys
from PIL import Image
CELL = 256
folder, out = sys.argv[1:]
sheet = Image.new('RGBA', (CELL * 6, CELL * 4))
for i in range(24): sheet.paste(Image.open('%s/t%02d.png' % (folder, i)).convert('RGBa').resize((CELL, CELL), Image.BOX).convert('RGBA'), (CELL * (i % 6), CELL * (i // 6)))
# Todo es gris: con 64 tonos no se nota y pesa la mitad.
r, g, b, a = sheet.split(); a = a.point(lambda v: min(255, round(v / 8) * 8)); r = Image.composite(r.point(lambda v: min(255, round(v / 4) * 4)), Image.new('L', r.size), a.point(lambda v: 255 if v else 0))
Image.merge('RGBA', (r, r, r, a)).save(out, optimize=True)
