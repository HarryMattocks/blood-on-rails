# The official Ruby image with the Blood engine beside CRuby. The context is a folder made by package.sh inside that same image,
# with docker/ruby in it.
ARG RUBY_VERSION=3.3.14
FROM docker.io/library/ruby:$RUBY_VERSION-slim
COPY . /opt/bor
RUN mv /usr/local/bin/ruby /usr/local/bin/cruby && mv /opt/bor/ruby /usr/local/bin/ruby && ln -s /opt/bor/bin/bor /usr/local/bin/bor
ENV BOR_CRUBY=/usr/local/bin/cruby
