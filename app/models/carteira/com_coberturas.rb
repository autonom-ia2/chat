# As coberturas lidas do PDF do seguro (#4030; Carteira::Coberturas). São o que está escrito na apólice da pessoa: nem no log
# nem no JSON do model.
#
# O PDF só é lido quando é deste seguro (Carteira::Coberturas::Ler), e quem diz isso são o número, as datas e o dono. Mudou um
# deles, a leitura de antes não vale: o seguro que tinha a data errada recebe a leitura que faltou, e o que foi corrigido para
# outra apólice não fica com as coberturas da primeira. Quem muda um deles e grava `coberturas` junto já sabe o que vale
# (Carteira::Pdf::Conferencia).
module Carteira::ComCoberturas
  extend ActiveSupport::Concern

  QUEM_E = %w[numero inicio_vigencia fim_vigencia dono_documento].freeze

  included do
    self.filter_attributes += [:coberturas]

    before_update :esquecer_coberturas, if: -> { coberturas_do_pdf && changed.intersect?(quem_diz_que_e) && changed.exclude?('coberturas') }
  end

  def serializable_hash(options = nil)
    opcoes = options.to_h
    super(opcoes.merge(except: Array(opcoes[:except]) + [:coberturas]))
  end

  # O PDF que a corretora conferiu (#4066) é deste seguro, seja quem for o dono.
  def quem_diz_que_e
    coberturas.to_h.key?('conferido') ? QUEM_E - ['dono_documento'] : QUEM_E
  end

  private

  # O que a pessoa disse do arquivo (`e_apolice`; #4222) continua valendo: só a leitura se refaz.
  def esquecer_coberturas
    dito = coberturas.to_h[Carteira::Coberturas::EApolice::CHAVE]
    return assign_attributes(Carteira::Coberturas::EApolice.colunas(coberturas_do_pdf, dito)) if dito

    assign_attributes(coberturas: nil, coberturas_do_pdf: nil, coberturas_pedidas_em: nil, coberturas_falhas: nil)
  end
end
