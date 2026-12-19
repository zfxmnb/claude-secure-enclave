ARG BASE_IMAGE=debian:bookworm-slim
FROM ${BASE_IMAGE}
ARG TARGETARCH=amd64
ARG INSTALL_OS_DEPS=1
RUN if [ "$INSTALL_OS_DEPS" = 1 ]; then \
      export DEBIAN_FRONTEND=noninteractive; apt-get update; \
      apt-get install -y --no-install-recommends openssh-server openssh-client ca-certificates curl iproute2 iptables git openssl locales tzdata gzip procps nginx; \
      sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen; locale-gen en_US.UTF-8; \
      rm -rf /var/lib/apt/lists/*; \
    fi
COPY assets/${TARGETARCH}/xray /usr/local/bin/xray
COPY assets/${TARGETARCH}/uri-parser /usr/local/bin/uri-parser
COPY assets/${TARGETARCH}/claude /usr/local/bin/claude
COPY assets/${TARGETARCH}/code /usr/local/bin/code
COPY assets/geosite.dat assets/geoip.dat /usr/local/share/xray/
COPY scripts/entrypoint.sh /usr/local/bin/uri-entrypoint
COPY scripts/update-geodata.sh /usr/local/bin/update-geodata
COPY scripts/start-services.sh /usr/local/bin/enclave-services
COPY scripts/ssh-shell.sh /usr/local/bin/enclave-shell
COPY config/sshd_config /etc/enclave/sshd_config
COPY config/nginx.conf /etc/enclave/nginx.conf
ENV XRAY_LOCATION_ASSET=/usr/local/share/xray-current TZ=America/Los_Angeles LANG=en_US.UTF-8
RUN ln -s /usr/local/share/xray /usr/local/share/xray-current && \
    ln -s /run/uri-proxy/ssh-env.sh /etc/profile.d/90-enclave.sh && \
    rm -f /etc/ssh/ssh_host_* && \
    chmod 0755 /usr/local/bin/xray /usr/local/bin/uri-parser /usr/local/bin/claude /usr/local/bin/code /usr/local/bin/uri-entrypoint /usr/local/bin/update-geodata /usr/local/bin/enclave-services /usr/local/bin/enclave-shell && \
    echo /usr/local/bin/enclave-shell >> /etc/shells && usermod -s /usr/local/bin/enclave-shell root && \
    mkdir -p /root/shared
EXPOSE 22 8080
WORKDIR /root/shared
ENTRYPOINT ["/usr/local/bin/uri-entrypoint"]
