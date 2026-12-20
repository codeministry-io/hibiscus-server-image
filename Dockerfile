# check=skip=SecretsUsedInArgOrEnv
# SPDX-License-Identifier: GPL-2.0-or-later WITH Classpath-exception-2.0
#
# Hibiscus Server from the vendor's official release package, run without root.
# The check above is skipped because HIBISCUS_MASTER_PASSWORD_FILE holds a path, not a secret.
#
# Updating the package: change HIBISCUS_VERSION and HIBISCUS_SHA256 together. The value is the content of
# the vendor's hibiscus-server-<version>.zip.SHA-256 file, and the workflow Signature checks the PGP
# signature of the package that has it.
#
# codeministry fork: this branch builds the vendor's nightly package 2.15.0 of 2026-12-20, which fetches credit
# card transactions (DKKKU) and keeps further identical transactions of one fetch (duplicate detection, #168),
# with two corrections from forks laid over it until they are released upstream:
#   - hbci4java: card transactions that are not finalized are reported as unbooked
#   - Hibiscus: the balance job of a card account no longer takes the card job down
# The vendor rebuilds the nightly daily and signs nothing, so the package of one day is kept as a release
# asset of this fork and pinned by its checksum. The signed release 2.14.0 lacks #168; switch back to the
# vendor's signed release when one carries it.
ARG HIBISCUS_VERSION=2.15.0-nightly
ARG HIBISCUS_SHA256=29e61ae84e96abd2a1255a3f14d2a5f3ddfc5beb3e73e03554b42afce685e7c6
ARG HIBISCUS_URL=https://github.com/codeministry-io/hibiscus-server-image/releases/download/vendor-2.15.0-nightly-20261220/hibiscus-server-2.15.0-nightly-20261220.zip
ARG HBCI4JAVA_REF=8105c31dadf76c2a05bf5fab25064b1c4e9c1dec
ARG HIBISCUS_REF=cb05ad100c2321f5468d8d07609607be522bf05b

FROM eclipse-temurin:21-jdk-noble@sha256:43151467884a80872f6b3683c08969a8d07188ce3d0c357da52bb7e931c350c1 AS build
ARG HIBISCUS_VERSION
ARG HIBISCUS_SHA256
ARG HIBISCUS_URL
ARG HBCI4JAVA_REF
ARG HIBISCUS_REF
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# The package is a remote file pinned by its checksum; hadolint takes the address in a variable for a local path.
# hadolint ignore=DL3020
ADD --checksum=sha256:${HIBISCUS_SHA256} \
    ${HIBISCUS_URL} \
    /build/hibiscus-server.zip
ADD https://github.com/codeministry-io/hbci4java.git#${HBCI4JAVA_REF} /build/hbci4java
ADD https://github.com/codeministry-io/hibiscus.git#${HIBISCUS_REF} /build/hibiscus

WORKDIR /build/stage
# The archive holds one top-level directory "hibiscus-server". The Windows binaries are not needed on Linux.
RUN jar xf /build/hibiscus-server.zip \
 && test -f hibiscus-server/jameica-linux64.jar \
 && grep -q "name=\"hibiscus.server\" version=\"${HIBISCUS_VERSION}\"" hibiscus-server/plugins/hibiscus.server/plugin.xml \
 && rm -f hibiscus-server/jameicaserver.exe hibiscus-server/jameica-win64.jar \
 && rm -rf hibiscus-server/lib/swt/win64 \
 && find hibiscus-server -type d -exec chmod 0755 {} + \
 && find hibiscus-server -type f -exec chmod 0644 {} +

# The HBCI library from the fork replaces the one of the package; exactly one jar of it may be on the class path.
WORKDIR /build/hbci4java
RUN ./gradlew --no-daemon --quiet jar \
 && test "$(find /build/stage/hibiscus-server/plugins/hibiscus/lib -name 'hbci4j-core-*.jar' | wc -l)" = 1 \
 && rm /build/stage/hibiscus-server/plugins/hibiscus/lib/hbci4j-core-*.jar \
 && cp build/libs/hbci4j-core-*.jar /build/stage/hibiscus-server/plugins/hibiscus/lib/ \
 && chmod 0644 /build/stage/hibiscus-server/plugins/hibiscus/lib/hbci4j-core-*.jar

