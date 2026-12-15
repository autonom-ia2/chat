# Quem está ouvindo a ligação agora (#3890). O motor WAHA diz a lista no `call.status` (`listeners`, pelo webhook e o
# Waha::Ligacoes::Status); a porta oficial não manda webhook, e quem a repassa é a ponte da agente de IA, que recebe o
# mesmo status no socket principal. A lista fica no `meta` da ligação, com o nome de cada pessoa, para o cartão de quem
# atende dizer "Marina está ouvindo" e a página Ligações mostrar quem ouve, sem uma consulta por linha.
#
# Quem sai da lista (ou a ligação que acaba) ganha a linha `listen_end` no histórico de auditoria, com quanto ouviu; a
# linha `listen` é escrita no pedido de escuta (Waha::Ligacoes::Escuta).
module Waha::Ligacoes::Ouvintes
  CHAVE = 'ouvintes'.freeze
  # O id que o painel dá a quem ouve, no token (`l`) e na lista do motor: "u" + o id da pessoa.
  PREFIXO = 'u'.freeze
  SAIU = 'listen_end'.freeze
  # A vez do último aviso aplicado (`listenersSeq` do motor, que cresce a cada mudança da lista): os avisos chegam por
  # jobs paralelos, e o mais velho que chega depois não pode trazer de volta quem já saiu.
  VEZ = 'ouvintes_vez'.freeze

  module_function

  def id_de(user)
    "#{PREFIXO}#{user.id}"
  end

  # [{ 'id' => 'u12', 'user_id' => 12, 'nome' => 'Marina', 'desde' => <unix s> }]
  def de(call)
    Array(call.meta.to_h[CHAVE]).grep(Hash)
  end

  # O que a tela recebe: quem ouve, sem o id do motor.
  def dados(call)
    de(call).map { |ouvinte| { user_id: ouvinte['user_id'], nome: ouvinte['nome'] } }
  end

  # A lista que o motor diz agora (ids "u<id>"), na `vez` dele. Com a ligação encerrada, ninguém ouve mais. Grava só a
  # mudança, avisa quem vê a conversa e escreve no histórico quem saiu.
  # Só o fim sem ninguém ouvindo dispensa a trava: quem encerra acabou de ler a ligação dentro dela. Fora isso, a lista
  # em memória pode estar velha (outro aviso gravou um ouvinte depois da leitura), e quem decide é a leitura travada.
  def registrar!(call, lista, vez: nil)
    return if call.terminal? && de(call).empty?

    saiu = call.with_lock { trocar!(call, Array(lista).map(&:to_s).uniq, vez&.to_i) }
    return if saiu.nil?

    saiu.each { |ouvinte| auditar_saida(call, ouvinte) }
    call.broadcast_voice_call_event('ouvintes', ouvintes: dados(call))
  end

  # Grava a lista nova; devolve quem saiu, ou nil se nada mudou (ou se o aviso é mais velho que o já aplicado). A vez
  # fica gravada mesmo sem mudança na lista: é ela que segura o aviso velho que ainda vai chegar.
  def trocar!(call, ids, vez = nil)
    return if velho?(call, vez)

    antes = de(call)
    agora = call.terminal? ? [] : atual(call, antes, ids)
    mudou = agora.pluck('id') != antes.pluck('id')
    gravar!(call, agora, vez) if mudou || vez
    antes.reject { |ouvinte| agora.pluck('id').include?(ouvinte['id']) } if mudou
  end

  def velho?(call, vez)
    meta = call.meta.to_h
    vez.present? && meta.key?(VEZ) && vez <= meta[VEZ].to_i
  end

  def gravar!(call, agora, vez)
    meta = call.meta.to_h.merge(CHAVE => agora)
    meta[VEZ] = vez if vez
    call.update!(meta: meta)
  end

  # A lista de quem ouve num status do socket de áudio (`{"type":"status","call":{"listeners":[...],"listenersSeq":n}}`):
  # [lista, vez], ou nil sem ela.
  def do_status(mensagem)
    chamada = mensagem['call']
    return unless mensagem['type'] == 'status' && chamada.is_a?(Hash) && chamada.key?('listeners')

    [Array(chamada['listeners']).map(&:to_s), chamada['listenersSeq']]
  end

  # A ligação acabou: quem ainda ouvia sai (o motor fecha os sockets, e o último status pode não trazer a lista). Num
  # job: quem encerra está dentro da transação da trava (Waha::Ligacoes::Fim), e um erro aqui voltaria o fim inteiro.
  # Sem ninguém ouvindo, nem o job.
  def acabou!(call)
    return if de(call).empty?

    Waha::Ligacoes::OuvintesDoFimJob.perform_later(call.id)
  end

  # Quem já estava fica como estava (com o `desde`); quem chegou entra com o nome da pessoa. Id que não é de uma pessoa
  # da conta fica de fora.
  def atual(call, antes, ids)
    ficam = antes.select { |ouvinte| ids.include?(ouvinte['id']) }
    novos = ids - ficam.pluck('id')
    ficam + entradas(call, novos)
  end

  # Na ordem em que o motor diz: sem ela, o banco devolve os nomes em qualquer ordem.
  def entradas(call, ids)
    user_ids = ids.filter_map { |id| id.delete_prefix(PREFIXO).to_i if id.start_with?(PREFIXO) }
    agora = Time.zone.now.to_i
    pessoas = call.account.users.where(id: user_ids).index_by(&:id)
    pessoas.values_at(*user_ids.uniq).compact.map do |user|
      { 'id' => id_de(user), 'user_id' => user.id, 'nome' => user.available_name, 'desde' => agora }
    end
  end

  # Sem levantar: o histórico que não gravou não pode derrubar o aviso do motor.
  def auditar_saida(call, ouvinte)
    Enterprise::AuditLog.create(auditable: call, action: SAIU, user: User.find_by(id: ouvinte['user_id']),
                                associated: call.account,
                                audited_changes: { 'conversation_id' => call.conversation_id,
                                                   'display_id' => call.conversation&.display_id,
                                                   'inbox_id' => call.inbox_id,
                                                   'duracao' => [Time.zone.now.to_i - ouvinte['desde'].to_i, 0].max })
  end
end
