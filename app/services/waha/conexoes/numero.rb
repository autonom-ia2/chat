# O celular que leu o QR Code é o da caixa? (#3326) Quem compara é o sistema, nunca a pessoa. O WhatsApp guarda parte dos
# celulares do Brasil sem o nono dígito, então o mesmo número pode vir com ou sem ele.
module Waha::Conexoes::Numero
  BRASIL = '55'.freeze
  CELULAR_COM_NOVE = 13
  POSICAO_DO_NOVE = 4

  module_function

  # `dono`: o `me` da sessão no motor ({ 'id' => '5511999990000@c.us' }). nil quando não dá para comparar: o motor ainda não
  # disse o número, ou a sessão não tem número no nome.
  def mesmo?(dono, sessao)
    conectado = digitos(dono.to_h['id'].to_s.split('@').first.to_s.split(':').first)
    return if conectado.empty? || sessao.blank? || digitos(sessao) != sessao

    sem_o_nove(conectado) == sem_o_nove(digitos(sessao))
  end

  def digitos(texto)
    texto.to_s.delete('^0-9')
  end

  def sem_o_nove(numero)
    return numero unless numero.start_with?(BRASIL) && numero.length == CELULAR_COM_NOVE && numero[POSICAO_DO_NOVE] == '9'

    numero[0...POSICAO_DO_NOVE] + numero[(POSICAO_DO_NOVE + 1)..]
  end
end
