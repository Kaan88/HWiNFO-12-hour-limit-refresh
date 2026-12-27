"""Builds art/hwinfo_refresh.ico from art/icon.svg (64-256 px) and art/icon-small.svg (16-48 px).

Run:  python art/make_icon.py      (needs Pillow and Microsoft Edge, which draws the SVGs without a window)
"""
import os
import shutil
import subprocess
import tempfile
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ICO = os.path.join(HERE, "hwinfo_refresh.ico")
SIZES = [256, 128, 64, 48, 32, 24, 16]
EDGE = [os.path.join(os.environ.get(v, d), "Microsoft", "Edge", "Application", "msedge.exe")
        for v, d in (("ProgramFiles(x86)", r"C:\Program Files (x86)"), ("ProgramFiles", r"C:\Program Files"))]


def render(name, px, workdir):
    """The SVG as a px x px image with a transparent background."""
    shutil.copyfile(os.path.join(HERE, name), os.path.join(workdir, name))
    page, out = os.path.join(workdir, "page.html"), os.path.join(workdir, name + ".png")
    with open(page, "w", encoding="ascii") as f:
        f.write('<!doctype html><style>html,body{margin:0;background:transparent;overflow:hidden}'
                'img{display:block;width:100vw;height:100vh}</style><img src="%s">' % name)
    edge = next((e for e in EDGE if os.path.exists(e)), None)
    if not edge:
        raise SystemExit("Microsoft Edge was not found")
    subprocess.run([edge, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--window-size=%d,%d" % (px, px), "--default-background-color=00000000",
                    "--user-data-dir=" + os.path.join(workdir, "edge-profile"), "--screenshot=" + out,
                    "file:///" + page.replace("\\", "/")], timeout=120, check=False, creationflags=0x08000000)
    im = Image.open(out).convert("RGBA")
    middle, corner = im.getpixel((px // 2, px // 4)), im.getpixel((0, 0))
    if im.size != (px, px) or middle[3] != 255 or corner[3] != 0:
        raise SystemExit("%s was not drawn properly: size %s, middle %s, corner %s" % (name, im.size, middle, corner))
    return im


workdir = tempfile.mkdtemp(prefix="launcher_icon_")
try:
    big, small = render("icon.svg", 1024, workdir), render("icon-small.svg", 1024, workdir)
finally:
    shutil.rmtree(workdir, ignore_errors=True)

# reduced in premultiplied alpha, so that transparent pixels do not leave a dark fringe
images = [(small if s < 64 else big).convert("RGBa").resize((s, s), Image.Resampling.LANCZOS).convert("RGBA") for s in SIZES]
images[0].save(ICO, format="ICO", sizes=[(s, s) for s in SIZES], append_images=images[1:])
print("wrote %s with sizes %s" % (ICO, sorted(Image.open(ICO).ico.sizes())))