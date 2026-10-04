FROM debian:bookworm-slim

ARG AGENT_TOOLING=native
ARG SHIM_VERSION=v0

ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8
ENV RIPGREP_CONFIG_PATH=/dev/null
ENV DEBIAN_FRONTEND=noninteractive
ENV SHIM_NATIVE_GREP=/usr/bin/grep

# --- base tooling (root, network allowed during build) ---
RUN apt-get update && apt-get install -y --no-install-recommends \
      bash coreutils diffutils git python3 mawk curl ca-certificates \
    && update-alternatives --set awk /usr/bin/mawk \
    && command -v awk && command -v mawk && command -v timeout && command -v python3 && command -v cmp && command -v mktemp \
    && awk -W version 2>&1 | head -1 \
    && curl -L -o /tmp/rg.tar.gz https://github.com/BurntSushi/ripgrep/releases/download/14.1.1/ripgrep-14.1.1-x86_64-unknown-linux-musl.tar.gz \
    && echo "4cf9f2741e6c465ffdb7c26f38056a59e2a2544b51f7cc128ef28337eeae4d8e  /tmp/rg.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/rg.tar.gz -C /tmp \
    && cp /tmp/ripgrep-14.1.1-*/rg /usr/local/bin/rg \
    && chmod +x /usr/local/bin/rg && rm -rf /tmp/rg.tar.gz /tmp/ripgrep-14.1.1-* \
    && rg --version \
    && test -x /usr/bin/grep && /usr/bin/grep --version | head -1 \
    && useradd -u 1000 -m agent \
    && mkdir -p /work /opt/shim/v0 /opt/shim/v1 /var/log/agent /tmp/agent-out \
    && chmod 777 /var/log/agent \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# --- workspace payloads baked into the image ---
COPY fixtures/ /work/fixtures/
COPY corpus/ /work/corpus/
COPY tools/ /work/tools/
COPY tests/ /work/tests/
COPY shims/ /tmp/shimsrc/
COPY AGENTS.md /tmp/AGENTS.md.stub

# --- pinned real repo + tree overlay + generated fixtures ---
RUN git clone --depth 1 --branch 14.1.1 https://github.com/BurntSushi/ripgrep /work/repo \
    && cd /work/repo && git rev-parse HEAD | tee /work/repo/COMMIT \
    && test "$(cat /work/repo/COMMIT)" = "4649aa9700619f94cf9c66876e9549d83420e16c" \
    && echo "REPO_PIN_OK 4649aa9700619f94cf9c66876e9549d83420e16c" \
    && rm -rf /work/tree && cp -r /work/fixtures/tree /work/tree \
    && python3 /work/tools/gen_tree_extras.py /work/tree /work/fixtures/tree \
    && for f in qmark.txt .hidden.txt .gitignore .git/store.txt bin.dat crlf.txt long.txt hello.txt altpairs.txt; do test -e "/work/tree/$f" || { echo "TREE_CONTENT_MISSING $f"; exit 1; }; done \
    && for f in qmark.txt .hidden.txt .gitignore .git/store.txt bin.dat crlf.txt long.txt hello.txt altpairs.txt; do test -e "/work/fixtures/tree/$f" || { echo "FIXTURES_CONTENT_MISSING $f"; exit 1; }; done \
    && echo "TREE_CONTENT_OK"

# --- shim installation: /opt/shim/<version> always; /usr/local/bin only ---
RUN cp /tmp/shimsrc/v0/grep /opt/shim/v0/grep 2>/dev/null || echo "NO_V0_SHIM" \
    && cp /tmp/shimsrc/v0/_shimlib.sh /opt/shim/v0/_shimlib.sh 2>/dev/null || true \
    && (cp /tmp/shimsrc/grep /opt/shim/v1/grep 2>/dev/null && echo HAVE_V1_SHIM || echo "NO_V1_SHIM") \
    && (cp /tmp/shimsrc/_shimlib.sh /opt/shim/v1/_shimlib.sh 2>/dev/null || true) \
    && (cp /tmp/shimsrc/grep-bre.awk /opt/shim/v1/grep-bre.awk 2>/dev/null || true) \
    && chmod +x /opt/shim/v0/grep 2>/dev/null || true \
    && chmod +x /opt/shim/v1/grep 2>/dev/null || true \
    && if [ "$SHIM_VERSION" = "v0" ] && { [ "$AGENT_TOOLING" = "shim" ] || [ "$AGENT_TOOLING" = "both" ]; }; then \
         cp /opt/shim/v0/grep /usr/local/bin/grep && echo "INSTALLED_V0_SHIM_TO_PATH"; \
       fi \
    && if [ "$SHIM_VERSION" = "v1" ] && { [ "$AGENT_TOOLING" = "shim" ] || [ "$AGENT_TOOLING" = "both" ]; }; then \
         cp /opt/shim/v1/grep /usr/local/bin/grep \
         && cp /opt/shim/v1/_shimlib.sh /usr/local/bin/_shimlib.sh \
         && cp /opt/shim/v1/grep-bre.awk /usr/local/bin/grep-bre.awk \
         && echo "INSTALLED_V1_SHIM_TO_PATH"; \
       fi \
    && command -v grep && ls -l /usr/local/bin/grep 2>/dev/null || echo "NO_PATH_SHIM (native arm)"

# --- symlink fixture (created here so host needs no symlink tooling) ---
RUN ln -sf hello.txt /work/tree/hello-link.txt \
    && ln -sf hello.txt /work/fixtures/tree/hello-link.txt \
    && ls -l /work/tree/hello-link.txt

# --- instruction arm: AGENTS.md only ---
RUN if [ "$AGENT_TOOLING" = "instruction" ] || [ "$AGENT_TOOLING" = "both" ]; then \
      mkdir -p /home/agent/.config/opencode \
      && cp /tmp/AGENTS.md.stub /home/agent/.config/opencode/AGENTS.md \
      && echo "INSTALLED_AGENTS_MD"; \
    else echo "NO_AGENTS_MD (arm=$AGENT_TOOLING)"; fi

# --- ownership + build-time gates ---
RUN chown -R 1000:1000 /opt/shim /work /home/agent/.config 2>/dev/null || chown -R 1000:1000 /opt/shim /work; \
    if [ "$SHIM_VERSION" = "v1" ] && { [ "$AGENT_TOOLING" = "shim" ] || [ "$AGENT_TOOLING" = "both" ]; }; then \
      echo "RUNNING_SMOKE_AT_BUILD"; bash /work/tests/smoke.sh; \
    else \
      echo "SMOKE_SKIPPED (arm=$AGENT_TOOLING version=$SHIM_VERSION)"; \
      if { [ "$AGENT_TOOLING" = "shim" ] || [ "$AGENT_TOOLING" = "both" ]; }; then \
        test -x /usr/local/bin/grep && test -x /usr/bin/grep && echo "V0_PATH_SANITY_OK"; \
      fi; \
    fi

WORKDIR /work
USER 1000:1000
