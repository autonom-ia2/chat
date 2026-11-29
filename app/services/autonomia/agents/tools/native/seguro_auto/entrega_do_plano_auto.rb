# UM PLANO DA COTAÇÃO DE AUTO AO CLIENTE, com o PDF dele (#3273, T13; extraída da `RespostaDaCotacaoAuto` do T12 para a
# cotação e a escolha do plano decidirem do mesmo jeito). Grava o plano ANUAL na Justos e baixa o PDF (`Gravacao`, fora
# de transação, R-P20) e marca o PDF como cartão "antes da fala" (`EntregaDaCotacao`). Não registra recusa e não monta o
# texto ao modelo; o `Justos::Cliente::Erro` sobe para a ferramenta tratar (`FalhasDoAuto`).
#
# O MESMO PLANO DE NOVO (R-P23; T11 correções 2 e 3, requisitos do T11 aprovado). Plano já gravado firme (a mesma chave,
# sem `incerto`): o PDF já chegou ao cliente → nada (nem PUT nem cartão, `ja_enviado`); o PDF guardado ainda vale e não
# saiu (inclusive o que virou nota privada) → marca o cartão de novo, sem PUT. O PDF que não existe mais (varrido, ou
# nunca baixado) ou outro plano → grava de novo com PDF. `gravar: false` (cotação com proposta ou com o marcador do
# convert, contrato T13 do ledger): nunca outro PUT nem PDF novo, mas o cartão que ainda vale é remarcado. A proposta
# deste carro vista sob a trava, antes do PUT, sobe como `ReservaDaGravacao::Impedida` (T14 correção 2): quem chama decide.
class Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDoPlanoAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao

  # `cotacao`: sempre a cópia que vale depois da entrega (a gravada, quando houve PUT); `pdf_vai_junto`: o cartão do PDF
  # está marcado neste turno; `ja_enviado`: o PDF deste plano já tinha chegado ao cliente.
  Resultado = Struct.new(:cotacao, :pdf_vai_junto, :ja_enviado, keyword_init: true)

  # Plano gravado com chave e sem `incerto` (o PUT voltou e nenhum outro entrou no meio).
  def self.firme?(gravado)
    gravado['chave'].present? && gravado['incerto'].blank?
  end

  def initialize(cliente:, delivery:, conversa:)
    @cliente = cliente
    @delivery = delivery
    @conversa = conversa
  end

  # -> `Resultado`. `chave` tem de existir na cotação (quem chama confere antes).
  def entregar(cotacao, chave, gravar: true)
    if mesmo_plano_firme?(cotacao, chave)
      return Resultado.new(cotacao: cotacao, pdf_vai_junto: false, ja_enviado: true) if Entrega.saiu?(cotacao)
      return remarcar(cotacao) if cartao_vale?(cotacao)
    end
    return Resultado.new(cotacao: cotacao, pdf_vai_junto: false, ja_enviado: false) unless gravar

    gravar!(cotacao, chave)
  end

  private

  def mesmo_plano_firme?(cotacao, chave)
    gravado = cotacao.gravado.to_h
    self.class.firme?(gravado) && gravado['chave'] == chave
  end

  def cartao_vale?(cotacao)
    Entrega.motivo_para_nao_postar(Entrega.cartao(cotacao), @conversa).nil?
  end

  def remarcar(cotacao)
    @delivery.trocar_cartao(Entrega.cartao(cotacao))
    Resultado.new(cotacao: cotacao, pdf_vai_junto: true, ja_enviado: false)
  end

  # Sempre a cópia gravada (`resultado[:cotacao]`); com o PDF, o cartão "antes da fala" dela.
  def gravar!(cotacao, chave)
    resultado = SeguroAuto::Gravacao.gravar!(cliente: @cliente, cotacao: cotacao, chave_do_plano: chave, com_pdf: true)
    gravada = resultado[:cotacao]
    @delivery.trocar_cartao(Entrega.cartao(gravada)) if resultado[:pdf]
    Resultado.new(cotacao: gravada, pdf_vai_junto: resultado[:pdf], ja_enviado: false)
  end
end
