source 'https://rubygems.org'

ruby '3.4.13'

##-- base gems for rails --##

gem 'rack-cors', '2.0.0', require: 'rack/cors'
gem 'rails', '8.0.5.2'
gem 'sprockets-rails', '~> 3.5'

# Reduces boot times through caching; required in config/boot.rb
gem 'bootsnap', require: false

##-- rails application helper gems --##
gem 'acts-as-taggable-on'
gem 'attr_extras'
gem 'browser'
gem 'hashie'
gem 'jbuilder'
gem 'kaminari'
gem 'responders', '>= 3.1.1'
gem 'rest-client'
gem 'telephone_number'
gem 'tzinfo-data'
gem 'valid_email2'
gem 'email-provider-info'
gem 'gemoji'
# compress javascript config.assets.js_compressor
gem 'uglifier'
##-- used for single column multiple binary flags in notification settings/feature flagging --##
gem 'flag_shih_tzu'
# Random name generator for user names
gem 'haikunator'
# Template parsing safely
gem 'liquid'
# Parse Markdown to HTML
gem 'commonmarker'
# Validate Data against JSON Schema
gem 'json_schemer'
# used in swagger build
gem 'json_refs'
# Rack middleware for blocking & throttling abusive requests
gem 'rack-attack', '>= 6.7.0'
# a utility tool for streaming, flexible and safe downloading of remote files
gem 'down'
# SSRF-safe URL fetching
gem 'ssrf_filter', '~> 1.5'
# authentication type to fetch and send mail over oauth2.0
gem 'gmail_xoauth'
# Convite de reunião no e-mail (#1984): lê o .ics (RFC 5545) e monta a resposta (iMIP, RFC 6047)
gem 'icalendar', '~> 2.12.5'
# Lock net-smtp to 0.3.4 to avoid issues with gmail_xoauth2
gem 'net-smtp',  '~> 0.3.4'
# Prevent CSV injection
gem 'csv-safe'
# Excel (.xlsx) export of the CRM list
gem 'caxlsx', '~> 4.5'
# PDF dos relatórios (A4 deitado, Inter embutida): Ruby puro, sem programa novo na imagem
gem 'prawn', '~> 2.4.0'
gem 'prawn-table', '~> 0.2'
gem 'matrix', '~> 0.4' # o prawn 2.4 usa; saiu das gems padrão do Ruby 3.1+

##-- for active storage --##
gem 'aws-sdk-s3', require: false
gem 'aws-sdk-sesv2', require: false
gem 'azure-blob', require: false
gem 'google-cloud-storage', '>= 1.48.0', require: false
gem 'image_processing'
# Fork (upgrade 4.19.1, #3119): marcel 1.2 changes how attachment content types are detected (HTML, SVG and
# others). Keep the fork version until a change to attachment typing is decided on purpose.
gem 'marcel', '~> 1.1.0'
# Rails 8.0.5.1+ requires the API that blocks untrusted libvips operations.
gem 'ruby-vips', '~> 2.2', '>= 2.2.1', require: false

##-- for actionmailbox --##
gem 'aws-actionmailbox-ses', '~> 0'

##-- gems for database --#
gem 'groupdate', '>= 6.8.0'
gem 'pg'
# Barra migration perigosa (trava longa, remoção sem ignored_columns) e põe lock_timeout em toda migration (#2024).
gem 'strong_migrations', '~> 2.8'
gem 'redis'
gem 'redis-namespace'
# super fast record imports in bulk
gem 'activerecord-import'

gem 'searchkick'
gem 'opensearch-ruby'
gem 'faraday_middleware-aws-sigv4'

##--- gems for server & infra configuration ---##
gem 'dotenv-rails', '>= 3.0.0'
gem 'foreman'
gem 'puma', '~> 7.2', '>= 7.2.1'
gem 'vite_rails'
# metrics on heroku
gem 'barnes'

##--- gems for authentication & authorization ---##
gem 'devise', '>= 4.9.4'
# 2.2.3 requires Devise 5; Chatwoot remains on Devise 4 for this upgrade stack.
gem 'devise-secure_password', '2.2.1'
gem 'devise_token_auth', '>= 1.2.3'
gem 'rails-i18n', '~> 8.0.2'
# two-factor authentication
gem 'devise-two-factor', '>= 5.0.0'
# oauth 2 provider
gem 'doorkeeper', '~> 5.9'
# model context protocol server
gem 'mcp', '~> 1.7'
# authorization
gem 'jwt', '~> 2.10', '>= 2.10.3'
gem 'pundit'

