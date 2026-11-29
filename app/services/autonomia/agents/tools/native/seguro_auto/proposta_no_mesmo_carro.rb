# A PROPOSTA JÁ FEITA PARA ESTE CARRO, no Seguro Auto Justos (#3273, T13; contratos T13 e T14 do ledger: T16 correções 1
# e 2, T10 correção 3). A Justos não cancela proposta pela API, e um PUT com outro plano numa cotação já convertida tem
# efeito desconhecido nela: depois da proposta, a escolha de outro plano (T13) e a correção de dado da proposta (T14) não
# vão à Justos; a equipe confere no portal.
#
# Conta a própria cotação com `proposta` preenchida (a gerada ou o marcador do convert, `estado: 'enviando'`) e outra
# cotação DESTE agente na conversa com proposta e o mesmo carro: a mesma placa OU o mesmo chassi de `dados_pessoais`,
# contando o que o cliente deu (`placa` ou `chassi`, T12 correção 1) e o que a consulta da Justos devolveu
# (`placa_da_justos` e `chassi_da_justos`, T13 correção 1). Assim o carro achado pela placa numa cotação e pelo chassi
# em outra é o mesmo; a cotação antiga, sem os da Justos, compara só o que o cliente deu. Outro carro é cotação nova e
# segue (7.16).
#
# `dados_pessoais` é cifrado: a comparação é em Ruby, sobre as cotações com proposta da conversa (poucas). Nada aqui vai
# a log nem ao modelo.
module Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  NOTAS = Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::NOTAS
  Ficha = Autonomia::Agents::Tools::Native::SeguroAuto::FichaDaCotacaoAuto
  CAMPOS = { 'placa' => ['placa', Ficha::PLACA_DA_JUSTOS], 'chassi' => ['chassi', Ficha::CHASSI_DA_JUSTOS] }.freeze

  module_function

  # -> a cotação com a proposta deste carro (a própria, ou a mais antiga das outras), ou nil.
  def da(cotacao)
    return cotacao if cotacao.proposta.present?

    carro = identificadores(cotacao)
    return if carro.values.all?(&:empty?)

    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: cotacao.conversation_id, autonomia_agent_id: cotacao.autonomia_agent_id)
                                    .where.not(id: cotacao.id).where.not(proposta: nil).order(:id)
                                    .find { |outra| outra.proposta.present? && mesmo_carro?(identificadores(outra), carro) }
  end

  # -> { 'placa' => [...], 'chassi' => [...] }: as placas e os chassis que a cotação guardou, sem repetir.
  def identificadores(cotacao)
    dados = cotacao.dados_pessoais.to_h
    CAMPOS.transform_values { |chaves| dados.values_at(*chaves).compact_blank.uniq }
  end

  # A mesma placa OU o mesmo chassi.
  def mesmo_carro?(primeiro, segundo)
    CAMPOS.keys.any? { |campo| primeiro[campo].intersect?(segundo[campo]) }
  end

  # A nota "o cliente pediu mudança depois da proposta" (outro plano no `escolher`, outro dado na proposta: o texto serve
  # aos dois, T13 correção 1), uma por conversa e cotação com proposta (`NotaNaHora` não levanta).
  def avisar_equipe(conversation:, com_proposta:)
    Autonomia::Insurance::NotaNaHora.postar(conversation, I18n.t("#{NOTAS}.proposta_ja_gerada"),
                                            chave: "justos:proposta_ja_gerada:#{conversation.id}:#{com_proposta.id}")
  end
end
