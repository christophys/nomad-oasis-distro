# EDMORE NORTH tool of this Oasis: EDMORE's TEM and SEM digital twins in the user's own container.
#  * JupyterLab (the base image of the Jupyter tool) with the EDMORE sources in /opt/edmore (the twins only: the
#    vendor folder, at the commit EDMORE_REF) and the package edmore-nomad (EDMORE's nomad/ folder);
#  * jupyter-server-proxy serves its gateway at <server>/edmore/ (the tool's default URL): it starts the TEM twin
#    (Python engine, no browser) and the SEM twin and serves their pages and workbenches under that path;
#  * the AutoScript TEM client (EDMORE vendor/talos-twin/wheels, Thermo Fisher licence: keep this image private to
#    the group) and the SmartSEM client of the SEM twin are importable in notebooks.
# The dashboard "EDMORE digital twins" (same package, in the NOMAD app) starts this tool and opens it.
# Build from the repository root: docker build -f north/edmore/Dockerfile .
ARG BASE_IMAGE=quay.io/jupyter/base-notebook:2025-04-14
FROM ${BASE_IMAGE}

ARG EDMORE_REPO=https://github.com/ben-mengz/EDMORE.git
# the same commit as edmore-nomad in pyproject.toml
ARG EDMORE_REF=d7bbfd18c6c9e49ac1e879aa6e3b56ff0537ba58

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
 && git checkout "${EDMORE_REF}" \
 && git rev-parse HEAD > /opt/edmore/COMMIT \
 && rm -rf .git \
 && chown -R ${NB_UID}:${NB_GID} /opt/edmore

USER ${NB_UID}
WORKDIR "${HOME}"
RUN pip install --no-cache-dir "/opt/edmore/nomad[north]" /opt/edmore/vendor/talos-twin/wheels/*.whl \
      matplotlib ipywidgets \
 # the SEM client (sem_twin.client) and the twins' shared column model importable in notebooks
 && python -c "import site, pathlib; pathlib.Path(site.getsitepackages()[0], 'edmore-twins.pth').write_text('/opt/edmore/vendor/sem-twin\n/opt/edmore/vendor/emtwin\n')" \
 && python -c "import edmore_nomad, autoscript_tem_microscope_client, sem_twin.client" \
 && jupyter server extension list 2>&1 | grep -q jupyter_server_proxy

ENV EDMORE_HOME=/opt/edmore
RUN touch ${HOME}/.hushlogin
