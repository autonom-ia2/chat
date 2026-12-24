# O PDF guardado é da mesma pessoa e do mesmo carro, com outro número ou outras datas (#4184; `mesmo_carro` em Carteira::Coberturas): o
# agente responde por ele. Quando a vigência que está nele já acabou, ou ainda não começou, o cliente fica sabendo.
module Carteira::SegurosParaOAgente::LidaDiferente
  ACABOU = 'as respostas vêm da apólice guardada, que terminou em %s: diga isso a ele junto com a resposta'.freeze
  VAI_COMECAR = 'as respostas vêm da apólice nova, que começa a valer em %s: diga isso a ele junto com a resposta'.freeze

  module_function

  def do_seguro(apolice, hoje)
    aviso = Carteira::Coberturas.de(apolice).to_h['diferente'].to_h
    return unless aviso['mesmo_carro']

    comeca, termina = aviso.values_at('inicio_vigencia', 'fim_vigencia')
    return format(ACABOU, termina) if termina && termina < hoje.iso8601

    format(VAI_COMECAR, comeca) if comeca && comeca > hoje.iso8601
  end
end