# super admin
gem 'administrate', '1.0.0'
gem 'administrate-field-active_storage', '1.0.6'

##--- gems for pubsub service ---##
# https://karolgalanciak.com/blog/2019/11/30/from-activerecord-callbacks-to-publish-slash-subscribe-pattern-and-event-driven-design/
gem 'wisper', '2.0.0'

##--- gems for channels ---##
gem 'facebook-messenger'
gem 'line-bot-api'
gem 'twilio-ruby'
# twitty will handle subscription of twitter account events
# gem 'twitty', git: 'https://github.com/chatwoot/twitty'
gem 'twitty', '~> 0.1.5'
# facebook client
gem 'koala'
# slack client
gem 'slack-ruby-client', '~> 2.7.0'
# for dialogflow integrations
gem 'google-cloud-dialogflow-v2', '>= 0.24.0'
gem 'grpc'
# Translate integrations
# 'google-cloud-translate' gem depends on faraday 2.0 version
# this dependency breaks the slack-ruby-client gem
gem 'google-cloud-translate-v3', '>= 0.7.0'

##-- apm and error monitoring ---#
# loaded only when environment variables are set.
# ref application.rb
gem 'datadog', '~> 2.0', require: false
gem 'elastic-apm', require: false
gem 'newrelic_rpm', require: false
gem 'newrelic-sidekiq-metrics', '>= 1.6.2', require: false
gem 'scout_apm', require: false
gem 'sentry-rails', '>= 5.19.0', require: false
gem 'sentry-ruby', require: false
gem 'sentry-sidekiq', '>= 5.19.0', require: false

##-- background job processing --##
gem 'sidekiq', '~> 7.3.10'
# We want cron jobs
gem 'sidekiq-cron', '>= 2.4.0'
# for sidekiq healthcheck
gem 'sidekiq_alive'
# publishes Sidekiq queue metrics to CloudWatch for autoscaling (opt-in via ENABLE_SIDEKIQ_CLOUDWATCH)
gem 'speedshop-cloudwatch', '~> 0.2.1', require: false

##-- Push notification service --##
gem 'fcm'
# APNs VoIP pushes that ring iPhones through CallKit
gem 'apnotic', '~> 1.8'
gem 'web-push', '>= 3.0.1'

##-- geocoding / parse location from ip --##
# http://www.rubygeocoder.com/
gem 'geocoder'
# to parse maxmind db
gem 'maxminddb'

# to create db triggers
gem 'hairtrigger', '1.3.1'

gem 'procore-sift'

# parse email
gem 'email_reply_trimmer'

gem 'html2text'

# to calculate working hours
gem 'working_hours'

# full text search for articles
gem 'pg_search'

# Subscriptions, Billing
gem 'stripe', '~> 18.0'

## - helper gems --##
## to populate db with sample data
gem 'faker'

# Include logrange conditionally in intializer using env variable
gem 'lograge', '~> 0.14.0', require: false

# worked with microsoft refresh token
gem 'omniauth-oauth2'

gem 'audited', '~> 5.8'

# need for google auth
gem 'omniauth', '>= 2.1.2'
gem 'omniauth-saml'
gem 'omniauth-google-oauth2', '>= 1.1.3'
gem 'omniauth-rails_csrf_protection', '~> 1.0', '>= 1.0.2'

## Gems for reponse bot
# adds cosine similarity to postgres using vector extension
gem 'neighbor'
gem 'pgvector'
# Convert Website HTML to Markdown
gem 'reverse_markdown'

gem 'iso-639'
gem 'ruby-openai'
gem 'ai-agents', '~> 0.14.0'

gem 'ruby_llm', '~> 2.1.1'

gem 'cld3', '~> 3.7'

# OpenTelemetry for LLM observability
gem 'opentelemetry-sdk'
gem 'opentelemetry-exporter-otlp'

gem 'shopify_api'

gem 'firecrawl-sdk', '~> 1.0', require: 'firecrawl'

