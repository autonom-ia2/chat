# A PROPOSTA JÁ FEITA PARA ESTE CARRO, no Seguro Auto Justos (#3273, T13; contratos T13 e T14 do ledger: T16 correções 1
# e 2, T10 correção 3). A Justos não cancela proposta pela API, e um PUT com outro plano numa cotação já convertida tem
# efeito desconhecido nela: depois da proposta, a escolha de outro plano (T13) e a correção de dado da proposta (T14) não
# vão à Justos; a equipe confere no portal.
#
# Conta a própria cotação com `proposta` preenchida (a gerada ou o marcador do convert, `estado: 'enviando'`) e outra
# cotação DESTE agente na conversa com proposta e o mesmo carro: a mesma placa ou o mesmo chassi de `dados_pessoais`.
# Outro carro é cotação nova e segue (7.16). Limite: a cotação achada pela placa e a achada pelo chassi do mesmo carro
# não se reconhecem (`dados_pessoais` guarda só o identificador pelo qual a Justos achou o carro, T12 correção 1).
#
# `dados_pessoais` é cifrado: a comparação é em Ruby, sobre as cotações com proposta da conversa (poucas). Nada aqui vai
# a log nem ao modelo.
module Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  NOTAS = Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::NOTAS
  IDENTIFICADORES = %w[placa chassi].freeze

  module_function

  # -> a cotação com a proposta deste carro (a própria, ou a mais antiga das outras), ou nil.
  def da(cotacao)
    return cotacao if cotacao.proposta.present?

    carro = identificadores(cotacao)
    return if carro.empty?

    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: cotacao.conversation_id, autonomia_agent_id: cotacao.autonomia_agent_id)
                                    .where.not(id: cotacao.id).where.not(proposta: nil).order(:id)
                                    .find { |outra| outra.proposta.present? && identificadores(outra).intersect?(carro) }
  end

  # -> [['placa', 'ABC1D23']] ou [['chassi', '...']]: só os que a cotação guardou.
  def identificadores(cotacao)
    dados = cotacao.dados_pessoais.to_h
    IDENTIFICADORES.filter_map { |campo| [campo, dados[campo]] if dados[campo].present? }
  end

  # A nota "o cliente pediu para mudar depois da proposta", uma por conversa e cotação com proposta (`NotaNaHora` não
  # levanta).
  def avisar_equipe(conversation:, com_proposta:)
    Autonomia::Insurance::NotaNaHora.postar(conversation, I18n.t("#{NOTAS}.proposta_ja_gerada"),
                                            chave: "justos:proposta_ja_gerada:#{conversation.id}:#{com_proposta.id}")
  end
end
