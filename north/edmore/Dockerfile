# EDMORE NORTH tool of this Oasis: EDMORE's TEM and SEM digital twins in the user's own container.
#  * JupyterLab (the base image of the Jupyter tool) with the EDMORE sources in /opt/edmore (the twins only: the
#    vendor folder without vendor/talos-twin/wheels, at the commit EDMORE_REF) and the package edmore-nomad
#    (EDMORE's nomad/ folder);
#  * jupyter-server-proxy serves its gateway at <server>/edmore/ (the tool's default URL): it starts the TEM twin
#    (Python engine, no browser) and the SEM twin and serves their pages and workbenches under that path;
#  * notebooks script the TEM twin through edmore_nomad.tem (connect(), enumerations(), twin_setting()) with the
#    client of EDMORE_TEM_CLIENT, by default EDMORE's openscript; the SEM twin with sem_twin.client.
# Another TEM client with the same interface, without changing any script (the vendor's wheels have their own licence):
#   docker build -f north/edmore/Dockerfile --build-arg TEM_WHEELS=1 --build-arg TEM_CLIENT=<its module> .
# TEM_WHEELS=1 installs the wheels of EDMORE vendor/talos-twin/wheels; TEM_CLIENT sets EDMORE_TEM_CLIENT, and with a
# client other than openscript the gateway lets the twin also serve clients that do not speak openscript's protocol.
# The dashboard "EDMORE digital twins" (same package, in the NOMAD app) starts this tool and opens it.
# Build from the repository root: docker build -f north/edmore/Dockerfile .
ARG BASE_IMAGE=quay.io/jupyter/base-notebook:2025-04-14
FROM ${BASE_IMAGE}

ARG EDMORE_REPO=https://github.com/ben-mengz/EDMORE.git
# the TEM client (see above): the Python module, and whether to install the wheels of vendor/talos-twin/wheels
ARG TEM_CLIENT=openscript
ARG TEM_WHEELS=0
# the same commit as edmore-nomad in pyproject.toml
ARG EDMORE_REF=ecdf10f67c240f326ac194c78c41f8161209417f

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
USER root
RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends git libgomp1 \
 && rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/*

# the twins of EDMORE (vendor/), its NOMAD package (nomad/) and its licence files; nothing else of the repository
RUN git clone --filter=blob:none --no-checkout "${EDMORE_REPO}" /opt/edmore \
 && cd /opt/edmore \
 && git sparse-checkout init --no-cone \
 && printf '/vendor/talos-twin/\n/vendor/sem-twin/\n/vendor/emtwin/\n/nomad/\n/LICENSE\n/NOTICE\n' > .git/info/sparse-checkout \
 && { [ "${TEM_WHEELS}" = 1 ] || echo '!/vendor/talos-twin/wheels/' >> .git/info/sparse-checkout; } \
 && git checkout "${EDMORE_REF}" \
 && git rev-parse HEAD > /opt/edmore/COMMIT \
 && rm -rf .git \
 && chown -R ${NB_UID}:${NB_GID} /opt/edmore

USER ${NB_UID}
WORKDIR "${HOME}"
RUN if [ "${TEM_WHEELS}" = 1 ]; then pip install --no-cache-dir /opt/edmore/vendor/talos-twin/wheels/*.whl; \
     else test ! -e /opt/edmore/vendor/talos-twin/wheels; fi \
 && pip install --no-cache-dir "/opt/edmore/nomad[north]" \
      matplotlib ipywidgets \
 # openscript, the SEM client (sem_twin.client) and the twins' shared column model importable in notebooks
 && python -c "import site, pathlib; pathlib.Path(site.getsitepackages()[0], 'edmore-twins.pth').write_text('/opt/edmore/vendor/sem-twin\n/opt/edmore/vendor/emtwin\n'); pathlib.Path(site.getsitepackages()[0], 'openscript').symlink_to('/opt/edmore/vendor/talos-twin/openscript')" \
 && EDMORE_TEM_CLIENT=${TEM_CLIENT} python -c "import edmore_nomad.tem as t, openscript, sem_twin.client; t.client_module(); t.enumerations()" \
 && jupyter server extension list 2>&1 | grep -q jupyter_server_proxy

ENV EDMORE_HOME=/opt/edmore EDMORE_TEM_CLIENT=${TEM_CLIENT}
RUN touch ${HOME}/.hushlogin