##-- autonomia: extração de conhecimento (PDF/XLSX/DOCX) --##
# Ruby-puro ou com deps nativas já presentes (nokogiri já compilada na lock).
# roo puxa rubyzip+nokogiri; pdf-reader puxa Ascii85/afm/hashery/ttfunk (todos ruby-puro).
gem 'pdf-reader', '~> 2.12'
gem 'roo', '~> 2.10'
gem 'rubyzip', '~> 2.3', require: 'zip' # docx (Zip::File) + dep do roo
# OCR de PDF escaneado (sem camada de texto) e da foto da criação: os binários imagemagick (Processors::Rasterizacao) e
# tesseract (Processors::Ocr) são chamados direto, com limite e tempo máximo; vêm da imagem (docker/Dockerfile). Sem o
# binário, o OCR falha com segurança. mini_magick já não é chamado pelo OCR; segue no bundle pelo image_processing.
gem 'mini_magick', '~> 4.12'

##-- autonomia: identidade visual importada do site (#1076) e importar modelo de e-mail (#1099) --##
# Lê as folhas de estilo já baixadas pelo SafeFetch (cores, fontes) e leva as regras de <style> para dentro das tags
# antes de converter o HTML importado em MJML. Ruby-puro; usado sempre com import: false (nunca segue @import nem busca
# URL sozinho). MIT.
gem 'css_parser', '~> 3.2'

##-- autonomia: agente de IA nas ligações de voz (#3530) --##
# A ponte de voz (bin/ponte_de_voz) segura dois WebSockets por ligação (o áudio do motor WAHA e a OpenAI Realtime), com
# quadros de 60 ms, durante minutos, e dezenas de ligações num processo só: pede um laço de eventos com fibras. O
# websocket-driver do ActionCable só traduz o protocolo; o socket, o TLS, o aperto de mão e o laço de leitura ficariam
# por nossa conta. Quem carrega são a conexão e o servidor da ponte (Waha::Ligacoes::Ia::Conexao e ::Servidor), que
# ficam fora do eager_load (config/initializers/ponte_de_voz.rb): o web e o worker não carregam a async. MIT.
gem 'async-websocket', '~> 0.30', require: false

##-- autonomia: orçamento de contexto (#3714) --##
# Conta os tokens de um texto pelo tokenizador do modelo (o200k_base), sem rede (Autonomia::Agents::OrcamentoDeContexto):
# a instrução da voz no GPT-Live tem teto de 16.384 tokens. É o tiktoken-rs, em Rust, com o vocabulário embutido. A
# imagem instala tudo do código-fonte (force_ruby_platform): ela é compilada num estágio próprio do docker/Dockerfile. O
# vocabulário pesa ~50 MB por processo: só quem conta (a ponte de voz) a carrega, no primeiro uso. MIT.
gem 'tiktoken_ruby', '~> 0.0.18', require: false

### Gems required only in specific deployment environments ###
##############################################################

group :production do
  # we dont want request timing out in development while using byebug
  gem 'rack-timeout'
  # for heroku autoscaling
  gem 'judoscale-rails', require: false
  gem 'judoscale-sidekiq', require: false
end

group :development do
  gem 'annotaterb'
  gem 'bullet'
  gem 'letter_opener'
  gem 'scss_lint', require: false
  gem 'web-console', '>= 4.2.1'

  # When we want to squash migrations
  gem 'squasher'

  # profiling
  gem 'rack-mini-profiler', '>= 3.2.0', require: false
  gem 'stackprof'
  # Should install the associated chrome extension to view query logs
  gem 'meta_request', '>= 0.8.3'

  gem 'tidewave'
end

group :test do
  # fast cleaning of database
  gem 'database_cleaner'
  # mock http calls
  gem 'webmock'
  # test profiling
  gem 'test-prof'
  gem 'simplecov_json_formatter', require: false
end

group :development, :test do
  gem 'active_record_query_trace'
  ##--- gems for debugging and error reporting ---##
  # static analysis
  gem 'brakeman'
  gem 'bundle-audit', require: false
  gem 'byebug', platform: :mri
  gem 'climate_control'
  gem 'debug', '~> 1.8'
  gem 'factory_bot_rails', '>= 6.4.3'
  gem 'mock_redis'
  gem 'rspec_junit_formatter'
  gem 'rspec-rails', '>= 6.1.5'
  gem 'rubocop', require: false
  gem 'rubocop-performance', require: false
  gem 'rubocop-rails', require: false
  gem 'rubocop-rspec', require: false
  gem 'rubocop-factory_bot', require: false
  gem 'seed_dump'
  gem 'shoulda-matchers'
  gem 'simplecov', '>= 0.21', require: false
  gem 'skooma'
end
