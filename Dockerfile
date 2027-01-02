# syntax=docker/dockerfile:1

# Comments are provided throughout this file to help you get started.
# If you need more help, visit the Dockerfile reference guide at
# https://docs.docker.com/engine/reference/builder/

ARG PYTHON_VERSION=3.12
ARG UV_VERSION=0.7
ARG JUPYTER_VERSION=2025-04-14

FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv_image

FROM python:${PYTHON_VERSION}-slim AS base

# Keeps Python from buffering stdout and stderr to avoid situations where
# the application crashes without emitting any logs due to buffering.
ENV PYTHONUNBUFFERED=1
ENV VIRTUAL_ENV=/opt/venv \
    PATH="/opt/venv/bin:$PATH" \
    UV_LINK_MODE=copy \
    UV_FROZEN=1 \
    UV_PROJECT_ENVIRONMENT=/opt/venv

# Create a non-privileged user.
# See https://docs.docker.com/develop/develop-images/dockerfile_best-practices/#user
ARG UID=1000
RUN adduser \
    --disabled-password \
    --gecos "" \
    --home "/nonexistent" \
    --shell "/sbin/nologin" \
    --no-create-home \
    --uid "${UID}" \
    nomad


# Final stage to create the runnable image with minimal size
FROM base AS base_final

WORKDIR /app

RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends \
       libgomp1 \
       libmagic1 \
       # C compiler: fitLARBED compiles its small C kernels (-march=native) on the computer that runs them
       gcc \
       libc6-dev \
       curl \
       zip \
       unzip \
       # clean cache and logs
       && rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/* ~/.npm

# Activate the virtualenv in the container
# See here for more information:
# https://pythonspeed.com/articles/multi-stage-docker-python/
ENV PATH="/opt/venv/bin:$PATH"


FROM base AS builder

# Prevents Python from writing pyc files.
ENV PYTHONDONTWRITEBYTECODE=1

ENV RUNTIME=docker

WORKDIR /app

RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends \
      libgomp1 \
      libmagic1 \
      file \
      gcc \
      build-essential \
      curl \
      zip \
      unzip \
      git \
 && rm -rf /var/lib/apt/lists/*

# Install UV
COPY --from=uv_image /uv /bin/uv

RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=source=.git,target=.git,type=bind \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --extra plugins

# pynxtools#911 (validation without copying the data) until it is released
COPY patches/pynxtools_validation_no_deepcopy.py /tmp/patch_pynxtools.py
RUN /opt/venv/bin/python /tmp/patch_pynxtools.py

COPY scripts ./scripts

# stem3, the simulation program of QSTEM (dashboard "QSTEM image simulation"): built from the commit of the qstem
# package in pyproject.toml (QSTEM_REF must be that commit), CPU only (OpenMP, FFTW; OpenCL off: no GPU on the server),
# without -march=native, so it runs on any x86-64 server; NeXus (.nxs) output through HDF5.  runtime-packages.txt: the
# Debian packages of the libraries it needs, installed in the final image.
FROM base AS stem3_builder
ARG QSTEM_REF=c0b1c559609e9a5ff383c7fcb95b462dae3800f2
RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends \
      ca-certificates git cmake make g++ libfftw3-dev libhdf5-dev binutils \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --quiet https://github.com/christophys/QSTEM.git /src/qstem \
 && cd /src/qstem \
 && git checkout --quiet "${QSTEM_REF}" \
 && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DQSTEM_OPENCL=OFF -DQSTEM_FFT=FFTW -DQSTEM_HDF5=ON \
          -DQSTEM_OPENMP=ON \
 && cmake --build build -j"$(nproc)" \
 && mkdir -p /out/bin \
 && cp build/bin/stem3 build/bin/gbmaker /out/bin/ \
 && for l in $(readelf -d build/bin/stem3 build/bin/gbmaker | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u); do \
      dpkg -S "*/$l" | head -1 | cut -d: -f1; \
    done | sort -u > /out/runtime-packages.txt \
 && cat /out/runtime-packages.txt \
 && ./build/bin/stem3 --help > /dev/null 2>&1 || ./build/bin/stem3 -h > /dev/null 2>&1 || true

FROM builder AS docs

WORKDIR /app

ARG NOMAD_DOCS_REPO=""
ARG NOMAD_DOCS_REPO_REF=""

# Builds custom documentation only if both NOMAD_DOCS_REPO and NOMAD_DOCS_REPO_REF
# are provided. Otherwise /app/built_docs is left empty and the official docs at
# https://docs.nomad-lab.eu are used instead.
RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    set -ex && \
    mkdir -p /app/built_docs && \
    if [ -n "${NOMAD_DOCS_REPO}" ] && [ -n "${NOMAD_DOCS_REPO_REF}" ]; then \
        # Clone the documentation repository and check out the provided ref \
        echo "Cloning from: ${NOMAD_DOCS_REPO}" && \
        git clone "${NOMAD_DOCS_REPO}" docs_repo && cd docs_repo && \
        echo "Checking out provided ref: ${NOMAD_DOCS_REPO_REF}" && \
        git checkout "${NOMAD_DOCS_REPO_REF}" && \
        # Install and build documentation \
        uv pip install . && \
        PYTHONPATH=src uv run --no-sync mkdocs build && \
        # Move built site to final destination \
        mkdir -p /app/built_docs/docs && \
        cp -r site/. /app/built_docs/docs/; \
    else \
        echo "NOMAD_DOCS_REPO and NOMAD_DOCS_REPO_REF not both set. Skipping docs build."; \
    fi

