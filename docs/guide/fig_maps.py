import math
import warnings
warnings.filterwarnings("ignore")
import geopandas as gpd
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.offsetbox import OffsetImage, AnnotationBbox
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch
from PIL import Image

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons") + "/"
OUTDIR = os.path.dirname(os.path.abspath(__file__)) + "/"
LOGO = OUTDIR + "oasis_logo.png"
BLUE, GREEN, GREY, INK, ORANGE = "#3349DB", "#00866B", "#607D8B", "#263238", "#E65100"
A = (13.4, 52.5)          # an Oasis in the north-east (no names)
B = (2.2, 41.4)           # an Oasis in the south-west
world = gpd.read_file(gpd.datasets.get_path("naturalearth_lowres"))


def base(title=None):
    fig = plt.figure(figsize=(13, 11.2), dpi=150)
    ax = fig.add_axes([0, 0, 1, 1])
    world.plot(ax=ax, color="#ECEFF1", edgecolor="#B0BEC5", linewidth=0.8)
    ax.set_xlim(-11, 31); ax.set_ylim(34.5, 60.5)
    ax.set_aspect(1 / math.cos(math.radians(47.5)))
    ax.set_facecolor("#F7FBFF"); fig.patch.set_facecolor("white")
    ax.set_xticks([]); ax.set_yticks([])
    for s in ax.spines.values():
        s.set_visible(False)
    return fig, ax


def img(ax, path, xy, zoom):
    ax.add_artist(AnnotationBbox(OffsetImage(Image.open(path), zoom=zoom), xy, frameon=False, zorder=5))


def oasis(ax, xy, label, dx=0, dy=-1.6, ha="center", va="top"):
    img(ax, LOGO, xy, 0.34)
    ax.text(xy[0] + dx, xy[1] + dy, label, fontsize=14, fontweight="bold", color=BLUE, ha=ha, va=va,
            zorder=6, bbox=dict(boxstyle="round,pad=0.25", fc="white", ec="none", alpha=0.85))


def arrow(ax, p, q, color, rad=0.2, lw=3, ls="-", text=None, txy=None, fs=12.5):
    ax.add_patch(FancyArrowPatch(p, q, arrowstyle="-|>", mutation_scale=24, lw=lw, color=color, linestyle=ls,
                                 connectionstyle=f"arc3,rad={rad}", shrinkA=24, shrinkB=24, zorder=4))
    if text:
        ax.text(*txy, text, fontsize=fs, color=color, ha="center", va="center", zorder=7,
                bbox=dict(boxstyle="round,pad=0.3", fc="white", ec=color, lw=1))


def note(ax, xy, text, w=None):
    ax.text(*xy, text, fontsize=12, color=INK, va="top", ha="left", zorder=7, linespacing=1.45,
            bbox=dict(boxstyle="round,pad=0.6", fc="white", ec="#B0BEC5", lw=1))


# ============================================================== HPC
fig, ax = base()
H = (8.5, 47.0)           # an HPC cluster
PC = (23.5, 46.0)         # the user's computer
oasis(ax, A, "NOMAD Oasis 1", dx=2.2, dy=0.2, ha="left", va="center")
oasis(ax, B, "NOMAD Oasis 2")
img(ax, D + "server.png", H, 0.36)
ax.text(H[0], H[1] - 1.7, "HPC cluster", fontsize=13, fontweight="bold", color=INK, ha="center", va="top", zorder=6,
        bbox=dict(boxstyle="round,pad=0.25", fc="white", ec="none", alpha=0.85))
img(ax, D + "laptop.png", PC, 0.34)
img(ax, D + "browser.png", (PC[0] + 2.4, PC[1] + 0.9), 0.2)
ax.text(PC[0] + 0.6, PC[1] - 1.4, "your computer\n(dashboard in the browser)", fontsize=12, color=INK, ha="center",
        va="top", zorder=6, bbox=dict(boxstyle="round,pad=0.25", fc="white", ec="none", alpha=0.85))
arrow(ax, PC, H, GREY, rad=-0.3, ls="--", lw=2.4, text="① job submitted from the dashboard", txy=(16.3, 43.4), fs=12)
arrow(ax, PC, H, GREY, rad=0.12, text="② or data from your computer", txy=(19.2, 48.2), fs=12)
arrow(ax, A, H, BLUE, rad=0.3, text="② data from the Oasis", txy=(6.4, 51.6), fs=12)
arrow(ax, H, A, GREEN, rad=0.3, text="③ results into\nthe same Oasis", txy=(13.6, 49.9), fs=12)
arrow(ax, H, B, GREEN, rad=-0.3, text="③ … or into\nanother Oasis", txy=(1.2, 45.9), fs=12)
note(ax, (-10.3, 60.0), "Common HPC block of EMingest (emingest/hpc.py):\n"
     "• SSH + SLURM on a cluster, or useGalaxy.eu\n"
     "• the job fetches its data itself (Oasis link or upload)\n"
     "• it runs asynchronously: the browser can be closed\n"
     "• it uploads its results itself, with a NOMAD token,\n"
     "  into the Oasis and project chosen in the dashboard")
fig.savefig(OUTDIR + "fig_hpc.png", dpi=150)

# ============================================================== transfer
fig, ax = base()
oasis(ax, A, "NOMAD Oasis 1", dx=2.2, dy=0.2, ha="left", va="center")
oasis(ax, B, "NOMAD Oasis 2")
arrow(ax, A, B, BLUE, rad=0.22, lw=4, text="⇄ transfer with EMingest: no conversion", txy=(3.0, 49.2), fs=13)
for k, t in enumerate((0.3, 0.42, 0.54)):
    x = A[0] + (B[0] - A[0]) * t + 2.2 * math.sin(math.pi * t) * 0.9
    y = A[1] + (B[1] - A[1]) * t + 1.2 * math.sin(math.pi * t)
    pass
for xy in ((10.4, 48.6), (9.0, 46.8), (7.7, 45.0)):
    img(ax, D + "nxs.png", xy, 0.22)
img(ax, D + "eln.png", (12.0, 44.3), 0.24)
ax.text(13.4, 44.3, "ELN entry and README\nwritten anew, with the\nmetadata updated in tab 2", fontsize=12.5,
        color=ORANGE, va="center", zorder=7, bbox=dict(boxstyle="round,pad=0.3", fc="white", ec=ORANGE, lw=1))
note(ax, (-10.3, 60.0), "In EMingest:\n"
     "1  tab 1: load the .nxs files from Oasis 1\n"
     "    (with their eln_data.yaml, if any)\n"
     "2  tabs 2 and 4 fill in from the files;\n"
     "    tab 4: another Oasis, no conversion\n"
     "3  connect to Oasis 2 (API token), choose a project\n"
     "4  update the metadata if needed, then transfer\n"
     "    (fields the files disagree on stay as they are)\n"
     "or a whole project: “Transfer the project” (tab 4)\n"
     "or let the chatbot guide you (tab 5)")
fig.savefig(OUTDIR + "fig_transfer.png", dpi=150)
