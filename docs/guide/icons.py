"""Icons for the guide's figures (PNG, transparent)."""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, Polygon, Rectangle, Circle

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons") + "/"
RAW, RAW_EDGE = "#ECEFF1", "#607D8B"
NXS, NXS_EDGE = "#E0F2F1", "#00796B"
BLUE = "#3349DB"


def doc(name, label, face, edge, band):
    fig = plt.figure(figsize=(0.9, 1.15), dpi=200)
    ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, 90); ax.set_ylim(0, 115); ax.axis("off")
    ax.add_patch(Polygon([(8, 4), (8, 111), (60, 111), (82, 89), (82, 4)], closed=True, fc=face, ec=edge, lw=2.2))
    ax.add_patch(Polygon([(60, 111), (60, 89), (82, 89)], closed=True, fc="white", ec=edge, lw=2.2))
    ax.add_patch(Rectangle((8, 30), 74, 26, fc=band, ec="none"))
    ax.text(45, 43, label, ha="center", va="center", color="white", fontsize=12 if len(label) <= 4 else 10,
            fontweight="bold", family="DejaVu Sans")
    for y in (70, 78):
        ax.plot([18, 52], [y, y], color=edge, lw=1.5, alpha=.6)
    fig.savefig(OUT + name, transparent=True); plt.close(fig)


def server(name):
    fig = plt.figure(figsize=(1.0, 1.2), dpi=200)
    ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, 100); ax.set_ylim(0, 120); ax.axis("off")
    for k in range(4):
        y = 8 + k * 27
        ax.add_patch(FancyBboxPatch((10, y), 80, 22, boxstyle="round,pad=0,rounding_size=4", fc="#37474F", ec="#263238", lw=2))
        for j in range(3):
            ax.add_patch(Circle((24 + j * 10, y + 11), 3, fc="#80CBC4" if j == 0 else "#B0BEC5", ec="none"))
        ax.plot([58, 82], [y + 11, y + 11], color="#90A4AE", lw=2)
    fig.savefig(OUT + name, transparent=True); plt.close(fig)


def laptop(name):
    fig = plt.figure(figsize=(1.3, 0.95), dpi=200)
    ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, 130); ax.set_ylim(0, 95); ax.axis("off")
    ax.add_patch(FancyBboxPatch((22, 26), 86, 60, boxstyle="round,pad=0,rounding_size=5", fc="#546E7A", ec="#37474F", lw=2))
    ax.add_patch(Rectangle((28, 32), 74, 48, fc="#E3F2FD", ec="none"))
    ax.add_patch(Polygon([(8, 8), (122, 8), (110, 24), (20, 24)], closed=True, fc="#78909C", ec="#37474F", lw=2))
    fig.savefig(OUT + name, transparent=True); plt.close(fig)


def browser(name):
    fig = plt.figure(figsize=(1.3, 1.0), dpi=200)
    ax = fig.add_axes([0, 0, 1, 1]); ax.set_xlim(0, 130); ax.set_ylim(0, 100); ax.axis("off")
    ax.add_patch(FancyBboxPatch((6, 6), 118, 86, boxstyle="round,pad=0,rounding_size=6", fc="white", ec=BLUE, lw=2.5))
    ax.add_patch(Rectangle((6, 74), 118, 18, fc=BLUE, ec="none"))
    for j in range(3):
        ax.add_patch(Circle((16 + j * 9, 83), 3, fc="white", ec="none"))
    for k, w in enumerate((80, 60, 90, 50)):
        ax.add_patch(Rectangle((18, 58 - k * 13), w, 6, fc="#C5CAE9", ec="none"))
    fig.savefig(OUT + name, transparent=True); plt.close(fig)


os.makedirs(OUT, exist_ok=True)
for ext in ("dm3", "dm4", "tif", "msa", "emd"):
    doc(f"raw_{ext}.png", "." + ext, RAW, RAW_EDGE, "#78909C")
doc("nxs.png", ".nxs", NXS, NXS_EDGE, "#00897B")
doc("eln.png", "ELN", "#FFF8E1", "#F9A825", "#F9A825")
doc("readme.png", "README", "#F3E5F5", "#7B1FA2", "#8E24AA")
server("server.png"); laptop("laptop.png"); browser("browser.png")
