# Example connector image

A small image holding one Trino plugin, the community [openapi connector](https://github.com/nineinchnick/trino-openapi),
that copies its files into `/target` and exits. It runs as an init container in each Trino pod, which installs the
connector before Trino starts. See the comments in the [Dockerfile](Dockerfile) for when you'd want this, and
[examples/connector-values.yaml](../../examples/connector-values.yaml) for the settings that use it.

To try it on your machine:

```
docker build -t connector-example connectors/example
mkdir -m 777 out && docker run --rm -v "$PWD/out:/target" connector-example && ls out
```
