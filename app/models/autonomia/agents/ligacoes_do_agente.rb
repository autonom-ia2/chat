# LIGAÇÕES DO AGENTE (#3530): `config['calls']`, a gaveta "Ligações" da página do agente.
#
#   { 'inbound' => true|false,                       # "Atender ligações"
#     'answer' => { 'business_hours' => 'never'|'now'|'after_rings',
#                   'outside' => 'never'|'now',
#                   'rings' => 2..8 },               # toques de 5 s antes de atender (after_rings)
#     'outbound' => true|false,                      # "Fazer ligações" (a tela só mostra com a ligação de saída, #3524)
#     'escreve_depois' => true|false,                # depois da ligação, mandar no WhatsApp o combinado e, se ela cair,
#                                                    # chamar o cliente para seguir por escrito (#3606 C1; o dono liga)
#     'greeting' => texto }                          # o que o agente fala ao atender, até MAX_SAUDACAO
#
# A regra de ligação é separada do horário de resposta das mensagens (`response_window`, contrato v1.1). "No horário"
# é o horário da equipe da caixa (`Operate::HorarioDaCaixa`). Como o `DadosDoAtendimento`, a regra mora no model e só
# confere quando `calls` muda: salvar outra coisa nunca trava por ela. Chave que não é desta lista sai.
module Autonomia::Agents::LigacoesDoAgente
  extend ActiveSupport::Concern

  CHAVE = 'calls'.freeze
  NO_HORARIO = %w[never now after_rings].freeze
  FORA = %w[never now].freeze
  TOQUES = (2..8)
  MAX_SAUDACAO = 300
  # O que vem marcado da primeira vez ("Ativar ligações"): atende se ninguém da equipe atender em 4 toques e, fora do
  # horário, na hora. A saudação padrão é montada pela tela (com o nome do agente e da caixa).
  PADRAO = {
    'inbound' => true,
    'answer' => { 'business_hours' => 'after_rings', 'outside' => 'now', 'rings' => 4 },
    'outbound' => false,
    'escreve_depois' => false,
    'greeting' => ''
  }.freeze

  included do
    before_validation :normalizar_ligacoes, if: :ligacoes_mudaram?
    validate :ligacoes_validas, if: :ligacoes_mudaram?
  end

  # A regra gravada, sempre completa (o padrão no que falta). nil quando o agente nunca ativou ligações.
  def ligacoes
    bruto = config.to_h[CHAVE]
    return unless bruto.is_a?(Hash)

    PADRAO.merge(bruto.slice(*PADRAO.keys)).merge('answer' => PADRAO['answer'].merge(bruto['answer'].is_a?(Hash) ? bruto['answer'] : {}))
  end

  private

  def ligacoes_brutas
    config.to_h.stringify_keys[CHAVE]
  end

  def ligacoes_mudaram?
    ligacoes_brutas != config_in_database.to_h[CHAVE]
  end

  def normalizar_ligacoes
    bruto = ligacoes_brutas
    return unless bruto.is_a?(Hash)

    dados = bruto.deep_stringify_keys
    resposta = dados['answer'].is_a?(Hash) ? dados['answer'].slice(*PADRAO['answer'].keys) : dados['answer']
    limpo = dados.slice(*PADRAO.keys).merge('answer' => resposta).compact
    limpo['greeting'] = limpo['greeting'].squish if limpo['greeting'].is_a?(String)
    self.config = config.to_h.stringify_keys.merge(CHAVE => limpo)
  end

  def ligacoes_validas
    bruto = ligacoes_brutas
    return if bruto.nil?
    return erro_das_ligacoes unless bruto.is_a?(Hash) && forma_valida?(bruto)

    return unless bruto['greeting'].to_s.length > MAX_SAUDACAO

    errors.add(:base, I18n.t('autonomia.agents.ligacoes.saudacao_longa', maximo: MAX_SAUDACAO))
  end

  def forma_valida?(bruto)
    booleanos?(bruto) && resposta_valida?(bruto['answer']) && (bruto['greeting'].nil? || bruto['greeting'].is_a?(String))
  end

  def booleanos?(bruto)
    bruto.values_at('inbound', 'outbound', 'escreve_depois').all? { |valor| valor.nil? || [true, false].include?(valor) }
  end

  def resposta_valida?(resposta)
    return true if resposta.nil?
    return false unless resposta.is_a?(Hash)

    NO_HORARIO.include?(resposta.fetch('business_hours', 'after_rings')) && FORA.include?(resposta.fetch('outside', 'now')) &&
      toques_validos?(resposta.fetch('rings', 4))
  end

  def toques_validos?(toques)
    toques.is_a?(Integer) && TOQUES.cover?(toques)
  end

  def erro_das_ligacoes
    errors.add(:base, I18n.t('autonomia.agents.ligacoes.invalido'))
  end
end
