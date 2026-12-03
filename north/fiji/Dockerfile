# Fiji NORTH tool of this Oasis: the image of nomad-north-fiji (FAIRmat) plus opening the file NOMAD starts the
# tool from (path_prefix "open" in configs/nomad.yaml):
#  * Jupyter Server extension nomad_open_handler: /open/<path> queues the file (notebooks: JupyterLab) and
#    forwards the browser to the desktop;
#  * nomad_open_desktop.py replaces Fiji's autostart: starts Fiji with the queued files, and passes later files to
#    Fiji (ImageJ-linux64 <file>).
# Build from the repository root: docker build -f north/fiji/Dockerfile .
ARG BASE_IMAGE=ghcr.io/fairmat-nfdi/nomad-north-fiji:v0.1.4
FROM ${BASE_IMAGE}

USER ${NB_UID}
WORKDIR "${HOME}"

COPY --chown=${NB_UID}:${NB_GID} north/common/nomad_open_handler /tmp/nomad_open_handler
RUN pip install --no-cache-dir /tmp/nomad_open_handler \
 && jupyter server extension enable --sys-prefix nomad_open_handler \
 && rm -rf /tmp/nomad_open_handler

COPY --chown=${NB_UID}:${NB_GID} north/common/nomad_open_desktop.py "${HOME}/.local/bin/nomad_open_desktop.py"
RUN test -x "${HOME}/Fiji.app/ImageJ-linux64" && test -f "${HOME}/.config/autostart/Fiji.desktop" \
 && rm -f "${HOME}/.config/autostart/Fiji.desktop" \
 && printf '%s\n' '[Desktop Entry]' 'Version=1.0' 'Type=Application' 'Name=Fiji (opens files from NOMAD)' \
      "Exec=/opt/conda/bin/python ${HOME}/.local/bin/nomad_open_desktop.py -- ${HOME}/Fiji.app/ImageJ-linux64" \
      "Path=${HOME}" 'Terminal=false' 'StartupNotify=false' > "${HOME}/.config/autostart/nomad-open-fiji.desktop"
