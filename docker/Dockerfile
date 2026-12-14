# pre-build stage
FROM node:24.22.1-alpine as node

# npm and corepack are only needed to build assets and to install pnpm in
# non-production images; production only runs the node binary
FROM node AS node-modules
ARG RAILS_ENV=production
RUN if [ "$RAILS_ENV" = "production" ]; then \
  rm -rf /usr/local/lib/node_modules/* \
  && rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack; \
  fi

# #3714: a tiktoken_ruby (o contador de tokens, Autonomia::Agents::OrcamentoDeContexto) é Rust. Esta imagem instala as
# gems do código-fonte (force_ruby_platform, no pre-builder), e compilá-la pede cargo e clang, que ficam só neste
# estágio: o pre-builder recebe a gem pronta e a camada do grpc não muda. O estágio fica no cache enquanto as versões
# não mudam; elas têm de ser as do Gemfile.lock (tests/instagram_testers/deploy-paths_test.py confere). Se divergirem,
# o bundle install tenta compilar a do lock sem cargo e o build falha. O código-fonte e os arquivos da compilação (ext/)
# saem na mesma camada: para a imagem só vai a extensão compilada. O -crt-static deixa o Rust gerar uma biblioteca
# dinâmica no musl.
FROM ruby:3.4.13-alpine3.23 AS tiktoken
ARG RB_SYS_VERSION=0.9.130
ARG TIKTOKEN_VERSION=0.0.18
ENV GEM_HOME="/gems/ruby/3.4.0"
RUN apk add --no-cache build-base cargo clang-dev \
  && gem install rb_sys -v "$RB_SYS_VERSION" --no-document \
  && RUSTFLAGS="-C target-feature=-crt-static" gem install tiktoken_ruby -v "$TIKTOKEN_VERSION" --platform ruby \
    --ignore-dependencies --no-document \
  && rm -rf "$GEM_HOME/gems/tiktoken_ruby-$TIKTOKEN_VERSION/ext" "$GEM_HOME/cache" /root/.cargo

FROM ruby:3.4.13-alpine3.23 AS pre-builder

ARG NODE_VERSION="24.22.1"
ARG PNPM_VERSION="10.2.0"
ENV NODE_VERSION=${NODE_VERSION}
ENV PNPM_VERSION=${PNPM_VERSION}

# ARG default to production settings
# For development docker-compose file overrides ARGS
ARG BUNDLE_WITHOUT="development:test"
ENV BUNDLE_WITHOUT ${BUNDLE_WITHOUT}
ENV BUNDLER_VERSION=2.5.16

ARG RAILS_SERVE_STATIC_FILES=true
ENV RAILS_SERVE_STATIC_FILES ${RAILS_SERVE_STATIC_FILES}

ARG RAILS_ENV=production
ENV RAILS_ENV ${RAILS_ENV}

# 6144: com a onda 2 do agendamento (#1209) o vite build passou de 4 GB e o deploy de 10/10 falhou por heap (runner 16 GB).
# 8192: o deploy do #3051 (20/11) estourou 6 GB duas vezes (#3086). Teto prático: o runner tem 16 GB e o Ruby/Docker
# rodam junto. Passou disso, atacar o consumo do vite build em vez de subir o limite (#3088).
# Os jobs de teste que rodam o vite build usam o mesmo teto (.github/workflows, NODE_OPTIONS).
ARG NODE_OPTIONS="--max-old-space-size=8192 --openssl-legacy-provider"
ENV NODE_OPTIONS ${NODE_OPTIONS}

ENV BUNDLE_PATH="/gems"

RUN apk update && apk add --no-cache \
  openssl \
  tar \
  build-base \
  tzdata \
  postgresql-dev \
  postgresql-client \
  git \
  curl \
  xz \
  && mkdir -p /var/app \
  && gem install bundler -v "$BUNDLER_VERSION"

COPY --from=node /usr/local/bin/node /usr/local/bin/
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

RUN npm install -g pnpm@${PNPM_VERSION}

RUN echo 'export PNPM_HOME="/root/.local/share/pnpm"' >> /root/.shrc \
  && echo 'export PATH="$PNPM_HOME:$PATH"' >> /root/.shrc \
  && export PNPM_HOME="/root/.local/share/pnpm" \
  && export PATH="$PNPM_HOME:$PATH" \
  && pnpm --version

# Persist the environment variables in Docker
ENV PNPM_HOME="/root/.local/share/pnpm"
ENV PATH="$PNPM_HOME:$PATH"

WORKDIR /app

# natively compile grpc and protobuf to support alpine musl (dialogflow-docker workflow)
# https://github.com/googleapis/google-cloud-ruby/issues/13306
# adding xz as nokogiri was failing to build libxml
# https://github.com/chatwoot/chatwoot/issues/4045
RUN apk update && apk add --no-cache build-base musl ruby-full ruby-dev gcc make musl-dev openssl openssl-dev g++ linux-headers xz vips
RUN bundle config set --local force_ruby_platform true

# #2012: o grpc compilado do código-fonte leva ~15 min (dos 23 min de build do deploy de 21/10). Numa camada própria,
# antes do Gemfile, trocar outra gem não o recompila: o bundle install abaixo encontra o grpc já instalado e só o usa.
# A versão tem de ser a do Gemfile.lock (tests/instagram_testers/deploy-paths_test.py confere). Se divergir, o bundle
# install instala a certa e só se perde o atalho. Sem dependências aqui: as do grpc vêm do bundle, nas versões do lock.
ARG GRPC_VERSION=1.72.0
RUN gem install grpc -v "$GRPC_VERSION" --platform ruby --ignore-dependencies --no-document \
  --install-dir "$BUNDLE_PATH/ruby/3.4.0"

# #3714: a tiktoken_ruby já compilada (e o rb_sys do lock), do estágio acima. O bundle install a encontra e só a usa.
COPY --from=tiktoken /gems/ /gems/

COPY Gemfile Gemfile.lock ./

# Do not install development or test gems in production
RUN if [ "$RAILS_ENV" = "production" ]; then \
  bundle config set without 'development test'; bundle install -j 4 -r 3; \
  else bundle install -j 4 -r 3; \
  fi

COPY package.json pnpm-lock.yaml ./
RUN pnpm i

COPY . /app

# creating a log directory so that image wont fail when RAILS_LOG_TO_STDOUT is false
# https://github.com/chatwoot/chatwoot/issues/701
RUN mkdir -p /app/log

# generate production assets if production environment
RUN if [ "$RAILS_ENV" = "production" ]; then \
  SECRET_KEY_BASE=precompile_placeholder RAILS_LOG_TO_STDOUT=enabled bundle exec rake assets:precompile \
  && node scripts/compress-vite-assets.mjs \
  && rm -rf spec tests node_modules tmp/cache; \
  fi

# Generate .git_sha file with current commit hash
RUN git rev-parse HEAD > /app/.git_sha

# Remove unnecessary files
RUN rm -rf /gems/ruby/3.4.0/cache/*.gem \
  && find /gems/ruby/3.4.0/gems/ \( -name "*.c" -o -name "*.o" \) -delete \
  && rm -rf .git \
  && rm .gitignore

# final build stage
FROM ruby:3.4.13-alpine3.23

ARG NODE_VERSION="24.22.1"
ARG PNPM_VERSION="10.2.0"
ENV NODE_VERSION=${NODE_VERSION}
ENV PNPM_VERSION=${PNPM_VERSION}

ARG BUNDLE_WITHOUT="development:test"
ENV BUNDLE_WITHOUT ${BUNDLE_WITHOUT}
ENV BUNDLER_VERSION=2.5.16

ARG EXECJS_RUNTIME="Disabled"
ENV EXECJS_RUNTIME ${EXECJS_RUNTIME}

ARG RAILS_SERVE_STATIC_FILES=true
ENV RAILS_SERVE_STATIC_FILES ${RAILS_SERVE_STATIC_FILES}

ARG BUNDLE_FORCE_RUBY_PLATFORM=1
ENV BUNDLE_FORCE_RUBY_PLATFORM ${BUNDLE_FORCE_RUBY_PLATFORM}

ARG RAILS_ENV=production
ENV RAILS_ENV ${RAILS_ENV}
ENV BUNDLE_PATH="/gems"

# `ca-certificates` é declarado de propósito, apesar de a imagem base já trazê-lo. A aplicação fala
# HTTPS com serviços externos a partir daqui — a base de condições gerais da SUSEP, entre outros —
# e depender de um pacote que veio junto por acaso é depender de decisão de terceiro. Declarado,
# uma troca de imagem base não leva o armazenamento de CA embora em silêncio.
#
# NÃO é conserto de nada: em 04/09/2026 a cadeia daquela API passou a encadear por `Root YR`, e eu
# achei que fosse raiz desconhecida. Não é — `Root YR` é cross-signed por `ISRG Root X1`, de 2015,
# e a cadeia valida contra qualquer armazenamento que a tenha (conferido com `openssl verify`).
# O que falhava era o LibreSSL 3.3.6 do macOS numa máquina de desenvolvimento; a imagem usa
# OpenSSL e não tem esse comportamento.
#
# apk upgrade picks up Alpine security fixes released after the base image
RUN apk update && apk upgrade --no-cache && apk add --no-cache \
  build-base \
  ca-certificates \
  openssl \
  tzdata \
  postgresql-client \
  imagemagick \
  ghostscript \
  git \
  vips \
  tesseract-ocr \
  tesseract-ocr-data-por \
  poppler-utils \
  ffmpeg \
  && gem install bundler -v "$BUNDLER_VERSION"

# Restrict libvips to its trusted image loaders when generating variants
ENV VIPS_BLOCK_UNTRUSTED=1

COPY --from=node /usr/local/bin/node /usr/local/bin/
COPY --from=node-modules /usr/local/lib/node_modules /usr/local/lib/node_modules

RUN if [ "$RAILS_ENV" != "production" ]; then \
  apk add --no-cache curl \
  && ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
  && npm install -g pnpm@${PNPM_VERSION} \
  && pnpm --version; \
  fi

COPY --from=pre-builder /gems/ /gems/
COPY --from=pre-builder /app /app

# Copy .git_sha file from pre-builder stage
COPY --from=pre-builder /app/.git_sha /app/.git_sha

WORKDIR /app

EXPOSE 3000
