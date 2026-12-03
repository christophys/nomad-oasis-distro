# VESTA NORTH tool of this Oasis: the image of nomad-north-vesta (FAIRmat) plus opening the file NOMAD starts the
# tool from (path_prefix "open" in configs/nomad.yaml):
#  * Jupyter Server extension nomad_open_handler: /open/<path> queues the file and forwards the browser to the
#    desktop;
#  * nomad_open_desktop.py replaces VESTA's autostart: starts VESTA with the queued files, and opens later files
#    (VESTA <file>, in another window).
# Build from the repository root: docker build -f north/vesta/Dockerfile .
ARG BASE_IMAGE=ghcr.io/fairmat-nfdi/nomad-north-vesta:v0.1.5
FROM ${BASE_IMAGE}

USER ${NB_UID}
WORKDIR "${HOME}"

COPY --chown=${NB_UID}:${NB_GID} north/common/nomad_open_handler /tmp/nomad_open_handler
RUN pip install --no-cache-dir /tmp/nomad_open_handler \
 && jupyter server extension enable --sys-prefix nomad_open_handler \
 && rm -rf /tmp/nomad_open_handler

COPY --chown=${NB_UID}:${NB_GID} north/common/nomad_open_desktop.py "${HOME}/.local/bin/nomad_open_desktop.py"
RUN test -x "${HOME}/vesta/VESTA-gtk3/VESTA" && test -f "${HOME}/.config/autostart/Vesta.desktop" \
 && rm -f "${HOME}/.config/autostart/Vesta.desktop" \
 && printf '%s\n' '[Desktop Entry]' 'Version=1.0' 'Type=Application' 'Name=VESTA (opens files from NOMAD)' \
      "Exec=/opt/conda/bin/python ${HOME}/.local/bin/nomad_open_desktop.py -- ${HOME}/vesta/VESTA-gtk3/VESTA" \
      "Path=${HOME}/vesta" 'Terminal=false' 'StartupNotify=false' > "${HOME}/.config/autostart/nomad-open-vesta.desktop"
