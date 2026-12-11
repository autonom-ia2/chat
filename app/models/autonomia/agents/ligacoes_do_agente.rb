# LIGAÇÕES DO AGENTE (#3530): `config['calls']`, a gaveta "Ligações" da página do agente.
#
#   { 'inbound' => true|false,                       # "Atender ligações"
#     'answer' => { 'business_hours' => 'never'|'now'|'after_rings',
#                   'outside' => 'never'|'now',
#                   'rings' => 2..8 },               # toques de 5 s antes de atender (after_rings)
#     'outbound' => true|false,                      # "Fazer ligações" (a tela só mostra com a ligação de saída, #3524)
#     'escreve_depois' => true|false,                # depois da ligação, mandar no WhatsApp o combinado e, se ela cair,
#                                                    # chamar o cliente para seguir por escrito (#3606 C1; o dono liga)
#     'greeting' => texto,                           # o que o agente fala ao atender, até MAX_SAUDACAO
#     'sotaque' => { 'modo' => 'padrao'|'escolher'|'ddd',   # o sotaque da voz, só no GPT-Live (#3662, Voz::Sotaque)
#                    'escolhido' => chave } }               # o sotaque do modo `escolher` (Voz::Sotaque::ESCOLHIVEIS)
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
    'greeting' => '',
    'sotaque' => { 'modo' => 'padrao' }
  }.freeze

  included do
    before_validation :normalizar_ligacoes, if: :ligacoes_mudaram?
    validate :ligacoes_validas, if: :ligacoes_mudaram?
  end

  # A regra gravada, sempre completa (o padrão no que falta). nil quando o agente nunca ativou ligações.
  def ligacoes
    bruto = config.to_h[CHAVE]
    return unless bruto.is_a?(Hash)

    PADRAO.merge(bruto.slice(*PADRAO.keys)).merge('answer' => com_o_padrao(bruto, 'answer'), 'sotaque' => com_o_padrao(bruto, 'sotaque'))
  end

  # A voz atende por este agente: "Atender ligações" ligado, o tipo com ligação e a instrução inteira na ligação
  # (Waha::Ligacoes::Ia::Decisao#quem_atende).
  def atende_ligacao?
    ligacoes&.dig('inbound') == true && ligacao_permitida? && voz_pronta?
  end

  # #3642: a Lia (`insurance_quote`) fica sem ligação por enquanto (decisão do Rodrigo, 11/12/2026): sem a gaveta
  # (Autonomia::Agents::LigacoesNaTela) e sem a voz (Waha::Ligacoes::Ia::Decisao), mesmo com um `calls` antigo gravado.
  def ligacao_permitida?
    agent_type != 'insurance_quote'
  end

  # #3642: a voz só atende com a instrução inteira. O contratado sem a instrução de voz dele passa do teto da ligação e
  # atenderia com ela cortada: a gaveta aparece, mas a ponte não o chama até a instrução caber (Voz::Instrucao.cabe?).
  # Com a instrução de voz no catálogo (`MODELOS[...][:voz]`), cabe, e ele atende sozinho, só no GPT-Live: a instrução
  # de voz fala em delegar ao backend, que a Realtime não tem. Na conta sem o Live, a ligação toca só para a equipe.
  def voz_pronta?
    return true unless contratado?
    return false unless Autonomia::Agents::Voz::Instrucao.cabe?(self)

    !Autonomia::Agents::Voz::Instrucao.voz?(self) || account.feature_enabled?(Autonomia::Agents::LigacoesNaTela::FLAG_DO_LIVE)
  end

  private

  def com_o_padrao(bruto, parte)
    PADRAO[parte].merge(bruto[parte].is_a?(Hash) ? bruto[parte] : {})
  end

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
    limpo = dados.slice(*PADRAO.keys).merge('answer' => so_o_conhecido(dados['answer'], PADRAO['answer'].keys),
                                            'sotaque' => so_o_conhecido(dados['sotaque'], %w[modo escolhido])).compact
    limpo['greeting'] = limpo['greeting'].squish if limpo['greeting'].is_a?(String)
    self.config = config.to_h.stringify_keys.merge(CHAVE => limpo)
  end

  # A parte que é hash fica só com as chaves dela; a que não é segue como veio, para a validação recusar.
  def so_o_conhecido(parte, chaves)
    parte.is_a?(Hash) ? parte.slice(*chaves) : parte
  end

  def ligacoes_validas
    bruto = ligacoes_brutas
    return if bruto.nil?
    return erro_das_ligacoes unless bruto.is_a?(Hash) && forma_valida?(bruto)

    return unless bruto['greeting'].to_s.length > MAX_SAUDACAO

    errors.add(:base, I18n.t('autonomia.agents.ligacoes.saudacao_longa', maximo: MAX_SAUDACAO))
  end

  def forma_valida?(bruto)
    booleanos?(bruto) && resposta_valida?(bruto['answer']) && sotaque_valido?(bruto['sotaque']) &&
      (bruto['greeting'].nil? || bruto['greeting'].is_a?(String))
  end

  # No modo `escolher` o sotaque escolhido é obrigatório; nos outros, pode ficar guardado o da última escolha.
  def sotaque_valido?(sotaque)
    return true if sotaque.nil?
    return false unless sotaque.is_a?(Hash)

    modo = sotaque.fetch('modo', 'padrao')
    return false unless Autonomia::Agents::Voz::Sotaque::MODOS.include?(modo)

    escolhido = sotaque['escolhido']
    escolhido.nil? ? modo != 'escolher' : Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS.include?(escolhido)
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
