# A RESPOSTA DE `cotar_seguro_auto` (#3273, T12; extraída da ferramenta na correção 1): o plano inicial ao cliente, com o
# PDF (`EntregaDoPlanoAuto`, a mesma peça da escolha do plano, T13), e o resumo ao modelo (`ResumoDaCotacaoAuto`). Não
# registra recusa (as recusas são da ferramenta, por código literal); o `Justos::Cliente::Erro` sobe para a ferramenta
# tratar.
#
# REPETIÇÃO (R-P23; T11 correções 2 e 3, requisitos do T11 aprovado, T12 correção 1). O contato que veio e faltava é
# guardado antes (`FichaDaCotacaoAuto.completar_contato!`). Plano gravado firme: é ele que se entrega de novo (o PDF já
# saiu → nada; o PDF guardado vale → remarca; o PDF não existe mais → grava com PDF). Sem plano gravado (o PUT falhou)
# ou com a gravação incerta (conflito): o plano inicial, só a gravação, sem cotar de novo. Cotação que já tem proposta
# (ou o marcador do convert) nunca recebe outro PUT nem PDF novo: o efeito na Justos de regravar uma cotação convertida
# é desconhecido (contrato T13 do ledger); o cartão que ainda vale continua sendo remarcado. A proposta deste carro numa
# OUTRA cotação, ou a reservada no meio, impede o PUT sob a trava (T14 correção 2): o mesmo caminho, sem PUT nem PDF novo.
class Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  def initialize(cliente:, pedido:, delivery:, conversa:)
    @pedido = pedido
    @plano = SeguroAuto::EntregaDoPlanoAuto.new(cliente: cliente, delivery: delivery, conversa: conversa)
  end

  # A cotação acabou de ser aberta: grava o plano inicial (`Cotacao.chave_inicial`) com PDF.
  def nova(cotacao)
    responder(entregue(cotacao, chave_inicial(cotacao)))
  end

  # O mesmo pedido de novo, com a cotação ainda na validade (R6).
  def repetida(cotacao)
    cotacao = SeguroAuto::FichaDaCotacaoAuto.completar_contato!(cotacao, @pedido)
    gravado = cotacao.gravado.to_h
    chave = SeguroAuto::EntregaDoPlanoAuto.firme?(gravado) ? gravado['chave'] : chave_inicial(cotacao)
    responder(entregue(cotacao, chave, gravar: cotacao.proposta.blank?))
  end

  private

  # A proposta deste carro (nesta cotação ou noutra) que impede o PUT sob a trava (`ReservaDaGravacao`, T14 correção 2):
  # a cotação vai como a que já tem proposta, sem PUT nem PDF novo (o cartão que ainda vale é remarcado).
  def entregue(cotacao, chave, gravar: true)
    @plano.entregar(cotacao, chave, gravar: gravar)
  rescue SeguroAuto::ReservaDaGravacao::Impedida
    @plano.entregar(cotacao, chave, gravar: false)
  end

  def chave_inicial(cotacao)
    SeguroAuto::Cotacao.chave_inicial(cotacao, @pedido.manter_plano)
  end

  def responder(entrega)
    SeguroAuto::ResumoDaCotacaoAuto.json(entrega.cotacao, pdf_vai_junto: entrega.pdf_vai_junto, ja_enviado: entrega.ja_enviado,
                                                          aviso_renovacao: @pedido.sem_apolice?)
  end
end
