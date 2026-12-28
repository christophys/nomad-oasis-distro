import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.offsetbox import OffsetImage, AnnotationBbox
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
from PIL import Image

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons") + "/"
OUTDIR = os.path.dirname(os.path.abspath(__file__)) + "/"
BLUE, GREEN, GREY, INK = "#3349DB", "#00866B", "#607D8B", "#263238"
fig = plt.figure(figsize=(16, 9.2), dpi=150)
ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, 160); ax.set_ylim(0, 92); ax.axis("off")


def img(path, x, y, zoom=0.3):
    ax.add_artist(AnnotationBbox(OffsetImage(Image.open(path), zoom=zoom), (x, y), frameon=False))


def box(x, y, w, h, title, ec, fc="white", sub=None):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=1.6", fc=fc, ec=ec, lw=2))
    ax.text(x + 1.5, y + h - 2.2, title, fontsize=14, fontweight="bold", color=ec, va="top")
    if sub:
        ax.text(x + 1.5, y + h - 5.6, sub, fontsize=10.5, color=GREY, va="top", family="DejaVu Sans Mono")


def arrow(p, q, text=None, tx=None, color=INK, rad=0.0, num=None):
    ax.add_patch(FancyArrowPatch(p, q, arrowstyle="-|>", mutation_scale=22, lw=2.4, color=color,
                                 connectionstyle=f"arc3,rad={rad}", shrinkA=2, shrinkB=2))
    if text:
        x, y = tx or ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
        ax.text(x, y, (f"{num}  " if num else "") + text, fontsize=11.5, color=color, ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.25", fc="white", ec="none"))


# ---- your computer
box(2, 16, 26, 62, "Your computer", GREY, fc="#FAFAFA")
img(D + "laptop.png", 15, 64, 0.34)
for k, e in enumerate(("dm3", "dm4", "tif", "msa")):
    img(D + f"raw_{e}.png", 9 + (k % 2) * 12, 45 - (k // 2) * 16, 0.3)
ax.text(15, 19, "raw data in\nvendor formats", fontsize=10.5, color=GREY, ha="center")

# ---- dashboard
box(40, 44, 50, 34, "EMingest dashboard · tab 1", BLUE, fc="#F5F7FF", sub="emingest/datasource.py (DataSource)")
for y0, t, s in ((58.5, "From NOMAD", "Oasis · API token · project · file tree"),
                 (46, "From your computer", "drag & drop · optional NOMAD folder")):
    ax.add_patch(FancyBboxPatch((42, y0), 46, 10.5, boxstyle="round,pad=0,rounding_size=1", fc="white", ec=BLUE, lw=1.2))
    ax.text(44, y0 + 7.4, t, fontsize=12, fontweight="bold", color=BLUE)
    ax.text(44, y0 + 2.6, s, fontsize=10.5, color=INK)

# ---- processing
box(40, 3, 50, 32, "Processing (tab 4)", GREEN, fc="#F1FAF7")
rows = [("here, in the dashboard", "pynxtools on the dashboard's server"),
        ("NOMAD action on a worker", "large data; the browser may be closed"),
        ("no conversion", ".nxs files are copied (a transfer)")]
for k, (a, b) in enumerate(rows):
    y = 25.5 - k * 8
    ax.text(42.5, y, "●", fontsize=11, color=GREEN, va="center")
    ax.text(45, y + 0.9, a, fontsize=12, fontweight="bold", color=INK, va="center")
    ax.text(45, y - 2.5, b, fontsize=10.5, color=GREY, va="center")

# ---- NOMAD project
box(106, 2, 52, 76, "NOMAD Oasis · project", BLUE, fc="#F5F7FF")
img(OUTDIR + "oasis_logo.png", 152.5, 72.5, 0.24)
mono = dict(fontsize=11, family="DejaVu Sans Mono", color=INK)
ax.text(108, 66.5, "raw/", **mono)
ax.text(116, 66.5, "(uploaded directly)", fontsize=10.5, color=GREY)
for k, e in enumerate(("dm4", "tif", "msa")):
    img(D + f"raw_{e}.png", 113 + k * 11, 59, 0.24)
ax.add_line(plt.Line2D([108, 156], [52.5, 52.5], color="#C5CAE9", lw=1))
ax.text(108, 49, "EM/A01_CK_TEM_STO_20261201/", **mono)
ax.text(110, 44.5, "original_data/", **mono)
for k, e in enumerate(("dm3", "tif")):
    img(D + f"raw_{e}.png", 141 + k * 11, 44, 0.24)
for k in range(3):
    img(D + "nxs.png", 114 + k * 11, 28, 0.3)
img(D + "eln.png", 147, 28, 0.3)
ax.text(125, 19.5, "NXem files", fontsize=11, color=GREEN, ha="center")
ax.text(147, 19.5, "ELN entry", fontsize=11, color="#F57F17", ha="center")
img(D + "readme.png", 147, 10.5, 0.24)
ax.text(108, 9, "names after the naming\nconvention; folder: tab 4", fontsize=10.5, color=GREY)

# ---- arrows
arrow((15, 78), (122, 78), "upload directly in NOMAD (files or a zip)", tx=(68.5, 88.5), color=GREY, rad=-0.18, num="A")
arrow((107, 60), (88.5, 63.5), "read", tx=(97.8, 65.2), color=BLUE)
arrow((28, 51), (42, 51), "drop", tx=(35, 54.5), color=GREY, num="B")
arrow((88.5, 50), (107, 45), "kept in NOMAD", tx=(97.5, 51.5), color=BLUE)
arrow((65, 44), (65, 35.2), None, color=GREEN)
arrow((90, 19), (107, 26), ".nxs, ELN,\nREADME", tx=(98.5, 17.5), color=GREEN)
fig.savefig(OUTDIR + "fig_files.png", dpi=150)
