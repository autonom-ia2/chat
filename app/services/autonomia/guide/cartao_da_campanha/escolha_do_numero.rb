# De qual número a campanha sai, quando só a pessoa sabe (#4085): com poucos, cada número é um botão e um toque resolve; com
# muitos, o Guia mostra a lista. Sem nenhum que sirva, o botão leva ao que resolve: conectar um, ver quem libera
# o acesso ou ver como pedir para ligar as campanhas.
class Autonomia::Guide::CartaoDaCampanha::EscolhaDoNumero
  CABEM = 3

  # `caixas`: as que servem para a campanha (`CaixaDoPedido#servem`); `motivo`: por que nenhuma serve.
  def initialize(caixas, motivo = :conectar)
    @caixas = caixas
    @motivo = motivo
  end

  def conserto
    return botao(@motivo) if @caixas.empty?
    return botao(:caixa) if @caixas.size > CABEM || nomes.uniq.size < nomes.size

    botao(:caixa).merge(falta: texto('caixa.qual'), opcoes: nomes.map { |nome| { rotulo: nome, pedido: texto('caixa.este', numero: nome) } })
  end

  private

  def botao(qual) = { falta: texto("#{qual}.falta"), rotulo: texto("#{qual}.rotulo"), pedido: texto("#{qual}.pedido") }

  # Dois com o mesmo nome se distinguem pelo final do número.
  def nomes
    @nomes ||= @caixas.map do |caixa|
      final = caixa.channel.try(:phone_number).to_s.last(4)
      repetido = @caixas.count { |outra| outra.name == caixa.name } > 1
      repetido && final.present? ? texto('caixa.com_final', nome: caixa.name, final: final) : caixa.name
    end
  end

  def texto(chave, **valores) = I18n.t("autonomia.guide.campanha.conserto.#{chave}", **valores)
end
