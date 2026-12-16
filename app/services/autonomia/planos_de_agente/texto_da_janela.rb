# #3719 / #3896: o texto da janela de aceitar ou parar a cobrança (`Cobranca`). Cada item com o seu ícone, as datas e o
# preço no formato da língua. Só formata: o que a janela diz, e quando, quem decide é a `Cobranca`.
#
#   Texto = Autonomia::PlanosDeAgente::TextoDaJanela
#   Texto.item('parar.depois', nome: 'Bia')   # => { 'titulo' => ..., 'texto' => ..., 'icone' => 'pausa' }
#   Texto.data(Date.new(2026, 12, 31))        # => '31/12/2026'
#   Texto.preco(plano)                        # => 'R$ 197,00' (o plano, ou o preço que ele vai gravar)
#   Texto.t('parar.titulo', proprio: 'prospeccao')  # => o texto da Prospecção (#3912), ou o de todos se ela não tem
module Autonomia::PlanosDeAgente::TextoDaJanela
  ESCOPO = 'autonomia.planos_de_agente'.freeze
  # O marcador de cada item, por nome curto; a tela troca o nome pelo ícone (`JanelaDaCobranca.vue`).
  ICONES = { 'aceitar.preco' => 'preco', 'aceitar.quando' => 'quando', 'aceitar.parar' => 'parar', 'parar.ate' => 'ate',
             'parar.depois' => 'pausa', 'parar.voltar' => 'voltar' }.freeze

  module_function

  # `proprio`: a chave do plano que tem texto seu (`prospeccao`, sem agente: fala das buscas, não de quem atende). O
  # texto que ela não troca é o de todos.
  def t(chave, proprio: nil, **valores)
    return I18n.t("#{ESCOPO}.#{chave}", **valores) if proprio.nil?

    I18n.t("#{ESCOPO}.#{proprio}.#{chave}", default: :"#{ESCOPO}.#{chave}", **valores)
  end

  def item(chave, proprio: nil, **valores)
    { 'titulo' => t("#{chave}.titulo", proprio: proprio, **valores), 'texto' => t("#{chave}.texto", proprio: proprio, **valores),
      'icone' => icone_do(chave) }
  end

  def icone_do(chave)
    ICONES.find { |prefixo, _| chave.start_with?(prefixo) }&.last
  end

  def data(dia)
    dia.strftime(t('formato_data'))
  end

  # `plano`: o que responde `preco_mensal_centavos` e `moeda`.
  def preco(plano)
    portugues = I18n.locale.to_s.start_with?('pt')
    ActiveSupport::NumberHelper.number_to_currency(
      BigDecimal(plano.preco_mensal_centavos) / 100, unit: plano.moeda == 'BRL' ? 'R$' : plano.moeda, precision: 2,
                                                     separator: portugues ? ',' : '.', delimiter: portugues ? '.' : ',',
                                                     format: portugues ? "%u\u00A0%n" : '%u%n'
    )
  end
end
