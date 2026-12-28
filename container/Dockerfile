ARG UBUNTU_VERSION=22.04

FROM ubuntu:${UBUNTU_VERSION} AS builder

ARG NVIM_VERSION=0.12.6
ARG YAZI_VERSION=26.9.1
ARG LAZYDOCKER_VERSION=0.25.2
ARG ZELLIJ_VERSION=0.46.2
ARG TMUX_VERSION=3.5a
ARG TPM_COMMIT=e261deb1b47614eed3400089ce7197dc68acc4eb

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
    bison \
    build-essential \
    ca-certificates \
    curl \
    git \
    libevent-dev \
    libncurses-dev \
    libutf8proc-dev \
    pkg-config \
    unzip \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp/build

RUN mkdir -p /opt/dotfiles/bin /opt/dotfiles/lib /opt/dotfiles/share /opt/dotfiles/nvim

RUN curl -fsSL -o nvim.tar.gz \
      "https://github.com/neovim/neovim/releases/download/v${NVIM_VERSION}/nvim-linux-x86_64.tar.gz" \
 && tar -C /opt/dotfiles/nvim --strip-components=1 -xzf nvim.tar.gz \
 && ln -sfn ../nvim/bin/nvim /opt/dotfiles/bin/nvim

RUN curl -fsSL -o yazi.zip \
      "https://github.com/sxyazi/yazi/releases/download/v${YAZI_VERSION}/yazi-x86_64-unknown-linux-musl.zip" \
 && unzip -q yazi.zip -d yazi-extract \
 && install -m 0755 yazi-extract/yazi-x86_64-unknown-linux-musl/yazi /opt/dotfiles/bin/yazi \
 && install -m 0755 yazi-extract/yazi-x86_64-unknown-linux-musl/ya /opt/dotfiles/bin/ya

RUN curl -fsSL -o lazydocker.tar.gz \
      "https://github.com/jesseduffield/lazydocker/releases/download/v${LAZYDOCKER_VERSION}/lazydocker_${LAZYDOCKER_VERSION}_Linux_x86_64.tar.gz" \
 && tar -xzf lazydocker.tar.gz -C . lazydocker \
 && install -m 0755 lazydocker /opt/dotfiles/bin/lazydocker

RUN curl -fsSL -o zellij.tar.gz \
      "https://github.com/zellij-org/zellij/releases/download/v${ZELLIJ_VERSION}/zellij-x86_64-unknown-linux-musl.tar.gz" \
 && tar -xzf zellij.tar.gz -C . zellij \
 && install -m 0755 zellij /opt/dotfiles/bin/zellij

RUN curl -fsSL -o tmux.tar.gz \
      "https://github.com/tmux/tmux/releases/download/${TMUX_VERSION}/tmux-${TMUX_VERSION}.tar.gz" \
 && tar -xzf tmux.tar.gz \
 && cd "tmux-${TMUX_VERSION}" \
 && ./configure --prefix=/opt/dotfiles --enable-utf8proc \
      LDFLAGS="-Wl,-rpath,/opt/dotfiles/lib -Wl,--disable-new-dtags" \
 && make -j"$(nproc)" \
 && install -m 0755 tmux /opt/dotfiles/bin/tmux \
 && for lib in $(ldd tmux | awk '/=> \// {print $3}'); do \
      case "$(basename "$lib")" in \
        libc.so.6|libm.so.6|libdl.so.2|libpthread.so.0|librt.so.1|libresolv.so.2|ld-linux*) ;; \
        *) cp -L "$lib" "/opt/dotfiles/lib/$(basename "$lib")" ;; \
      esac; \
    done

RUN git clone https://github.com/tmux-plugins/tpm /opt/dotfiles/share/tpm \
 && git -C /opt/dotfiles/share/tpm checkout "${TPM_COMMIT}" \
 && rm -rf /opt/dotfiles/share/tpm/.git

COPY bashrc bash_profile tmux.conf /opt/dotfiles/config/
COPY config/nvim /opt/dotfiles/config/config/nvim
COPY config/zellij /opt/dotfiles/config/config/zellij
COPY config/yazi /opt/dotfiles/config/config/yazi

RUN mkdir -p /tmp/yazi-home /tmp/yazi/config \
 && cp -R /opt/dotfiles/config/config/yazi /tmp/yazi/config/yazi \
 && HOME=/tmp/yazi-home \
    XDG_CONFIG_HOME=/tmp/yazi/config \
    XDG_DATA_HOME=/tmp/yazi/data \
    XDG_STATE_HOME=/tmp/yazi/state \
    XDG_CACHE_HOME=/tmp/yazi/cache \
    /opt/dotfiles/bin/ya pkg install \
 && rm -rf /opt/dotfiles/config/config/yazi/plugins \
 && cp -R /tmp/yazi/config/yazi/plugins /opt/dotfiles/config/config/yazi/plugins

RUN chown -R root:root /opt/dotfiles \
 && find /opt/dotfiles -type d -exec chmod 0755 {} + \
 && find /opt/dotfiles -type f ! -perm -u+x -exec chmod 0644 {} + \
 && find /opt/dotfiles -type f -perm -u+x -exec chmod 0755 {} +

FROM ubuntu:${UBUNTU_VERSION}

COPY --from=builder /opt/dotfiles /opt/dotfiles
