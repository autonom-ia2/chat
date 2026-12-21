# O QUE O MODELO SUPÔS NO PEDIDO (#3984): o cliente não soube dizer, e a instrução (4.4) manda supor e cotar. Cada suposto fica na
# cotação com o valor usado e, antes de emitir, vira pergunta (`SupostosNaEmissao`). Fora do `PedidoDeGarantia` só pelo tamanho.
module Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosDoPedido
  # Nunca o CNPJ, quem pede nem o número. O valor, só nas de processo: o advogado disse um valor e ninguém sabe se já tem os 30%.
  SUPOSICOES = %w[inicio fim data_do_documento cobertura_trabalhista recurso tipo_de_contrato acao].freeze
  SUPOSICOES_DO_RECURSO = [*SUPOSICOES, 'valor_da_garantia'].freeze

  # -> { campo => o valor usado }.
  def supostos
    (pedidos_como_supostos & suposicoes & da_modalidade).index_with { |campo| valor_suposto(campo) }
  end

  # O valor usado, já lido como o servidor lê: o fim é o de antes dos dias a mais, e continua suposto quando o cliente muda só os dias.
  def valor_suposto(campo)
    (campo == 'fim' ? data('fim') : garantia[campo]).to_s
  end

  private

  def pedidos_como_supostos
    Array(@params['supostos']).map { |campo| campo.to_s.strip }.compact_blank.uniq
  end

  def suposicoes
    modalidade == 'recursal' || judicial? ? SUPOSICOES_DO_RECURSO : SUPOSICOES
  end

  # O modelo disse que supôs o que nunca se supõe: o dado é chute, e o cliente precisa dizê-lo.
  def supostos_proibidos
    pedidos_como_supostos - suposicoes
  end
end
