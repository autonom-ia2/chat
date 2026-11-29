# A RESPOSTA DE `cotar_seguro_auto` (#3273, T12; extraída da ferramenta na correção 1): grava o plano ANUAL e o PDF
# (`Gravacao`, fora de transação, R-P20), marca o PDF como cartão "antes da fala" (`EntregaDaCotacao`) e devolve o
# resumo ao modelo (`ResumoDaCotacaoAuto`). Não registra recusa (as recusas são da ferramenta, por código literal); o
# `Justos::Cliente::Erro` sobe para a ferramenta tratar.
#
# REPETIÇÃO (R-P23; T11 correções 2 e 3, requisitos do T11 aprovado, T12 correção 1). O contato que veio e faltava é
# guardado antes (`FichaDaCotacaoAuto.completar_contato!`). Plano gravado com chave e sem `incerto`: o PDF já saiu →
# o resumo guardado, sem gravar nem marcar; o PDF guardado ainda vale e não saiu (inclusive o que virou nota privada)
# → marca o cartão de novo, sem PUT; o PDF não existe mais (varrido, ou nunca baixado) → grava de novo com PDF. Sem
# plano gravado (o PUT falhou) ou com a gravação incerta (conflito): só a gravação, sem cotar de novo. Cotação que já
# tem proposta (ou o marcador do convert) nunca recebe outro PUT nem PDF novo: o efeito na Justos de regravar uma
# cotação convertida é desconhecido (contrato T13 do ledger). A guarda fica só antes das gravações; o cartão que ainda
# vale continua sendo remarcado.
class Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao

  def initialize(cliente:, pedido:, delivery:, conversa:)
    @cliente = cliente
    @pedido = pedido
    @delivery = delivery
    @conversa = conversa
  end

  # A cotação acabou de ser aberta: grava o plano inicial (`Cotacao.chave_inicial`) com PDF.
  def nova(cotacao)
    gravar_e_responder(cotacao, SeguroAuto::Cotacao.chave_inicial(cotacao, @pedido.manter_plano))
  end

  # O mesmo pedido de novo, com a cotação ainda na validade (R6).
  def repetida(cotacao)
    cotacao = SeguroAuto::FichaDaCotacaoAuto.completar_contato!(cotacao, @pedido)
    gravado = cotacao.gravado.to_h
    firme = firme?(gravado)
    return responder(cotacao, pdf_vai_junto: false, ja_enviado: true) if firme && Entrega.saiu?(cotacao)
    return remarcar(cotacao) if firme && cartao_vale?(cotacao)
    return responder(cotacao, pdf_vai_junto: false) if cotacao.proposta.present?

    firme ? gravar_e_responder(cotacao, gravado['chave']) : nova(cotacao)
  end

  private

  # Plano gravado com chave e sem `incerto` (o PUT voltou e nenhum outro entrou no meio).
  def firme?(gravado)
    gravado['chave'].present? && gravado['incerto'].blank?
  end

  def cartao_vale?(cotacao)
    Entrega.motivo_para_nao_postar(Entrega.cartao(cotacao), @conversa).nil?
  end

  def remarcar(cotacao)
    @delivery.trocar_cartao(Entrega.cartao(cotacao))
    responder(cotacao, pdf_vai_junto: true)
  end

  # Sempre a cópia gravada (`resultado[:cotacao]`); com o PDF, o cartão "antes da fala" dela.
  def gravar_e_responder(cotacao, chave_do_plano)
    resultado = SeguroAuto::Gravacao.gravar!(cliente: @cliente, cotacao: cotacao, chave_do_plano: chave_do_plano, com_pdf: true)
    gravada = resultado[:cotacao]
    @delivery.trocar_cartao(Entrega.cartao(gravada)) if resultado[:pdf]
    responder(gravada, pdf_vai_junto: resultado[:pdf])
  end

  def responder(cotacao, pdf_vai_junto:, ja_enviado: false)
    SeguroAuto::ResumoDaCotacaoAuto.json(cotacao, pdf_vai_junto: pdf_vai_junto, ja_enviado: ja_enviado,
                                                  aviso_renovacao: @pedido.sem_apolice?)
  end
end
