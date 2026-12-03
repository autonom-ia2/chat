# Regra única do nome automático de um contato de caixa WAHA (#3330): o nome que ninguém escreveu. Sem nome na agenda nem
# no perfil, o conector manda o código interno da conversa como nome ("5511987654321@c.us", "1234@lid").
#
# É automático, sempre por comparação exata, nunca pelo sentido do texto: vazio; o código interno inteiro; o telefone do
# próprio contato, cru ou formatado; e o texto que o chat2you põe quando não há telefone. Qualquer outro nome foi escrito
# por uma pessoa e não é trocado.
#
# Quem usa: a criação do contato (Waha::NomeNaCriacao), a busca do nome (Waha::NomeDoContato), o conserto dos contatos
# antigos (Waha::NomesAntigos) e a agenda do aparelho (Waha::AgendaDoContato), que não salva nome automático no celular.
module Waha::NomeAutomatico
  DE_TELEFONE = %w[c.us s.whatsapp.net].freeze
  SERVIDORES = [*DE_TELEFONE, 'lid'].freeze
  SEM_TELEFONE = 'waha.contato_sem_nome'.freeze
  BRASIL = '55'.freeze

  Escolha = Struct.new(:nome, :origem)

  module_function

  def automatico?(nome, contato)
    texto = nome.to_s.squish
    texto.empty? || codigo?(texto) || textos_sem_telefone.include?(texto) || telefone_do_contato?(texto, contato)
  end

  # O código interno do WhatsApp: só dígitos (com o `:<aparelho>` que o WhatsApp às vezes põe) antes de um servidor
  # conhecido. Grupo (`@g.us`) fica fora: o nome dele é outro assunto.
  def codigo?(texto)
    usuario, _, servidor = texto.to_s.strip.rpartition('@')
    SERVIDORES.include?(servidor) && usuario.present? && usuario.delete('0-9:').empty?
  end

  # Na ordem: o nome da agenda do celular, o nome do perfil, o telefone formatado e, sem telefone, um texto neutro.
  def escolher(contato, agenda: nil, perfil: nil)
    { agenda: agenda, perfil: perfil }.each do |origem, nome|
      texto = nome.to_s.squish.first(ApplicationRecord::MAX_STRING_COLUMN_LENGTH)
      return Escolha.new(texto, origem) unless automatico?(texto, contato)
    end

    numero = numeros(contato).first
    numero ? Escolha.new(telefone(numero), :telefone) : Escolha.new(texto_sem_telefone(contato.account.locale), :sem_telefone)
  end

  # Só os dígitos do número que está num código de telefone; nil para `@lid`, que é um identificador, não um número.
  def numero_do_codigo(texto)
    return unless codigo?(texto)

    usuario, _, servidor = texto.to_s.strip.rpartition('@')
    usuario.split(':').first.presence if DE_TELEFONE.include?(servidor)
  end

  # "+55 11 98765-4321", o formato internacional que a caixa oficial já usa e que as telas reconhecem como telefone. O
  # celular do Brasil que o WhatsApp guarda sem o nono dígito não é válido para a biblioteca: formatado aqui.
  def telefone(digitos)
    lido = TelephoneNumber.parse("+#{digitos}")
    return lido.international_number if lido.valid?
    return "+#{digitos}" unless digitos.start_with?(BRASIL) && digitos.size == 12

    "+#{BRASIL} #{digitos[2, 2]} #{digitos[4, 4]}-#{digitos[8, 4]}"
  end

  # Todo telefone gravado por nós começa com "+" ou dígito: nome comum nem chega a formatar número.
  def telefone_do_contato?(texto, contato)
    return false unless texto.start_with?('+', *'0'..'9')

    numeros(contato).any? { |digitos| [digitos, "+#{digitos}", telefone(digitos)].include?(texto) }
  end

  # Os números que são do próprio contato: o telefone gravado e os códigos de telefone que o conector guardou.
  def numeros(contato)
    codigos = Waha::ContactChatId.values(contato, :jid, :chat_id).map { |codigo| numero_do_codigo(codigo) }
    [contato.phone_number.to_s.delete('^0-9'), *codigos].compact_blank.uniq
  end

  def texto_sem_telefone(idioma)
    I18n.t(SEM_TELEFONE, locale: idioma.presence || I18n.default_locale, default: I18n.t(SEM_TELEFONE, locale: :en))
  end

  # A conta pode ter mudado de idioma depois: vale o texto de qualquer um.
  def textos_sem_telefone
    @textos_sem_telefone ||= I18n.available_locales.map { |idioma| texto_sem_telefone(idioma) }.uniq
  end
end
