FROM python:3.12-slim

# Install base dev tools, Node.js 20 LTS, GitHub CLI, and psql
RUN apt-get update && apt-get install -y --no-install-recommends \
        curl \
        ca-certificates \
        gnupg \
        git \
        make \
        jq \
        wget \
        unzip \
        openssh-client \
        ripgrep \
        postgresql-client \
    && curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        | tee /etc/apt/sources.list.d/github-cli.list > /dev/null \
    && apt-get update \
    && apt-get install -y --no-install-recommends nodejs gh \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Install shared libraries Playwright's Chromium (headless shell and full
# build) needs at runtime, plus a base font so pages render text
RUN apt-get update && apt-get install -y --no-install-recommends \
        libglib2.0-0t64 \
        libnss3 \
        libnspr4 \
        libatk1.0-0t64 \
        libatk-bridge2.0-0t64 \
        libatspi2.0-0t64 \
        libdbus-1-3 \
        libgbm1 \
        libxkbcommon0 \
        libxcomposite1 \
        libxdamage1 \
        libxfixes3 \
        libxrandr2 \
        libcups2t64 \
        libpango-1.0-0 \
        libcairo2 \
        fonts-liberation \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Install Eclipse Temurin 17 JDK, Docker CLI, Docker Compose plugin, Terraform, Stripe CLI
RUN mkdir -p /etc/apt/keyrings \
    && wget -qO - https://packages.adoptium.net/artifactory/api/gpg/key/public \
        | gpg --dearmor -o /usr/share/keyrings/adoptium-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/adoptium-archive-keyring.gpg] https://packages.adoptium.net/artifactory/deb bookworm main" \
        | tee /etc/apt/sources.list.d/adoptium.list > /dev/null \
    && curl -fsSL https://download.docker.com/linux/debian/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian bookworm stable" \
        | tee /etc/apt/sources.list.d/docker.list > /dev/null \
    && curl -fsSL https://apt.releases.hashicorp.com/gpg \
        | gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com bookworm main" \
        | tee /etc/apt/sources.list.d/hashicorp.list > /dev/null \
    && curl -fsSL https://packages.stripe.dev/api/security/keypair/stripe-cli-gpg/public \
        | gpg --dearmor -o /usr/share/keyrings/stripe-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/stripe-archive-keyring.gpg] https://packages.stripe.dev/stripe-cli-debian-local stable main" \
        | tee /etc/apt/sources.list.d/stripe.list > /dev/null \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        temurin-17-jdk \
        docker-ce-cli \
        docker-compose-plugin \
        terraform \
        stripe \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Set JAVA_HOME via stable symlink (arch-agnostic)
RUN ln -sf "$(readlink -f /usr/bin/java | sed 's|/bin/java||')" /usr/local/java-home
ENV JAVA_HOME=/usr/local/java-home

# Install AWS CLI v2 (arch-aware)
RUN ARCH=$(dpkg --print-architecture) \
    && if [ "$ARCH" = "amd64" ]; then AWS_ARCH="x86_64"; else AWS_ARCH="aarch64"; fi \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip" -o /tmp/awscli.zip \
    && unzip /tmp/awscli.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/aws /tmp/awscli.zip

# Install Claude Code CLI and pnpm globally. Docker caches this layer, so pass
# a new value to pick up a newer release, e.g.:
#   docker compose build --build-arg CLAUDE_CODE_VERSION=$(date +%s)
# or pin an exact version with --build-arg CLAUDE_CODE_VERSION=2.1.296.
ARG CLAUDE_CODE_VERSION=latest
RUN case "$CLAUDE_CODE_VERSION" in \
        [0-9]*.[0-9]*.[0-9]*) PKG="@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" ;; \
        *) PKG="@anthropic-ai/claude-code@latest" ;; \
    esac \
    && npm install -g "$PKG" pnpm

RUN useradd -m appuser && mkdir -p /home/appuser/.claude /home/appuser/.claude-host && chown appuser:appuser /home/appuser/.claude /home/appuser/.claude-host

WORKDIR /app

# Install dependencies first for layer caching
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Python packages for agents' own scripts (not used by the bridge itself)
RUN pip install --no-cache-dir matplotlib

# Copy application source and project config
COPY src/ ./src/
COPY projects.json .

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh && chown -R appuser:appuser /app

USER appuser

WORKDIR /app/src

ENTRYPOINT ["/entrypoint.sh"]
CMD ["python", "main.py"]
