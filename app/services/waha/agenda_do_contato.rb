# #1865 — antes de enviar pelo WhatsApp API (WAHA), o contato fica salvo na agenda do aparelho, como no WhatsApp Web, que
# só manda para quem a pessoa conhece. Atrás da flag `whatsapp_agenda_do_contato`.
#
# - Quem decide é o celular: antes de salvar, lê o nome que está na agenda (`name`; o `pushname` é o nome que a pessoa
#   pôs no WhatsApp dela e não conta). Vazio: salva. Igual ao do chat2you: nada a fazer. O nome que nós mesmos salvamos
#   antes (marca no Redis): atualiza. Qualquer outro foi o dono que salvou: não toca.
# - A agenda é guardada pelo número (`<número>@c.us`), nunca pelo `@lid`, mesmo quando o envio sai pelo `@lid`. Conferido
#   no motor em 19/10/2026: nas sessões 5511941010656 (361 contatos com nome) e hybrid-551142155355 (331), todos estão
#   em `@c.us`, e a leitura pelo `@lid` do mesmo contato volta com o nome vazio. Ler pelo `@lid` faria a agenda parecer
#   vazia e sobrescreveria o nome do dono.
# - #4260: nosso é só o nome que nós gravamos, com a marca NOSSO. O nome que já estava lá, mesmo igual ao do chat2you, é do
#   dono e nunca é regravado, nem quando o nome muda no painel. A marca antiga (ANTIGA) não separava os dois casos: na
#   dúvida, conta como do dono, e a dúvida fica guardada (`chave_do_autor`, sem prazo): o nome que nós mesmos podemos ter
#   gravado nunca passa por escolha da equipe, nem depois de outro envio nem quando a marca vence.
# - O Redis só evita repetir a leitura: guarda um resumo (HMAC) do nome decidido. Sem a marca (Redis perdido), um nome
#   diferente na agenda conta como do dono.
# - Para a segunda mensagem não passar na frente da primeira enquanto esta salva o contato, o ConversaCanal::EnvioEmOrdem
#   envolve este salvamento e o envio; `a_fazer?` diz se há trabalho.
# - Sem agenda: grupo, transmissão e canal. Sem nome, nome que é o próprio telefone ou qualquer nome automático
#   (Waha::NomeAutomatico, #3330: o código `@lid`, o "Contato do WhatsApp"): nada a salvar.
# - Nunca trava o envio: qualquer falha vira log (só a classe; a mensagem do erro traz URL e corpo), o envio segue e o
#   contato fica FALHA_TTL sem nova tentativa (motor lento não atrasa cada mensagem). Um 404 do motor também é falha,
#   nunca "agenda vazia": contato que o motor não conhece responde 200 com o nome vazio (visto em 19/10), e um 404 pode
#   ser sessão parada ou rota que não existe; tratar como vazio renomearia o contato do dono.
class Waha::AgendaDoContato
  FLAG = 'whatsapp_agenda_do_contato'.freeze
  TIMEOUT = 5
  CACHE_TTL = 180.days.to_i
  FALHA_TTL = 10.minutes.to_i
  PN_SUFFIX = '@c.us'.freeze
  SEM_AGENDA = %w[@g.us @broadcast @newsletter @lid].freeze
  NOSSO = 'g:'.freeze
  ANTIGA = 's:'.freeze
  DO_DONO = 'x:'.freeze

  def self.enabled?(account)
    account.present? && account.feature_enabled?(FLAG)
  end

  # O contato é salvo pelo número (`<número>@c.us`); sem telefone, o jid que o conector guardou.
  def self.chat_id_de(contact)
    digits = contact&.phone_number.to_s.delete('^0-9')
    return "#{digits}#{PN_SUFFIX}" if digits.present?

    Waha::ContactChatId.values(contact, :jid).first
  end

  def initialize(client:, session:, contact:, chat_id: self.class.chat_id_de(contact))
    @client = client
    @session = session
    @contact = contact
    @chat_id = chat_id.to_s
  end

  def garantir
    return unless a_fazer?

    decidir
  rescue StandardError => e
    registrar_falha(e)
  end

  # Há o que fazer: contato com agenda e nome, ainda não decidido para este nome e sem falha recente.
  def a_fazer?
    return false unless aplicavel?

    marca = ::Redis::Alfred.get(chave)
    [NOSSO, DO_DONO, ANTIGA].none? { |dono| marca == dono + resumo(nome) } && !falhou?
  end

  # Quem pôs este nome na agenda: `:nosso`, `:equipe` ou `:duvida` (marca antiga). A dúvida fica guardada já na leitura: a marca
  # antiga vence, e sem ela o nome passaria por escolha da equipe.
  def origem(na_agenda)
    marcas = [chave, chave_do_autor].map { |qual| ::Redis::Alfred.get(qual) }
    return :nosso if marcas.include?(NOSSO + resumo(na_agenda))

    return :equipe unless marcas.include?(ANTIGA + resumo(na_agenda))

    lembrar_autor(ANTIGA, na_agenda)
    :duvida
  end

  private

  def registrar_falha(error)
    Rails.logger.info("[waha][agenda] contato não salvo session=#{@session} contact=#{@contact&.id} #{error.class}")
    ::Redis::Alfred.setex(chave_da_falha, 1, FALHA_TTL)
  rescue StandardError => e
    Rails.logger.info("[waha][agenda] marca de falha não gravada session=#{@session} #{e.class}")
  end

  def decidir
    na_agenda = nome_na_agenda
    autor = origem(na_agenda) if na_agenda.present?
    # O dono pôs outro nome: o nosso saiu da agenda e, se um dia voltar, foi ele quem escreveu.
    ::Redis::Alfred.delete(chave_do_autor) if autor == :equipe
    return marcar(DO_DONO) unless autor.nil? || autor == :nosso

    # Se a resposta do motor não chegar, não há como saber se ele gravou: até lá, a autoria é dúvida.
    lembrar_autor(ANTIGA, nome) unless na_agenda == nome
    salvar unless na_agenda == nome
    lembrar_autor(NOSSO, nome)
    marcar(NOSSO)
  end

  def nome_na_agenda
    @client.contact(session: @session, chat_id: @chat_id, timeout: TIMEOUT).to_h['name'].to_s.squish
  end

  def salvar
    primeiro, resto = nome.split(' ', 2)
    @client.upsert_contact(session: @session, chat_id: @chat_id, first_name: primeiro, last_name: resto.to_s, timeout: TIMEOUT)
  end

  def aplicavel?
    @session.present? && @chat_id.present? && SEM_AGENDA.none? { |sufixo| @chat_id.end_with?(sufixo) } &&
      !Waha::NomeAutomatico.automatico?(nome, @contact) && !nome_e_telefone?
  end

  # Nome que é só o telefone (o contato criado sem nome): comparado pelos dígitos.
  def nome_e_telefone?
    digitos = nome.delete('^0-9')
    digitos.present? && digitos == @chat_id.delete('^0-9')
  end

  def nome
    @nome ||= @contact&.name.to_s.squish
  end

  # HMAC com a chave do app: a marca no Redis não guarda o nome nem um resumo que dê para adivinhar por dicionário.
  def resumo(texto)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, texto)[0, 32]
  end

  def marcar(dono)
    ::Redis::Alfred.setex(chave, dono + resumo(nome), CACHE_TTL)
  end

  def lembrar_autor(quem, na_agenda)
    ::Redis::Alfred.set(chave_do_autor, quem + resumo(na_agenda))
  end

  def falhou?
    ::Redis::Alfred.get(chave_da_falha).present?
  end

  # À parte da marca: a falha passa, e quem pôs o nome na agenda continua sabido (#4260).
  def chave_da_falha
    "#{chave}:falha"
  end

  # Quem pôs o nome que está na agenda, à parte da marca do nome já decidido, que troca a cada nome novo do painel.
  # Não vence: por isso o telefone entra só como resumo.
  def chave_do_autor
    "waha:agenda:autor:#{resumo("#{@session}:#{@chat_id}")}"
  end

  def chave
    "waha:agenda:#{@session}:#{@chat_id}"
  end
end
