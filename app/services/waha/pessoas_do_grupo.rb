# As pessoas de um grupo da caixa WAHA comum, para marcar com @ (#3329).
#
# O motor diz quem está no grupo, sem o nome. O nome vem, nesta ordem: o do contato no painel, quando alguém o escreveu; o
# da agenda do celular; o que a pessoa pôs no perfil; o que o conector gravou na última mensagem dela no grupo (#3743: no
# grupo só com `@lid`, sem telefone, não há agenda, e era o único nome que a conversa mostrava). Waha::NomeAutomatico diz o
# que não é nome. Sem nome, vai o telefone; sem nome e sem telefone, a pessoa fica fora, porque só sobraria o código do
# WhatsApp.
#
# O nome guardado (painel ou agenda) pode ser velho ou errado (#3743). Quando o que a conversa mostra (o da mensagem) é
# outro, é ele que vale em `name`, na lista e na marcação que chega (Waha::MarcacaoRecebida), e o guardado vai em
# `salvo_como`. Não é outro quando cada palavra dele, sem acento nem maiúscula, já está no guardado ("Bia Souza" em
# "Bia Souza Loja"). Sem nome guardado, o da conversa também vence o do perfil. O nome que não virou `name` (o da
# mensagem, ou o do perfil) vai em `nome_no_grupo`, só para a busca da tela achar a pessoa. O do perfil nunca é `salvo_como`.
#
# `lista` é para escolher quem marcar, sem o número da própria caixa. `todas` tem também a caixa, com o nome dela no painel,
# para a mensagem em que alguém a marcou (Waha::MarcacaoRecebida). `guardadas` é o que já se sabe, sem perguntar ao motor.
#
# A agenda é lida inteira, uma vez, e não pessoa por pessoa. Se só ela falhar, a lista sai com o que o painel sabe. Sem os
# participantes não há lista: vira SemResposta, só com a classe e o status, porque a mensagem do Waha::Client::Error traz
# o endereço do pedido. Os dois prazos juntos ficam abaixo dos 8 s que a tela espera.
class Waha::PessoasDoGrupo
  class SemResposta < StandardError; end

  PRAZO_DO_GRUPO = 4
  PRAZO_DA_AGENDA = 3
  VALIDADE = 5.minutes
  SAIU = 'left'.freeze
  ATRIBUTOS_DO_CODIGO = [Waha::ContactChatId::LID, Waha::ContactChatId::JID].freeze
  # As mensagens recebidas mais recentes do grupo, para achar o nome de quem falou: só a 1ª linha de cada uma é lida, uma
  # conversa do grupo por vez, da mais nova para a mais velha, até juntar esse tanto. Quem só falou antes fica sem nome daqui.
  MENSAGENS_LIDAS = 2000

  def initialize(conversation)
    @conversation = conversation
    @account = conversation.account
    @channel = conversation.inbox.channel
    @sessao = @channel.additional_attributes.to_h['session'].to_s
    @grupo = conversation.contact.identifier
  end

  def lista
    @lista ||= todas.reject { |pessoa| pessoa[:da_caixa] }
  end

  def todas
    @todas ||= guardadas || montar
  end

  def guardadas
    Rails.cache.read(chave)
  end

  # Sem a agenda faltam nomes: a lista serve agora, mas não fica guardada aqui, e a tela a guarda por menos tempo.
  def completa?
    lista
    !@sem_agenda
  end

  private

  def montar
    pessoas = participantes.filter_map { |participante| pessoa(participante) }
    Rails.cache.write(chave, pessoas, expires_in: VALIDADE) if pessoas.any? && !@sem_agenda
    pessoas
  end

  # v2: com `salvo_como` (#3743).
  def chave
    "waha/todas_do_grupo/v2/#{@account.id}/#{@channel.id}/#{@grupo}"
  end

  def participantes
    @participantes ||= do_motor { |motor| motor.group_participants(session: @sessao, group_id: @grupo, timeout: PRAZO_DO_GRUPO) }
                       .select { |participante| entra?(participante) }
  end

  def entra?(participante)
    Waha::MarcacaoNoGrupo.codigo_de(participante['id']).present? && participante['role'] != SAIU
  end

  # A sessão WAHA tem o número da caixa no nome.
  def da_caixa?(participante)
    Waha::Conexoes::Numero.mesmo?({ 'id' => numero(participante) }, @sessao) == true
  end

  def numero(participante)
    Waha::NomeAutomatico.numero_do_codigo(participante['pn']) || Waha::NomeAutomatico.numero_do_codigo(participante['id'])
  end

  def pessoa(participante)
    return a_caixa(participante) if da_caixa?(participante)

    contato = contato_de(participante)
    telefone = telefone_de(participante, contato)
    nomes = nomes_de(participante, contato, telefone)
    { id: participante['id'], phone_number: telefone, **nomes } if nomes[:name] || telefone
  end

  def telefone_de(participante, contato)
    numero(participante)&.then { |digitos| "+#{digitos}" } || contato&.phone_number.presence
  end

  def nomes_de(participante, contato, telefone)
    ficha = contato || Contact.new(phone_number: telefone)
    guardado = nome_guardado(participante, contato, telefone, ficha)
    nome = guardado || nome_do_perfil(participante, telefone, ficha)
    escolher(nome, guardado, de_verdade(nome_nas_mensagens(participante), ficha))
  end

  # { name:, salvo_como:, nome_no_grupo: }, como diz o comentário do topo.
  def escolher(nome, guardado, na_conversa)
    return { name: nome } if na_conversa.nil? || na_conversa.casecmp?(nome.to_s)
    return { name: na_conversa, nome_no_grupo: nome } unless guardado
    return { name: na_conversa, salvo_como: guardado } unless contido?(na_conversa, guardado)

    { name: nome, nome_no_grupo: na_conversa }
  end

  def contido?(nome, guardado)
    palavras(nome).all? { |palavra| palavras(guardado).include?(palavra) }
  end

  # Como o semAcento da tela (sem os sinais que o NFD separa da letra, em minúsculas), e só com letras e números:
  # "Ana 🌸" e "Bia (loja)" têm as palavras de "Ana" e "Bia".
  def palavras(nome)
    nome.unicode_normalize(:nfd).delete("\u0300-\u036f").downcase.split.filter_map do |palavra|
      palavra.each_char.select { |letra| Waha::MarcacaoNoGrupo.letra_ou_numero?(letra) }.join.presence
    end
  end

  def a_caixa(participante)
    { id: participante['id'], name: @conversation.inbox.name, phone_number: "+#{numero(participante)}", da_caixa: true }
  end

  # O nome que alguém guardou: no painel ou na agenda do celular da caixa.
  def nome_guardado(participante, contato, telefone, ficha)
    primeiro_de_verdade([-> { contato&.name }, -> { da_agenda(participante, telefone)['name'] }], ficha)
  end

  # Sem nome guardado: o que a pessoa pôs no perfil do WhatsApp, ou o da mensagem dela no grupo.
  def nome_do_perfil(participante, telefone, ficha)
    primeiro_de_verdade([-> { da_agenda(participante, telefone)['pushname'] }, -> { nome_nas_mensagens(participante) }], ficha)
  end

  def primeiro_de_verdade(nomes, ficha)
    nomes.lazy.filter_map { |nome| de_verdade(nome.call, ficha) }.first
  end

  # O nome limpo, ou nil quando não é nome: vazio, só caracteres que não aparecem, o código ou o próprio telefone.
  def de_verdade(nome, ficha)
    nome = nome.to_s.squish
    nome if nome.delete(Waha::QuemFalouNoGrupo::INVISIVEIS).present? && !Waha::NomeAutomatico.automatico?(nome, ficha)
  end

  # O que a conversa mostra: o nome da mensagem mais recente da pessoa no grupo.
  def nome_nas_mensagens(participante)
    nomes_das_mensagens.values_at(*codigos_de(participante)).compact.min_by(&:first)&.last
  end

  # Pelo telefone e, quando o celular guardou a pessoa só pelo código, pelo `@lid`.
  def da_agenda(participante, telefone)
    [telefone.to_s.delete_prefix('+'), *codigos_de(participante)].lazy.filter_map { |chave| agenda[chave] }.first.to_h
  end

  # { chave do código => { 'name', 'pushname' } }: os dígitos do telefone, ou o `@lid` (#3743).
  def agenda
    @agenda ||= do_motor { |motor| motor.contacts(session: @sessao, timeout: PRAZO_DA_AGENDA) }
                .index_by { |contato| chave_do_codigo(contato['id']) }
  rescue SemResposta => e
    Rails.logger.warn("[waha] pessoas do grupo sem a agenda: #{e.message}")
    @sem_agenda = true
    @agenda = {}
  end

  def contato_de(participante)
    telefones = telefones_de(participante)
    codigos = [participante['id'], participante['pn']].compact
    contatos.values_at(*codigos, *telefones).compact.first
  end

  def codigos_de(participante)
    [participante['id'], participante['pn']].filter_map { |codigo| chave_do_codigo(codigo) }
  end

  # O mesmo código em formatos diferentes vira uma chave só: telefone (`@c.us`, `@s.whatsapp.net`, com ou sem `:aparelho`)
  # pelos dígitos; `@lid` sem o `:aparelho`, em minúsculas.
  def chave_do_codigo(codigo)
    return unless Waha::NomeAutomatico.codigo?(codigo)

    numero = Waha::NomeAutomatico.numero_do_codigo(codigo)
    return numero if numero

    usuario, _, servidor = codigo.to_s.strip.downcase.rpartition('@')
    "#{usuario.split(':').first}@#{servidor}"
  end

  # { código => [posição, nome] } de quem falou no grupo, pela 1ª linha que o conector grava na mensagem recebida
  # (Waha::QuemFalouNoGrupo). Vale o nome da mensagem mais recente (a menor posição), mesmo quando a pessoa falou ora
  # pelo `@lid`, ora pelo telefone: ela pode ter trocado o do perfil.
  def nomes_das_mensagens
    @nomes_das_mensagens ||= linhas_das_mensagens.each_with_index.with_object({}) do |(linha, posicao), por_codigo|
      quem = Waha::QuemFalouNoGrupo.quem_da_linha(linha.to_s.chomp)
      next if quem.nil? || Waha::QuemFalouNoGrupo.sem_nome?(quem)

      por_codigo[chave_do_codigo(quem[:codigo])] ||= [posicao, quem[:nome]]
    end
  end

  # Uma conversa por vez, da que teve atividade por último: com uma só, o índice (conversation_id, account_id,
  # message_type, created_at) dá a ordem e a leitura para no limite. Com todas num `IN`, o banco leria o grupo inteiro.
  def linhas_das_mensagens
    conversas = @account.conversations.where(inbox_id: @conversation.inbox_id, contact_id: @conversation.contact_id)
    conversas.order(last_activity_at: :desc, id: :desc).pluck(:id).each_with_object([]) do |conversa, linhas|
      break linhas if linhas.size >= MENSAGENS_LIDAS

      linhas.concat(linhas_da_conversa(conversa, MENSAGENS_LIDAS - linhas.size))
    end
  end

  def linhas_da_conversa(conversa, quantas)
    Message.where(conversation_id: conversa, account_id: @account.id, message_type: :incoming, private: false)
           .where('content LIKE ?', "#{Message.sanitize_sql_like(Waha::QuemFalouNoGrupo::INICIO)}%")
           .reorder(created_at: :desc, id: :desc).limit(quantas)
           .pluck(Arel.sql("split_part(content, E'\\n', 1)"))
  end

  def telefones_de(participante)
    digitos = numero(participante)
    digitos ? Crm::BookingV2::PhoneLookup.candidates("+#{digitos}") : []
  end

  # Os contatos do painel que são destas pessoas, por código e por telefone.
  def contatos
    @contatos ||= achados.each_with_object({}) do |contato, por_chave|
      [*contato.custom_attributes.to_h.values_at(*ATRIBUTOS_DO_CODIGO), contato.phone_number].compact_blank.each do |valor|
        por_chave[valor] ||= contato
      end
    end
  end

  def achados
    codigos = participantes.flat_map { |participante| [participante['id'], participante['pn']] }.compact.uniq
    telefones = participantes.flat_map { |participante| telefones_de(participante) }.uniq
    por_codigo = ATRIBUTOS_DO_CODIGO.map { |atributo| @account.contacts.where("lower(custom_attributes ->> '#{atributo}') IN (?)", codigos) }
    por_codigo.reduce(@account.contacts.where(phone_number: telefones), :or)
              .select(:id, :name, :phone_number, :custom_attributes).order(:id).to_a
  end

  def do_motor
    resposta = yield(ConversaCanal::ClienteDoMotor.para(@channel))
    raise SemResposta, "resposta #{resposta.class}" unless resposta.is_a?(Array)

    resposta.grep(Hash)
  rescue Waha::Client::Error => e
    raise SemResposta, "#{e.class} status=#{e.status.inspect}", cause: nil
  end
end
