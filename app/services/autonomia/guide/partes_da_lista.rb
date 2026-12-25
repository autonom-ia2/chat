# Uma página da plataforma que não cabe numa leitura, dividida em partes por item (#4082). Antes o que passava do tamanho era
# só anunciado ("só 18 couberam"), e não havia como pedir o resto. Nenhum item é cortado no meio, e a divisão é sempre a
# mesma para a mesma página.
class Autonomia::Guide::PartesDaLista
  # `teto`: o tamanho do JSON dos itens. `parte`: qual delas foi pedida, começando em 1.
  def initialize(itens, teto:, parte: 1)
    @itens = itens
    @teto = teto
    @parte = parte
  end

  def itens = partes[numero - 1].to_a

  # Onde a leitura está e como seguir. A pessoa não vê: quem lê pede a parte seguinte sozinho.
  def nota
    return " Esta é a parte #{numero} de #{partes.size}, a última." if numero >= partes.size

    " Esta é a parte #{numero} de #{partes.size}. O resto existe: antes de concluir sobre o todo, repita esta leitura com " \
      "`parte` #{numero + 1}."
  end

  private

  def numero = @parte.clamp(1, [partes.size, 1].max)

  def partes
    @partes ||= begin
      gasto = 0
      @itens.slice_before do |item|
        tamanho = JSON.generate(item).length + 1
        abre = gasto.positive? && gasto + tamanho >= @teto
        gasto = abre ? tamanho : gasto + tamanho
        abre
      end.to_a
    end
  end
end
