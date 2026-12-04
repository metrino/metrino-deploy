# An example connector image: it holds one Trino plugin's files (here, the community openapi connector) and,
# when it runs, copies them into a shared folder and exits.
#
# It's meant to run beside Trino, as an init container: a helper Kubernetes runs in each Trino pod before Trino
# starts, which installs the connector into a folder Trino then loads plugins from.
# examples/connector-values.yaml shows the settings for that.
#
# You may not need an image at all. The simpler option is to have the init container download the plugin when
# the pod starts, pinned by its sha256; examples/connector-values.yaml shows how. An image like this one is for
# clusters that can't reach the internet, or when you want the plugin's files baked in and versioned with your
# repo.
#
# To use it for another plugin, copy this folder to connectors/<name>/, and change PLUGIN_URL and PLUGIN_SHA256.
# templates/build-connector-image.yaml builds and pushes every connectors/*/ folder.

# Download the plugin and check it against its known sha256, so a changed or broken file fails the build.
FROM alpine:3.24.2 AS download
ARG PLUGIN_URL=https://github.com/nineinchnick/trino-openapi/releases/download/v2.1/trino-openapi-2.1.zip
ARG PLUGIN_SHA256=a2b27bffde6f9f1416d30daa0ae8d5baecb2490bf08f86711dcc99af35936b85
RUN wget -qO /tmp/plugin.zip "$PLUGIN_URL" \
 && echo "$PLUGIN_SHA256  /tmp/plugin.zip" | sha256sum -c - \
 && mkdir /plugin \
 && unzip -jq /tmp/plugin.zip -d /plugin

# The image itself: just the plugin's files, and a copy command.
FROM alpine:3.24.2
COPY --from=download /plugin /plugin
# Runs as the nobody user, not root. The folder it copies into must be writable by it, as an emptyDir is.
USER 65534:65534
CMD ["cp", "-R", "/plugin/.", "/target/"]
