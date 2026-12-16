require 'administrate/base_dashboard'

class PlatformBannerDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    id: Field::Number,
    # Fork (#3148): fora da nuvem só o anúncio de novidade aparece no painel; a faixa do topo continua só da nuvem.
    # #3719 PR 4: o "Destaque no menu" vale nas duas.
    banner_type: Field::Select.with_options(
      collection: lambda {
        ChatwootApp.chatwoot_cloud? ? %w[info warning error feature_announcement destaque_no_menu] : %w[feature_announcement destaque_no_menu]
      }
    ),
    title: Field::String,
    banner_message: Field::Text.with_options(truncate: 200),
    video_url: Field::String,
    # Só no "Destaque no menu": o agente da oferta e o texto do botão. `{dias}` no texto vira os dias grátis da página
    # Preços dos agentes.
    agente: Field::Select.with_options(
      collection: [nil, ['Agente de Cotação', Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO], ['Prospecção', Autonomia::PlanoDeAgente::PROSPECCAO]]
    ),
    botao: Field::String,
    active: Field::Boolean,
    created_at: Field::DateTime,
    updated_at: Field::DateTime
  }.freeze

  COLLECTION_ATTRIBUTES = %i[id banner_type title banner_message active created_at].freeze
  SHOW_PAGE_ATTRIBUTES = %i[id banner_type agente title banner_message botao video_url active created_at updated_at].freeze
  FORM_ATTRIBUTES = %i[banner_type agente title banner_message botao video_url active].freeze

  COLLECTION_FILTERS = {
    info: ->(resources) { resources.where(banner_type: :info) },
    warning: ->(resources) { resources.where(banner_type: :warning) },
    error: ->(resources) { resources.where(banner_type: :error) },
    feature_announcement: ->(resources) { resources.where(banner_type: :feature_announcement) },
    destaque_no_menu: ->(resources) { resources.where(banner_type: :destaque_no_menu) }
  }.freeze

  def display_resource(platform_banner)
    "Banner ##{platform_banner.id} (#{platform_banner.banner_type})"
  end
end
