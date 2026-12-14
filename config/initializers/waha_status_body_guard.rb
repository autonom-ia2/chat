# Webhook global de estado do motor WAHA (#3419): o corpo não vira params do Rails, para a sessão e o número não irem para o log.
# Ver lib/middleware/waha_status_body_guard.rb.
require Rails.root.join('lib/middleware/waha_status_body_guard').to_s

Rails.application.config.middleware.use Middleware::WahaStatusBodyGuard
