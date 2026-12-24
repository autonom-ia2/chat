# O celular que leu o QR Code é o da caixa? (#3326) Quem compara é o sistema, nunca a pessoa. O WhatsApp guarda parte dos
# celulares do Brasil sem o nono dígito, então o mesmo número pode vir com ou sem ele.
#
# Desde a #3407 a caixa também pode ser de um fixo ou de outro país. O nono dígito só sai antes de 6 a 9, onde o celular antigo começa
# (fixo começa com 2 a 5), como em WhatsappHybrid::SameNumberInboxes.canonical: senão o celular 55 11 9 3555-1234 passaria pelo fixo
# 55 11 3555-1234, que é outro número, nos dois sentidos. E o WhatsApp guarda o celular do México
# com 1 depois do 52, e o da Argentina com 9 depois do 54, que quem cadastra costuma não digitar.
module Waha::Conexoes::Numero
  BRASIL = '55'.freeze
  CELULAR_COM_NOVE = 13
  POSICAO_DO_NOVE = 4
  # Código do país => o dígito que o WhatsApp põe logo depois dele no celular. Os dois códigos têm dois dígitos, e o número nacional, dez.
  DIGITO_DO_WHATSAPP = { '52' => '1', '54' => '9' }.freeze
  COM_DIGITO_DO_WHATSAPP = 13
  CELULAR_ANTIGO = 12
  INICIO_DE_CELULAR = %w[6 7 8 9].freeze

  module_function

  # `dono`: o `me` da sessão no motor ({ 'id' => '5511999990000@c.us' }). nil quando não dá para comparar: o motor ainda não
  # disse o número, ou a sessão não tem número no nome.
  def mesmo?(dono, sessao)
    conectado = do_celular(dono)
    return if conectado.empty? || sessao.blank? || digitos(sessao) != sessao

    return true if [sessao, sem_o_nove(sessao)].include?(conectado)
    return sem_o_nove(conectado) == sessao if celular_antigo?(sessao)

    sem_digito_do_whatsapp(conectado) == sem_digito_do_whatsapp(sessao)
  end

  # Os dígitos do número conectado no motor; vazio quando ele ainda não disse.
  def do_celular(dono)
    digitos(dono.to_h['id'].to_s.split('@').first.to_s.split(':').first)
  end

  def celular_antigo?(numero)
    numero.start_with?(BRASIL) && numero.length == CELULAR_ANTIGO && INICIO_DE_CELULAR.include?(numero[POSICAO_DO_NOVE])
  end

  def sem_digito_do_whatsapp(numero)
    pais = numero[0, 2]
    return numero unless numero.length == COM_DIGITO_DO_WHATSAPP && DIGITO_DO_WHATSAPP[pais] == numero[2]

    pais + numero[3..]
  end

  # O mesmo WhatsApp, escrito com ou sem o nono dígito, com ou sem o +: dois telefones completos são o mesmo quando isto é igual.
  def comparavel(telefone)
    sem_o_nove(sem_digito_do_whatsapp(digitos(telefone)))
  end

  def digitos(texto)
    texto.to_s.delete('^0-9')
  end

  def sem_o_nove(numero)
    return numero unless numero.start_with?(BRASIL) && numero.length == CELULAR_COM_NOVE && numero[POSICAO_DO_NOVE] == '9' &&
                         INICIO_DE_CELULAR.include?(numero[POSICAO_DO_NOVE + 1])

    numero[0...POSICAO_DO_NOVE] + numero[(POSICAO_DO_NOVE + 1)..]
  end
end
