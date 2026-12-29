"""Draws Talestow's icon (an open book with a quill) into windows/runner/resources/app_icon.ico."""
from PIL import Image, ImageDraw

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle([40, 40, S - 40, S - 40], radius=220, fill=(38, 92, 82, 255))
# The open book.
d.polygon([(512, 480), (190, 400), (190, 740), (512, 830)], fill=(255, 255, 255, 235))
d.polygon([(512, 480), (834, 400), (834, 740), (512, 830)], fill=(255, 255, 255, 185))
# The quill.
d.polygon([(500, 640), (560, 380), (800, 160), (760, 420), (600, 560)], fill=(255, 206, 110, 255))
d.line([(485, 690), (760, 220)], fill=(38, 92, 82, 255), width=18)
img.save("windows/runner/resources/app_icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
