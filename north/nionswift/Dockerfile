# Nion Swift NORTH tool of this Oasis: the image of nomad-north-nionswift (FAIRmat) plus
#  * the Jupyter Server extension nomad_open_handler: /open/<path> (path_prefix "open" in configs/nomad.yaml)
#    queues the file NOMAD started the tool from and forwards the browser to the desktop;
#  * the Nion Swift plug-in nomad_open (~/Documents/Nion/Swift/PlugIns): opens the queued files, and a default
#    project in ~/work/Nion Swift when Nion Swift starts without one.
# Build from the repository root: docker build -f north/nionswift/Dockerfile .
ARG BASE_IMAGE=ghcr.io/fairmat-nfdi/nomad-north-nionswift:main
FROM ${BASE_IMAGE}

USER ${NB_UID}
WORKDIR "${HOME}"

COPY --chown=${NB_UID}:${NB_GID} north/nionswift/nomad_open_handler /tmp/nomad_open_handler
RUN pip install --no-cache-dir /tmp/nomad_open_handler \
 && jupyter server extension enable --sys-prefix nomad_open_handler \
 && rm -rf /tmp/nomad_open_handler

COPY --chown=${NB_UID}:${NB_GID} north/nionswift/PlugIns/nomad_open "${HOME}/Documents/Nion/Swift/PlugIns/nomad_open"