# The two classes the Hibiscus fork changes are compiled against the package itself and replace their
# counterparts in the plugin's jar; everything else of the plugin stays the vendor's.
RUN cp=$(find /build/stage/hibiscus-server -name '*.jar' | tr '\n' ':') \
 && mkdir /build/hibiscus-classes \
 && javac -nowarn -encoding ISO-8859-1 -proc:none -d /build/hibiscus-classes -cp "$cp" \
      /build/hibiscus/src/de/willuhn/jameica/hbci/server/BPDUtil.java \
      /build/hibiscus/src/de/willuhn/jameica/hbci/synchronize/hbci/HBCISynchronizeJobKontoauszug.java \
 && jar uf /build/stage/hibiscus-server/plugins/hibiscus/hibiscus.jar -C /build/hibiscus-classes . \
 && jar tf /build/stage/hibiscus-server/plugins/hibiscus/hibiscus.jar | grep -qF "BPDUtil\$Query.class" \
 && chmod 0644 /build/stage/hibiscus-server/plugins/hibiscus/hibiscus.jar

COPY launcher/HibiscusLauncher.java /build/src/HibiscusLauncher.java
RUN javac --release 21 -Xlint:all -Werror -d /build/launcher /build/src/HibiscusLauncher.java \
 && mkdir -m 0700 /build/data

FROM gcr.io/distroless/java21-debian12:nonroot@sha256:7e37784d94dccbf5ccb195c73b295f5ad00cd266512dfbac12eb9c3c28f8077d
ARG HIBISCUS_VERSION
ARG VERSION=dev

LABEL org.opencontainers.image.title="hibiscus-server" \
      org.opencontainers.image.description="Hibiscus Server (FinTS/HBCI banking server) from the vendor's release package, unofficial community image" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.licenses="GPL-2.0-or-later WITH Classpath-exception-2.0" \
      org.opencontainers.image.source="https://github.com/codeministry-io/hibiscus-server-image" \
      org.opencontainers.image.url="https://github.com/encircle360-oss/hibiscus-server-image" \
      org.opencontainers.image.documentation="https://github.com/encircle360-oss/hibiscus-server-image#readme" \
      org.opencontainers.image.vendor="encircle360 GmbH" \
      org.opencontainers.image.authors="encircle360 GmbH and contributors <oss@encircle360.com>" \
      org.opencontainers.image.base.name="gcr.io/distroless/java21-debian12:nonroot" \
      com.encircle360.hibiscus-server.version="${HIBISCUS_VERSION}"

COPY --from=build --chown=0:0 /build/stage/hibiscus-server /opt/hibiscus
COPY --from=build --chown=0:0 /build/launcher /opt/hibiscus-launcher
COPY --chown=0:0 --chmod=0644 LICENSE SOURCES.md /usr/share/doc/hibiscus-server-image/
# A fresh named volume inherits owner and mode: the user directory is writable without root and closed
# to others, which matters because Jameica creates its own files with the default umask.
COPY --from=build --chown=65532:65532 --chmod=0700 /build/data /data

# Jameica resolves cfg/, plugins/ and lib/ relative to the working directory.
WORKDIR /opt/hibiscus

# The variable names a file of the secret mount, not a secret.
# hadolint ignore=DL3064
ENV TZ=Europe/Berlin \
    HIBISCUS_WORKDIR=/data \
    HIBISCUS_MASTER_PASSWORD_FILE=/run/secrets/hibiscus/master-password \
    JDK_JAVA_OPTIONS="-XX:MaxRAMPercentage=70 -XX:+ExitOnOutOfMemoryError"

# 65532 is the "nonroot" account of the distroless base image.
USER 65532:65532
VOLUME ["/data"]
EXPOSE 8080

ENTRYPOINT ["java", "-Djava.net.preferIPv4Stack=true", "-Djava.io.tmpdir=/tmp", \
            "-cp", "/opt/hibiscus-launcher:/opt/hibiscus/jameica-linux64.jar", \
            "HibiscusLauncher"]
