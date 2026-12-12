# O atendente liga para o cliente pelo painel (#3509), na caixa WAHA da conversa. Contrato com o motor ("place" em callsFeatures) na
# Issue #3509: POST /c2y/calls com o chatId da conversa e um `ref` de idempotência; o motor responde já tocando.
#
# - O destino é o chatId que a conversa usa para mensagem (Waha::ContactChatId), só se for um endereço 1:1 do WhatsApp
#   (`@c.us` ou `@lid`; o `@s.whatsapp.net` vai como `@c.us`). O contato criado no painel não tem chatId (o vínculo da
#   caixa é um UUID), e o que teve o telefone trocado o perdeu (Waha::TelefoneNovo): o destino é o telefone dele, em
#   `<dígitos>@c.us`. Ninguém digita número nem escolhe caixa. Grupo não liga (só 1:1), nem pelo telefone.
# - O endereço montado do telefone é só um palpite (#3564): o número brasileiro antigo pode estar no WhatsApp sem o nono
#   dígito, e o palpite não toca em ninguém. Antes de ligar por ele, o painel pergunta ao motor da caixa qual é o
#   endereço real (check-exists, o mesmo do aviso do agendamento, Crm::BookingV2::Notices::WahaChat), liga para o que o
#   WhatsApp devolveu e o guarda no contato (Waha::ContactChatId), como a WAHA faz a cada mensagem recebida: a próxima
#   ligação e as mensagens já saem por ele. Quem cancelou no cartão durante a consulta não liga (desistir!).
#   Sem WhatsApp: não liga (sem_whatsapp). Caixa desconectada (o motor responde
#   422): caixa_desconectada. Motor com erro na hora: tenta mais uma vez sozinho; sem resposta no prazo, não ligou.
# - Uma ligação por atendente, como no atender: com outra em curso, recusa e diz qual (o painel mostra a linha "já em
#   ligação" com "Abrir a ligação"). Duas abas do mesmo atendente não passam juntas (Waha::Ligacoes::Trava).
# - O limite opcional da caixa (Waha::Ligacoes::Limite) é conferido aqui, com a vez reservada enquanto o motor chama;
#   o motor não tem limite.
# - Erro do motor antes de chamar o cliente: tenta mais uma vez com o mesmo ref, sem mostrar nada. O POST que estoura
#   o tempo pergunta ao motor pelo ref antes de desistir (o motor pode ter ligado).
# - Deu certo: cria o `Call` (provider waha, outgoing, quem ligou em `accepted_by_agent_id`) e a linha da conversa,
#   aplica o estado que o motor devolveu (a ligação achada pelo `ref` pode já ter sido atendida ou encerrada) e os
#   avisos que chegaram antes do registro (Waha::Ligacoes::AvisosDeSaida), e devolve o endereço do áudio. O navegador
#   conecta logo, com a ligação ainda tocando.
# Nada é criado quando o cliente não foi chamado: erro do POST não deixa registro.
class Waha::Ligacoes::Ligar
  EM_CURSO = %w[ringing in_progress].freeze
  ENDERECOS_1A1 = Waha::CaixaDoCelularSoComTelefone::SUFIXOS_DE_CHAT
  C_US = '@c.us'.freeze
  JID = '@s.whatsapp.net'.freeze
  # Consulta do número (#3564) mais demorada que isto não liga no mesmo pedido (ver endereco_pelo_whatsapp).
  CONSULTA_QUE_AINDA_LIGA = 4
  # A segunda consulta do número (o da conversa, na caixa com o Híbrido) só cabe no prazo do pedido (15 s, com a consulta
  # podendo levar Motor::CONSULTA_DO_NUMERO) se a primeira levou menos que isto.
  SEGUNDA_CONSULTA_ATE = 2
  # Quanto a trava do atendente dura, no máximo: o pior caso do Ligar, com folga.
  TRAVA_DO_ATENDENTE = 90
  # Quanto vale o cancelamento que chegou antes de o servidor ligar (#3564): mais que o pior caso do pedido.
  DESISTIU_POR = 120

  # Por que não ligou, para o cartão dizer o que fazer. `motivo` vai na resposta da API; `ligacao` é a outra ligação
  # em curso deste atendente (motivo em_ligacao), quando já existe.
  class NaoLigou < StandardError
    attr_reader :motivo, :ligacao

    def initialize(motivo, ligacao: nil)
      super("call not placed: #{motivo}")
      @motivo = motivo
      @ligacao = ligacao
    end
  end

  # O motor recusou por um motivo que muda o cartão (status HTTP do contrato).
  MOTIVO_DO_MOTOR = { 404 => 'sem_whatsapp', 409 => 'caixa_desconectada' }.freeze

  def initialize(conversation:, agent:, ref:, motor: nil)
    @conversa = conversation
    @agente = agent
    @ref = ref.to_s
    @motor = motor || Waha::Ligacoes::Motor.new(conversation.inbox)
  end

  def ligar
    raise NaoLigou, 'nao_ligou' unless self.class.disponivel?(@conversa)

    ja_feita = ligacao_deste_ref
    return resposta(ja_feita) if ja_feita

    resultado = Waha::Ligacoes::Trava.tentar("waha:ligacao:ligar:agente:#{@agente.id}", TRAVA_DO_ATENDENTE) { ligar_com_a_vez }
    raise NaoLigou, 'em_ligacao' if resultado == Waha::Ligacoes::Trava::OCUPADA

    resultado
  end

  # Dá para mostrar o botão Ligar nesta conversa: a caixa que liga para o cliente (na híbrida, com a flag da saída,
  # #3748), a chave dela, o motor que liga e um destino 1:1.
  def self.disponivel?(conversation)
    inbox = conversation.inbox
    Waha::Ligacoes::Caixa.liga_para_o_cliente?(inbox) && Waha::Ligacoes::Caixa.ligada?(inbox) &&
      Waha::Ligacoes::TokenDoAudio.configurado? &&
      Waha::Ligacoes::Motor.new(inbox).liga? && destino_de(conversation).present?
  end

  # Ordem: o endereço que a WAHA confirmou (chat id, jid); o telefone; o vínculo da caixa. O telefone vem antes do
  # vínculo porque o vínculo não muda quando o telefone é trocado (Waha::TelefoneNovo tira só os atributos).
  def self.destino_de(conversation)
    return if Crm::WhatsappGroupDetector.group_conversation?(conversation)

    contato = conversation.contact
    confirmado(contato) || do_telefone(contato) ||
      endereco_direto(Waha::ContactChatId.values(contato, :source_id, contact_inbox: conversation.contact_inbox))
  end

  # Quem cancelou no cartão enquanto o servidor preparava a ligação (#3564: a consulta do número leva alguns segundos).
  # O pedido em andamento com este `ref` confere a marca antes de ligar e não chama o cliente.
  def self.desistir!(agent:, ref:)
    ::Redis::Alfred.setex(chave_da_desistencia(agent.id, ref), '1', DESISTIU_POR)
  end

  def self.chave_da_desistencia(agente_id, ref)
    "waha:ligacao:desistiu:agente:#{agente_id}:#{ref}"
  end

  # O endereço que a WAHA já confirmou para o contato (chat id ou jid), ou nil.
  def self.confirmado(contato)
    endereco_direto(Waha::ContactChatId.values(contato, :chat_id, :jid))
  end

  # O primeiro endereço 1:1 do WhatsApp. O `@s.whatsapp.net` é o mesmo número: vai como `@c.us`, o formato do contrato.
  def self.endereco_direto(chat_ids)
    chat_id = chat_ids.map(&:to_s).find { |id| ENDERECOS_1A1.any? { |sufixo| id.end_with?(sufixo) } }
    chat_id&.end_with?(JID) ? "#{chat_id.delete_suffix(JID)}#{C_US}" : chat_id
  end

  # O telefone do contato já é E.164 (o Contact valida): sem o `+`, são os dígitos do endereço do WhatsApp.
  def self.do_telefone(contato)
    "#{contato.phone_number.delete_prefix('+')}#{C_US}" if contato&.phone_number.present?
  end

  private

  def ligar_com_a_vez
    outra = outra_em_curso
    raise NaoLigou.new('em_ligacao', ligacao: outra) if outra

    destino = destino_real
    limite = Waha::Ligacoes::Limite.new(@conversa.inbox)
    raise NaoLigou, 'limite' unless limite.reservar(@ref)

    begin
      resposta(registrar(chamar_no_motor(destino)))
    ensure
      limite.liberar(@ref)
    end
  end

  # A mesma ligação pedida de novo (toque duplo, rede que repetiu o pedido): devolve a que já existe.
  def ligacao_deste_ref
    Call.waha.outgoing.where(inbox_id: @conversa.inbox_id, accepted_by_agent_id: @agente.id, status: EM_CURSO)
        .find_by("meta ->> 'ref' = ?", @ref)
  end

  def outra_em_curso
    Call.waha.where(accepted_by_agent_id: @agente.id, status: EM_CURSO).where("meta ->> 'ref' IS DISTINCT FROM ?", @ref)
        .order(:id).last
  end

  # O destino de sempre, menos o palpite do telefone: esse vira o endereço que o WhatsApp devolve (#3564).
  def destino_real
    contato = @conversa.contact
    return self.class.destino_de(@conversa) if self.class.confirmado(contato) || contato.phone_number.blank?

    endereco_pelo_whatsapp(contato)
  end

  # O endereço que o WhatsApp devolveu para o telefone do contato. A consulta que demorou deixa pouco do prazo do pedido
  # (15 s, Rack::Timeout) para o POST que liga: cortado no meio, o cliente tocaria sem registro nem áudio. Passou de
  # CONSULTA_QUE_AINDA_LIGA, o endereço fica guardado e não liga agora (`tentar_ja`): o painel repete o pedido sozinho,
  # uma vez, e ele já sai pelo endereço guardado, sem consulta.
  def endereco_pelo_whatsapp(contato)
    telefone = contato.phone_number
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    endereco = consultar_tambem_o_da_conversa(telefone, inicio)
    destino = self.class.endereco_direto([endereco])
    # O WhatsApp respondeu, mas com um endereço que não é de uma pessoa (grupo): perguntar de novo dá o mesmo.
    raise NaoLigou, 'nao_ligou' if destino.nil?

    guardar_no_contato(contato, telefone, endereco)
    raise NaoLigou, 'tentar_ja' if Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio > CONSULTA_QUE_AINDA_LIGA

    destino
  end

  # Na caixa oficial com o Híbrido (#3748) o cliente escreveu por esta conversa: o número pelo qual a Meta entrega (o
  # vínculo da caixa) está no WhatsApp. Telefone da ficha sem WhatsApp (trocado ou digitado errado): pergunta também por
  # esse número antes de dizer que o cliente não tem, se ainda cabe no prazo do pedido.
  def consultar_tambem_o_da_conversa(telefone, inicio)
    consultar(telefone, 1)
  rescue NaoLigou => e
    da_conversa = Waha::Ligacoes::Caixa.numero_na_oficial(@conversa)
    raise unless e.motivo == 'sem_whatsapp' && da_conversa.present? && da_conversa != telefone.delete_prefix('+') &&
                 Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio < SEGUNDA_CONSULTA_ATE

    consultar(da_conversa, 1)
  end

  def consultar(telefone, tentativa)
    endereco = @motor.endereco_do_numero(telefone.delete_prefix('+'))
    raise NaoLigou, 'sem_whatsapp' if endereco.nil?

    endereco
  rescue Waha::Client::Error => e
    depois_da_falha_na_consulta(telefone, e, tentativa)
  end

  # Só se o telefone ainda é o consultado: trocado no meio, o Waha::TelefoneNovo já apagou os endereços, e o achado seria
  # do número velho. Contato que não passa nas validações (dado antigo, como e-mail repetido) fica sem o endereço guardado:
  # a ligação sai mesmo assim, e a próxima pergunta de novo.
  def guardar_no_contato(contato, telefone, endereco)
    contato.with_lock do
      Waha::ContactChatId.store!(contato, endereco) if contato.phone_number == telefone
    end
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[waha calls] endereço do contato #{contato.id} não guardado: #{e.record.errors.attribute_names.join(',')}")
  end

  # 422: a sessão da caixa não está conectada (o motor não consulta sem ela). Falha do próprio motor na hora (5xx, sem
  # conexão, resposta fora do formato): mais uma vez. Sem resposta no prazo, não de novo: o pedido do painel tem 15 s
  # (Rack::Timeout), e a ligação ainda vem depois da consulta.
  def depois_da_falha_na_consulta(telefone, erro, tentativa)
    Rails.logger.warn("[waha calls] consultar o número no motor: #{erro.class} #{erro.status}")
    raise NaoLigou, 'caixa_desconectada' if erro.status == 422
    raise NaoLigou, 'nao_ligou' if tentativa > 1 || erro.is_a?(Waha::Client::Timeout) || !falha_do_motor?(erro)

    consultar(telefone, 2)
  end

  # Antes de cada tentativa (a primeira e a repetida): quem cancelou no cartão enquanto o servidor preparava não liga.
  def chamar_no_motor(destino, tentativa: 1)
    raise NaoLigou, 'cancelada' if ::Redis::Alfred.exists?(self.class.chave_da_desistencia(@agente.id, @ref))

    @motor.ligar(to: destino, ref: @ref)
  rescue Waha::Client::Timeout
    ja_ligou || (tentativa == 1 ? chamar_no_motor(destino, tentativa: 2) : raise(NaoLigou, 'nao_ligou'))
  rescue Waha::Client::Error => e
    depois_da_recusa_do_motor(destino, e, tentativa)
  end

  # O motor recusou: o motivo que muda o cartão (sem WhatsApp, caixa desconectada) vai direto; a falha do próprio
  # motor (5xx ou sem resposta HTTP) tenta mais uma vez; o resto não ligou.
  def depois_da_recusa_do_motor(destino, erro, tentativa)
    motivo = MOTIVO_DO_MOTOR[erro.status]
    raise NaoLigou, motivo if motivo

    Rails.logger.warn("[waha calls] ligar no motor: #{erro.class} #{erro.status}")
    raise NaoLigou, 'nao_ligou' unless tentativa == 1 && falha_do_motor?(erro)

    chamar_no_motor(destino, tentativa: 2)
  end

  def falha_do_motor?(erro)
    erro.status.nil? || erro.status >= 500
  end

  # O POST estourou o tempo: o motor pode ter ligado. A consulta que também falha conta como "não ligou".
  def ja_ligou
    @motor.ligacao_pelo_ref(@ref)
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] consultar a ligação pelo ref: #{e.class} #{e.status}")
    nil
  end

  def registrar(ligacao)
    call = gravar_com_a_linha(ligacao['id'].to_s)
    marcar_conversa(call)
    alcancar_o_motor(call, ligacao)
    call.reload
  rescue ActiveRecord::RecordNotUnique
    # O motor devolveu a mesma ligação (mesmo ref) para dois pedidos ao mesmo tempo: o outro já registrou.
    Call.waha.find_by!(provider_call_id: ligacao['id'].to_s)
  end

  # O registro e a linha da conversa ligada a ele, como a da recebida (Waha::Ligacoes::Status): é pela linha que a
  # conversa mostra a gravação e o resumo (Enterprise::Message#call_do_painel), inclusive "não gravada". Gravados juntos:
  # o aviso do motor que chega nesse meio não acha o registro sem a linha; fica em Waha::Ligacoes::AvisosDeSaida e é
  # aplicado logo depois (alcancar_o_motor).
  def gravar_com_a_linha(provider_call_id)
    Call.transaction do
      call = Call.create!(account: @conversa.account, inbox: @conversa.inbox, conversation: @conversa, contact: @conversa.contact,
                          provider: :waha, direction: :outgoing, provider_call_id: provider_call_id, status: 'ringing',
                          accepted_by_agent_id: @agente.id, meta: { 'ref' => @ref, 'initiated_at' => Time.zone.now.to_i })
      call.update!(message: Waha::Ligacoes::LinhaDeSaida.criar!(call, @agente))
      call
    end
  end

  # O estado que o motor devolveu (a ligação achada pelo `ref` pode já estar em curso ou encerrada) e os avisos que
  # chegaram antes do registro, pelo mesmo caminho dos avisos do motor (Waha::Ligacoes::Status).
  def alcancar_o_motor(call, ligacao)
    inbox = @conversa.inbox
    evento = ligacao.to_h.stringify_keys.merge('id' => call.provider_call_id, 'direction' => 'outgoing')
    Waha::Ligacoes::Status.new(inbox: inbox, evento: evento).perform unless evento['status'].blank? || evento['status'] == 'ringing'
    Waha::Ligacoes::AvisosDeSaida.aplicar!(inbox, call.provider_call_id)
  end

  def marcar_conversa(call)
    atributos = { additional_attributes: (@conversa.additional_attributes || {}).merge(
      'call_status' => call.display_status, 'call_direction' => call.direction_label
    ) }
    atributos[:assignee] = @agente if @conversa.assigned_entity.nil?
    @conversa.update!(atributos)
  end

  # `estado`, `end_reason` e `duration_seconds`: o cartão já começa no estado certo quando o motor andou antes da
  # resposta. Ligação já encerrada não tem áudio.
  def resposta(call)
    dados = Waha::Ligacoes::Dados.de(call).merge(estado: call.status, end_reason: call.end_reason, duration_seconds: call.duration_seconds)
    { call: dados, audio_url: call.terminal? ? nil : @motor.endereco_do_audio(call.provider_call_id) }
  end
end
