# The official Ruby image with the Blood engine as its `ruby`. The context is a folder made by package.sh inside that same image.
ARG RUBY_VERSION=3.3.14
FROM docker.io/library/ruby:$RUBY_VERSION-slim
COPY . /opt/bor
ENV PATH="/opt/bor/bin:$PATH"
CMD ["ruby", "-e", "puts RUBY_DESCRIPTION"]
