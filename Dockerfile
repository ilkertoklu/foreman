# syntax=docker/dockerfile:1
# check=error=true

# Keep in step with .ruby-version
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

WORKDIR /rails

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libvips sqlite3 bubblewrap python3 python3-venv && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Code from the model runs in Bubblewrap (app/sandboxes) with this Python, built here as nothing installs at run time.
# The wrapper, ahead of /usr/bin/bwrap on the PATH, keeps Docker's /proc masks (MXC_BWRAP_PROC=bind on the job role)
# and loads a filter that stops sandboxed code from making user namespaces of its own. Retest it with every
# mxc or Bubblewrap upgrade: https://crmne.github.io/mxc/running-in-docker/
ENV SANDBOX_PYTHON=/opt/sandbox-python
COPY bin/sandbox-python /tmp/sandbox/bin/
COPY config/mxc/requirements.txt /tmp/sandbox/config/mxc/
RUN /tmp/sandbox/bin/sandbox-python "$SANDBOX_PYTHON" && rm -rf /tmp/sandbox
COPY --chmod=755 config/mxc/bwrap-wrapper.sh /usr/local/bin/bwrap
COPY config/mxc/deny-userns-filter.py /tmp/
RUN mkdir -p /usr/local/lib/mxc && \
    python3 -I /tmp/deny-userns-filter.py /usr/local/lib/mxc/deny-userns.bpf && \
    rm /tmp/deny-userns-filter.py

ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libvips libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock ./

# -j 1 avoids a QEMU bug when building for another architecture: https://github.com/rails/bootsnap/issues/495
RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

FROM base

RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000

COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 80
CMD ["./bin/thrust", "./bin/rails", "server"]
