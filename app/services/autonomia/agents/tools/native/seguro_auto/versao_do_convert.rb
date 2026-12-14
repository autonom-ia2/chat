# A VERSÃO FIPE QUE NÃO CONFERE NO CONVERT do Seguro Auto Justos (#3273, T14 correção 3). O 404 `vehicle_not_found` do
# convert diz que o carro da cotação (código FIPE e ano) não confere com a placa. A causa mais provável é o cliente ter
# escolhido a versão errada na lista (`versao_fipe`), e isso se resolve cotando de novo com outra versão: uma vez.
#
# QUANDO VALE TROCAR A VERSÃO, sem estado frágil, só pelas cotações guardadas: a placa tinha mais de uma versão FIPE com
# preço (`veiculo['versoes']`, guardado na cotação pelo `VeiculoDoAuto`; cotação antiga sem ele não troca) e nenhuma
# cotação deste agente na conversa, do mesmo carro (`PropostaNoMesmoCarro`), já levou esse 404 (`veiculo['versao_nao_conferiu']`,
# marcado aqui na primeira vez). A segunda vez, nesta cotação ou na nova, segue `proposta_recusada` (a equipe confere).
# `veiculo` não leva dado pessoal; a marca também não.
module Autonomia::Agents::Tools::Native::SeguroAuto::VersaoDoConvert
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Carro = Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  MARCA = 'versao_nao_conferiu'.freeze

  module_function

  # -> true quando o erro do convert é o "veículo não confere" (certo de que não saiu) e a troca de versão ainda vale;
  # nesse caso a cotação fica marcada (a próxima vez neste carro não troca). Fora de transação, sem rede.
  def trocavel!(erro, cotacao)
    return false unless erro.erro_da_seguradora == SeguroAuto::FalhasDoConvert::VEICULO_NAO_CONFERE &&
                        SeguroAuto::FalhasDoAuto.proposta_nao_saiu?(erro)

    lida = Autonomia::Agents::CotacaoDeAuto.find(cotacao.id)
    return false if lida.veiculo.to_h['versoes'].to_i < 2 || ja_nao_conferiu?(lida)

    lida.update!(veiculo: lida.veiculo.to_h.merge(MARCA => true))
    true
  end

  # Esta cotação ou outra deste agente na conversa, do mesmo carro, já levou o "veículo não confere".
  def ja_nao_conferiu?(cotacao)
    carro = Carro.identificadores(cotacao)
    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: cotacao.conversation_id, autonomia_agent_id: cotacao.autonomia_agent_id)
                                    .find_each.any? do |outra|
      outra.veiculo.to_h[MARCA] == true && (outra.id == cotacao.id || Carro.mesmo_carro?(Carro.identificadores(outra), carro))
    end
  end
end
