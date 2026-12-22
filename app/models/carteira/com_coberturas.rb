# As coberturas lidas do PDF do seguro (#4030; Carteira::Coberturas). São o que está escrito na apólice da pessoa: nem no log
# nem no JSON do model.
#
# O PDF só é lido quando é deste seguro (Carteira::Coberturas::Ler), e quem diz isso são o número, as datas e o dono. Mudou um
# deles, a leitura de antes não vale: o seguro que tinha a data errada recebe a leitura que faltou, e o que foi corrigido para
# outra apólice não fica com as coberturas da primeira.
module Carteira::ComCoberturas
  extend ActiveSupport::Concern

  QUEM_E = %w[numero inicio_vigencia fim_vigencia dono_documento].freeze

  included do
    self.filter_attributes += [:coberturas]

    before_update :esquecer_coberturas, if: -> { coberturas_do_pdf && changed.intersect?(QUEM_E) }
  end

  def serializable_hash(options = nil)
    opcoes = options.to_h
    super(opcoes.merge(except: Array(opcoes[:except]) + [:coberturas]))
  end

  private

  def esquecer_coberturas
    assign_attributes(coberturas: nil, coberturas_do_pdf: nil, coberturas_pedidas_em: nil, coberturas_falhas: nil)
  end
end
