# Tools to build and test rdocpress. The checkout is mounted at run time.
FROM ruby:4.0

RUN apt-get update \
 && apt-get install -y --no-install-recommends git chromium nodejs npm \
 && rm -rf /var/lib/apt/lists/*

ENV BUNDLE_PATH=/usr/local/bundle
