# == Schema Information
#
# Table name: platform_banners
#
#  id             :bigint           not null, primary key
#  active         :boolean          default(TRUE), not null
#  agente         :string
#  banner_message :text             not null
#  banner_type    :integer          default("info"), not null
#  botao          :string
#  title          :string
#  video_url      :string
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#
class PlatformBanner < ApplicationRecord
  # The dashboard plays the embed template's src in an iframe; script-based embeds have none.
  VIDEO_URL_REGEX = /\A#{Regexp.union(PortalArticleMarkdownRenderer.embed_regexes.except('github_gist', 'wistia').values)}/

  # #3719 PR 4 (decisão 8): `destaque_no_menu` é o cartão no fim do menu para a conta que ainda não tem o agente
  # (`agente`). Fica fora da faixa da nuvem e dos anúncios de novidade (DashboardController).
  enum :banner_type, { info: 0, warning: 1, error: 2, feature_announcement: 3, destaque_no_menu: 4 }
  # Os agentes que têm oferta pelo menu (a Prospecção desde o #3912 PR 4). `{dias}` no texto vira os dias grátis da
  # página Preços dos agentes.
  AGENTES_DO_DESTAQUE = [Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO, Autonomia::PlanoDeAgente::PROSPECCAO].freeze

  validates :banner_message, presence: true
  with_options if: :destaque_no_menu? do
    validates :title, presence: true, length: { maximum: 40 }
    validates :banner_message, length: { maximum: 120 }
    validates :botao, presence: true, length: { maximum: 24 }
    validates :agente, inclusion: { in: AGENTES_DO_DESTAQUE }
  end
  validates :title, presence: true, if: :feature_announcement?
  validates :video_url, format: { with: VIDEO_URL_REGEX }, if: :feature_announcement?

  scope :active, -> { where(active: true) }
  # A faixa do topo da nuvem: nem os anúncios de novidade nem o "Destaque no menu" (#3719 PR 4), que têm lugar próprio.
  scope :da_faixa, -> { where.not(banner_type: %i[feature_announcement destaque_no_menu]) }

  # #3719 PR 4 (decisão 8): o cartão "Destaque no menu" vai ao painel de todos (DashboardController, MENU_HIGHLIGHTS);
  # quem vê, a tela decide pela conta (quem administra, conta com a oferta).
  # -> os "Destaque no menu" ativos para o painel, com os dias grátis da página Preços dos agentes (o `{dias}` do texto).
  def self.destaques_no_menu
    active.destaque_no_menu.order(created_at: :desc).map do |destaque|
      destaque.as_json(only: %i[id title banner_message botao agente updated_at])
              .merge('dias' => Autonomia::PrecosDosAgentes.de(destaque.agente).dias_gratis)
    end
  end
end
