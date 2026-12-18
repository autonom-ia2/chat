# O LEMBRETE DE VENCIMENTO (#3991): a garantia emitida pelo agente vence, e o cliente só lembra quando o pagamento do contrato trava.
# `ANTECEDENCIA` dias antes do último dia (`vence_em`), o agente pergunta na mesma conversa se o contrato foi prorrogado ou mudou. A
# resposta segue a jornada de sempre (instrução, 5.9): o que mudou vai à equipe com o caso pronto, e o contrato novo é cotado de novo.
#
# Uma vez por garantia e por data (`lembrete`, em `EmissaoDeGarantia`). Cada chamada de `lembrar` faz uma passada:
# 1. Não cabe avisar (`DispensaDoLembrete`): fica `dispensado`, e ninguém recebe nada.
# 2. O agente não pode escrever: a caixa pede reconexão, a conversa está com uma pessoa, ou o agente está pausado ou fora da caixa.
#    A conversa do chat do site também vai para a equipe: o cliente só veria a mensagem se voltasse ao site.
# 3. Dentro da janela do canal, quem escreve é o modelo, num turno de evento (`ResponderAoEventoDaGarantia`): nunca frase pronta ao
#    cliente. O cliente no meio de um turno faz esperar; a IA que falha tem uma nova tentativa, e na segunda vai para a equipe.
# 4. Fora da janela, só o WhatsApp oficial manda, e só modelo aprovado de utilidade (`Finalidades::GarantiaVencimento`, pelo `Garantir`,
#    que o cria com a autorização do dono): é o único texto fixo, porque a Meta não aceita outro. O modelo em análise espera a próxima
#    varredura, até `TENTATIVAS` vezes.
# 5. Saiu para a conversa: `enviado`. As passadas seguintes conferem no canal (`SaidaDoLembrete`): `entregue`, ou a equipe.
#
# Duas passadas ao mesmo tempo (a varredura e uma nova tentativa) não mandam dois lembretes: cada gravação só vale sobre o que a
# passada leu (`gravar`), e antes de mandar a passada toma a vez (`mandando`). A vez tomada por uma passada que morreu no meio volta
# depois de `PRAZO_DA_VEZ`: com a mensagem na conversa, `enviado`; sem ela, a passada tenta de novo.
#
# Nada fica em silêncio: o que não chega ao cliente vira nota para a equipe com uma sugestão de mensagem, e a conversa vai para a fila
# dela (`AvisoAEquipe`). Se a nota não sair, a próxima passada tenta de novo.
class Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Registro = Autonomia::Agents::EmissaoDeGarantia
  Operate = Autonomia::Agents::Operate

  # Prorrogar exige o aditivo do contrato e o ajuste da apólice pela equipe com a seguradora, e o órgão costuma pedir a apólice nova
  # antes de o contrato vencer: um mês dá tempo para isso sem lembrar cedo demais.
  ANTECEDENCIA = 30
  FINALIDADE = 'garantia_vencimento'.freeze
  CHAVE = 'autonomia_lembrete_garantia'.freeze
  OFICIAL = 'Channel::Whatsapp'.freeze
  UTILIDADE = 'UTILITY'.freeze
  # O modelo em análise (uma por varredura) e a IA que falhou (uma nova tentativa): na última, a equipe.
  TENTATIVAS = 3
  TENTATIVAS_DA_IA = 2
  ESPERA_DA_IA = 30.seconds
  ESPERA_DO_TURNO = 2.minutes
  PRAZO_DA_VEZ = 10.minutes
  SAUDACAO = 'Olá, {{1}}! '.freeze
  I18N = 'autonomia.contratados.akad.lembrete'.freeze
  IDIOMA = :pt_BR

  def initialize(emissao, hoje: Date.current)
    @emissao = emissao
    @hoje = hoje
    @conversa = emissao.conversation
    @agente = emissao.cotacao&.agent
  end

  def self.devida?(emissao, hoje)
    emissao.estado == Registro::EMITIDA && emissao.vence_em.present? && hoje < emissao.vence_em && hoje >= emissao.vence_em - ANTECEDENCIA
  end

  def lembrar
    case @emissao.lembrete_da_data['estado']
    when Registro::LEMBRETE_ENVIADO then conferir_a_saida
    when Registro::LEMBRETE_MANDANDO then retomar_a_vez
    when nil then avisar if self.class.devida?(@emissao, @hoje)
    end
  end

  # O texto do modelo aprovado, com os valores no lugar: o que sai fora da janela e a sugestão da nota à equipe.
  def texto
    corpo = pronto.texto
    corpo = "Olá! #{corpo.delete_prefix(SAUDACAO)}" if primeiro_nome.nil?
    Whatsapp::Templates::EnvioForaDaJanela.preencher(corpo, valores)
  end

  private

  def avisar
    motivo = SeguroGarantia::DispensaDoLembrete.motivo(@emissao)
    return marcar(Registro::LEMBRETE_DISPENSADO, motivo: motivo) if motivo

    impedimento = impedimento_do_agente
    return com_a_equipe(impedimento) if impedimento
    return pelo_modelo_da_ia if @conversa.can_reply_automatically?
    return com_a_equipe('janela_fechada') unless @conversa.inbox.channel_type == OFICIAL

    pelo_modelo_aprovado
  end

  def impedimento_do_agente
    return 'caixa_desconectada' if @conversa.inbox.channel.try(:reauthorization_required?)
    return 'com_pessoa' if @conversa.assignee_id.present?
    return 'chat_do_site' if @conversa.inbox.web_widget?

    'agente_fora' if vinculo.nil?
  end

  # O vínculo que pode falar agora (o contrato inteiro do atendimento) e que é do agente da emissão.
  def vinculo
    return @vinculo if defined?(@vinculo)

    agent_inbox = Operate.eligible_agent_inbox(@conversa.reload)
    @vinculo = (agent_inbox if @agente && agent_inbox&.autonomia_agent_id == @agente.id)
  end

  def pelo_modelo_da_ia
    return esperar(ESPERA_DO_TURNO) if turno_do_cliente_em_curso?
    return unless tomar_a_vez

    resultado = Operate::ResponderAoEventoDaGarantia.new(conversation: @conversa, agent_inbox: vinculo, evento: evento).perform
    return depois_da_fala(resultado) if resultado.status == :replied
    return com_a_equipe('agente_fora') if resultado.error == 'nao_elegivel'

    ia_falhou(resultado.error)
  end

  # `replied` sem mensagem: a fala já estava lá (outra passada chegou antes).
  def depois_da_fala(resultado)
    mensagem = resultado.message || evento.mensagem(@conversa)
    return com_a_equipe('nao_saiu') if mensagem.nil?

    enviado(mensagem)
  end

  # O sinal de silêncio também cai aqui: o lembrete é para sair, e a equipe precisa saber que não saiu.
  def ia_falhou(motivo)
    falhas = @emissao.lembrete_da_data['falhas_da_ia'].to_i + 1
    Rails.logger.info("[autonomia][seguro_garantia] lembrete_ia_falhou emissao=#{@emissao.id} causa=#{motivo.presence || '-'}")
    return com_a_equipe('ia_falhou') if falhas >= TENTATIVAS_DA_IA

    pendente('falhas_da_ia' => falhas)
    esperar(ESPERA_DA_IA)
  end

  def turno_do_cliente_em_curso? = Operate::TurnoEmCurso.em_curso?(@conversa.id) || Operate::FalaEmCurso.ocupada_por_outro?(@conversa.id, nil)

  # O modelo que a Meta reclassificou como propaganda não sai: lembrete é utilidade.
  def pelo_modelo_aprovado
    modelo = Whatsapp::Templates::Garantir.call(inbox: @conversa.inbox, finalidade: FINALIDADE)
    return esperar_o_modelo if modelo[:status] == :em_analise
    return com_a_equipe(modelo[:motivo]) unless modelo[:status] == :pronto
    return com_a_equipe('categoria_propaganda') unless modelo[:categoria].to_s.upcase == UTILIDADE
    return com_a_equipe('sem_nome') if primeiro_nome.nil?

    mandar_o_modelo(name: modelo[:nome], language: modelo[:idioma], processed_params: { body: valores })
  end

  # Na véspera do vencimento não há próxima varredura: a equipe.
  def esperar_o_modelo
    tentativas = @emissao.lembrete_da_data['tentativas'].to_i + 1
    return com_a_equipe('em_analise') if tentativas >= TENTATIVAS || @hoje >= @emissao.vence_em - 1

    pendente('tentativas' => tentativas)
  end

  def mandar_o_modelo(template_params)
    enviado(criar(template_params)) if tomar_a_vez
  end

  # -> false quando outra passada mudou o lembrete desde a leitura: ela segue, esta para.
  def tomar_a_vez
    gravar(@emissao.lembrete_da_data.merge('para' => vence, 'estado' => Registro::LEMBRETE_MANDANDO, 'em' => Time.current.iso8601))
  end

  # A passada que tomou a vez morreu no meio: a mensagem que ela deixou na conversa vale; sem mensagem, a vez volta e tenta de novo,
  # ou, passado o prazo do lembrete, a equipe sabe que ele não saiu.
  def retomar_a_vez
    return if Time.zone.parse(@emissao.lembrete_da_data['em'].to_s) > PRAZO_DA_VEZ.ago
    return marcar(Registro::LEMBRETE_DISPENSADO, motivo: 'sem_conversa') if @conversa.nil?

    mensagem = evento.mensagem(@conversa) || do_modelo_aprovado
    return enviado(mensagem) if mensagem
    return unless gravar(@emissao.lembrete_da_data.except('estado', 'em'))

    self.class.devida?(@emissao, @hoje) ? avisar : com_a_equipe('interrompido')
  end

  def do_modelo_aprovado
    @conversa.messages.where('content_attributes::text LIKE ?', "%#{CHAVE}%")
             .detect { |message| message.content_attributes.to_h[CHAVE] == marca_do_modelo }
  end

  def criar(template_params)
    params = { content: texto, message_type: 'outgoing', private: false, sender_type: 'AgentBot', sender_id: vinculo.agent_bot_id,
               template_params: template_params, content_attributes: { 'autonomia_agent_id' => @agente.id, CHAVE => marca_do_modelo } }
    parametros = ActionController::Parameters.new(params)
    Autonomia::LiteralMessageBuilder.new(nil, @conversa, parametros, literal_content: true, literal_template_params: true).perform
  end

  def enviado(mensagem)
    marcar(Registro::LEMBRETE_ENVIADO, mensagem: mensagem.id)
    Autonomia::Agents::Contratados::LembrarVencimentoJob.conferir_depois(@emissao)
  end

  def conferir_a_saida
    return marcar(Registro::LEMBRETE_DISPENSADO, motivo: 'sem_conversa') if @conversa.nil?

    mensagem = Message.find_by(id: @emissao.lembrete_da_data['mensagem'])
    desfecho = SeguroGarantia::SaidaDoLembrete.desfecho(mensagem, @emissao.lembrete_da_data['em'])
    return if desfecho.nil?

    desfecho == :entregue ? marcar(Registro::LEMBRETE_ENTREGUE, mensagem: mensagem.id) : com_a_equipe(desfecho.to_s)
  end

  # A nota sai no idioma da conta (`NotaNaHora`): o que vai dentro dela também.
  def com_a_equipe(motivo)
    dados = I18n.with_locale(@conversa.account.locale.presence || I18n.default_locale) do
      { garantia: garantia, data: data, motivo: motivo_em_texto(motivo), texto: texto }
    end
    avisou = SeguroGarantia::AvisoAEquipe.avisar(@conversa, 'lembrete_com_a_equipe', "#{@emissao.id}-#{vence}", **dados)
    marcar(Registro::LEMBRETE_COM_A_EQUIPE, motivo: motivo) if avisou
  end

  # Os motivos do modelo aprovado são os do ponto único fora da janela, com o texto que a equipe já lê nos lembretes do funil.
  def motivo_em_texto(motivo)
    I18n.t("#{I18N}.motivos.#{motivo}", default: I18n.t("crm.service_reminders.aviso.#{motivo}", default: I18n.t("#{I18N}.motivos.outro")))
  end

  def marcar(estado, **dados)
    gravar({ 'para' => vence, 'estado' => estado, 'em' => Time.current.iso8601 }.merge(dados.stringify_keys))
  end

  # Ainda sem desfecho: o que conta para a próxima passada, e a vez solta.
  def pendente(contagem)
    gravar(@emissao.lembrete_da_data.except('estado', 'em').merge('para' => vence).merge(contagem))
  end

  # Só sobre o lembrete que esta passada leu: se outra o mudou no meio, nada se grava e esta para. -> true quando gravou.
  def gravar(novo)
    gravou = Registro.where(id: @emissao.id).where('lembrete = CAST(? AS jsonb)', @emissao.lembrete.to_json)
                     .update_all(lembrete: novo, updated_at: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
    @emissao.lembrete = novo if gravou
    Rails.logger.info("[autonomia][seguro_garantia] lembrete_em_outra_passada emissao=#{@emissao.id}") unless gravou
    gravou
  end

  def esperar(espera)
    Autonomia::Agents::Contratados::LembrarVencimentoJob.set(wait: espera).perform_later(@emissao.id)
  end

  def evento
    @evento ||= Autonomia::Agents::Tools::EventoDaGarantia.new(emissao: @emissao, garantia: I18n.with_locale(IDIOMA) { garantia },
                                                               data: data)
  end

  def valores
    { '1' => primeiro_nome, '2' => I18n.with_locale(IDIOMA) { garantia }, '3' => data }.compact
  end

  # "do contrato 45/2026", "da licitação 12/2026 (lote 2)"; sem a cotação, o certificado.
  def garantia
    dados = @emissao.cotacao&.cotacao.to_h['garantia'].to_h
    return I18n.t("#{I18N}.garantia.certificado", certificado: @emissao.certificado) if dados['numero_do_documento'].blank?

    texto = I18n.t("#{I18N}.garantia.#{dados['modalidade']}", numero: dados['numero_do_documento'])
    dados['outra_garantia'].present? ? "#{texto} (#{dados['outra_garantia']})" : texto
  end

  def data = @emissao.vence_em.strftime('%d/%m/%Y')
  def vence = @emissao.vence_em.iso8601
  def marca_do_modelo = "#{@emissao.id}:#{vence}"

  def primeiro_nome
    return @primeiro_nome if defined?(@primeiro_nome)

    @primeiro_nome = (TemplateFields::ContactResolver.first_name(@conversa.contact) if @conversa&.contact)
  end

  def pronto = Whatsapp::Templates::Finalidades.pronto(FINALIDADE)
end