FROM builder AS gpu_action_builder

WORKDIR /app

RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --extra plugins --extra gpu-action
RUN /opt/venv/bin/python /tmp/patch_pynxtools.py

FROM builder AS cpu_action_builder

WORKDIR /app

RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --extra plugins --extra cpu-action
RUN /opt/venv/bin/python /tmp/patch_pynxtools.py

FROM base_final AS final

ARG PYTHON_VERSION=3.12

COPY --chown=nomad:${UID} --from=builder /opt/venv /opt/venv
# stem3 (QSTEM) with the libraries it needs, on the PATH of the app (the dashboard finds it there)
COPY --from=stem3_builder /out /tmp/stem3
RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends $(cat /tmp/stem3/runtime-packages.txt) \
 && rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/* \
 && install -m 755 /tmp/stem3/bin/stem3 /tmp/stem3/bin/gbmaker /opt/venv/bin/ \
 && rm -rf /tmp/stem3 \
 && ldd /opt/venv/bin/stem3 | (! grep "not found")
COPY configs/nomad.yaml nomad.yaml
COPY pyproject.toml uv.lock /opt/
# Copies the custom docs into static/docs, or nothing if the docs build was skipped
COPY --chown=nomad:${UID} --from=docs /app/built_docs/ /opt/venv/lib/python${PYTHON_VERSION}/site-packages/nomad/app/static/

RUN mkdir -p /app/.volumes/fs \
 && chown -R nomad:${UID} /app \
 && chown -R nomad:${UID} /opt/venv \
 && mkdir nomad \
 && cp /opt/venv/lib/python${PYTHON_VERSION}/site-packages/nomad/jupyterhub_config.py nomad/


USER nomad

# The application ports
EXPOSE 8000
EXPOSE 9000

VOLUME /app/.volumes/fs

FROM final AS cpu_action_final

COPY --chown=nomad:${UID} --from=cpu_action_builder /opt/venv /opt/venv

FROM final AS gpu_action_final

COPY --chown=nomad:${UID} --from=gpu_action_builder /opt/venv /opt/venv


FROM quay.io/jupyter/base-notebook:${JUPYTER_VERSION} AS jupyter_builder

ENV UV_PROJECT_ENVIRONMENT=/opt/conda \
    UV_FROZEN=1

# Fix: https://github.com/hadolint/hadolint/wiki/DL4006
# Fix: https://github.com/koalaman/shellcheck/wiki/SC3014
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

USER root

RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends \
      libgomp1 \
      libmagic1 \
      file \
      gcc \
      build-essential \
      curl \
      zip \
      unzip \
      git \
      # clean cache and logs
      && rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/* ~/.npm

# Switch back to jovyan to avoid accidental container runs as root
USER ${NB_UID}
WORKDIR "${HOME}"

COPY --from=uv_image /uv /bin/uv

RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    # Use inexact to avoid removing pre-installed packages in the environment
    # Use no-install-project to skip installing the current project (`nomad-distribution`)
    uv sync --extra plugins --extra jupyter --no-install-project --inexact
COPY patches/pynxtools_validation_no_deepcopy.py /tmp/patch_pynxtools.py
RUN /opt/conda/bin/python /tmp/patch_pynxtools.py


FROM quay.io/jupyter/base-notebook:${JUPYTER_VERSION} AS jupyter
# Fix: https://github.com/hadolint/hadolint/wiki/DL4006
# Fix: https://github.com/koalaman/shellcheck/wiki/SC3014
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

USER root

RUN apt-get update \
 && apt-get install --yes --quiet --no-install-recommends \
      libgomp1 \
      libmagic1 \
      file \
      curl \
      zip \
      unzip \
      git \
      # `nbconvert` dependencies
      # https://nbconvert.readthedocs.io/en/latest/install.html#installing-tex
      texlive-xetex \
      texlive-fonts-recommended \
      texlive-plain-generic \
      # clean cache and logs
      && rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/* ~/.npm

# Switch back to jovyan to avoid accidental container runs as root
USER ${NB_UID}
WORKDIR "${HOME}"

COPY --from=uv_image /uv /bin/uv

# Replace rather than merge environments to avoid retaining obsolete package files.
USER root
RUN rm -rf /opt/conda
COPY --from=jupyter_builder /opt/conda /opt/conda
USER ${NB_UID}

# Get rid ot the following message when you open a terminal in jupyterlab:
# groups: cannot find name for group ID 11320
RUN touch ${HOME}/.hushlogin
