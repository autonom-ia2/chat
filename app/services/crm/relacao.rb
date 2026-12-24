# Este contato é (#2084/#2085): interessado (o padrão), parceiro do mercado, não é negócio ou pessoa próxima (#4009). Uma
# regra só, atrás da flag `contato_relacao` da conta; desligada, todo contato é do funil, como antes.
#
#   Crm::Relacao.ligada?(account)            -> a flag está ligada?
#   Crm::Relacao.proxima_ligada?(account)    -> a conta tem "Pessoa próxima" (flag `agente_sabe_quem_fala`)?
#   Crm::Relacao.que_vale(contact)           -> a relação do contato hoje: com a flag de pessoa próxima desligada, quem
#                                               foi marcado como próximo volta a "interessado", sem perder a marca
#   Crm::Relacao.fora_do_funil?(contact)     -> não vira card sozinho (quem cria card automático pergunta aqui). Com
#                                               `conversation:`, vale também, com ou sem a flag, para quem é da equipe e recebeu
#                                               um aviso nosso nas últimas 24 h (#4010, Crm::AvisoNoWhatsapp::Marca)
#   Crm::Relacao.cards_do_funil(account)     -> os cards que contam nos Números (sem os de parceiro e não é negócio)
#   Crm::Relacao.condicao_sql(account)       -> a mesma regra em SQL, para consulta escrita à mão (nil com a flag
#                                               desligada); vai somada ao escopo de quem vê, nunca no lugar dele
#
# Card criado à mão por uma pessoa continua valendo: a trava é só dos caminhos automáticos. A pessoa próxima (#4009) não
# vira card sozinha, mas o card que alguém criar para ela conta nos Números: a venda ao amigo é venda.
module Crm::Relacao
  module_function

  FLAG = 'contato_relacao'.freeze
  # "Pessoa próxima" e a conduta do agente com quem é próximo ou já é cliente (#4009).
  FLAG_PROXIMA = 'agente_sabe_quem_fala'.freeze
  PROXIMA = 'proxima'.freeze
  FORA_DOS_NUMEROS = %w[parceiro nao_e_negocio].freeze

  # NOT EXISTS, e não NOT IN: card sem contato continua contando. A busca vai pela chave do contato; a conta no
  # filtro não deixa contato de outra conta tirar card desta.
  CONDICAO_SQL = <<~SQL.squish.freeze
    NOT EXISTS (
      SELECT 1 FROM contacts fora
      WHERE fora.account_id = crm_cards.account_id AND fora.id = crm_cards.contact_id AND fora.relacao IN (%<fora>s)
    )
  SQL

  def ligada?(account)
    account.present? && account.feature_enabled?(FLAG)
  end

  def proxima_ligada?(account)
    ligada?(account) && account.feature_enabled?(FLAG_PROXIMA)
  end

  # Com a flag desligada, ninguém é marcado como próximo, nem pela API.
  def aceita?(account, relacao)
    relacao.to_s != PROXIMA || proxima_ligada?(account)
  end

  def que_vale(contact)
    aceita?(contact.account, contact.relacao) ? contact.relacao : 'interessado'
  end

  def fora_do_funil?(contact, conversation: nil)
    return false if contact.blank?

    (que_vale(contact) != 'interessado' && ligada?(contact.account)) || Crm::AvisoNoWhatsapp::Marca.de(conversation).present?
  end

  def cards_do_funil(account)
    condicao = condicao_sql(account)
    condicao ? account.crm_cards.where(condicao) : account.crm_cards
  end

  def condicao_sql(account)
    return unless ligada?(account)

    format(CONDICAO_SQL, fora: Contact.defined_enums.fetch('relacao').values_at(*FORA_DOS_NUMEROS).join(', '))
  end
end
