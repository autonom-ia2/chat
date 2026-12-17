# A APÓLICE E OS BOLETOS NA CONVERSA (#3967), cada um uma vez, assim que a Akad gera o PDF. Vai só o arquivo, sem texto: quem fala é o
# modelo, que no turno da emissão já disse que os documentos chegam por aqui.
#
# O PDF é baixado sem lock. Sob o lock da conversa, e depois o da emissão, confere de novo se ele já saiu, cria a mensagem e marca a
# entrega, tudo na mesma transação: duas passadas ao mesmo tempo não mandam dois boletos iguais.
#
# Estar na conversa não basta: a emissão só é concluída quando o canal aceitou todos. O que falhou no canal não é reenviado ao cliente:
# vira nota privada, e a equipe manda.
#
# Também vira nota privada, com um aviso à equipe, quando o agente não pode escrever ao cliente: há responsável na conversa, a janela de
# 24 horas do WhatsApp fechou, ou o agente foi pausado, desligado ou tirado da caixa. A pausa do plano posterior à emissão não conta: o
# que começou antes dela termina (#3719). A autorização é lida sob o lock, porque o PDF leva segundos para baixar.
class Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDosDocumentos
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Registro = Autonomia::Agents::EmissaoDeGarantia
  CHAVE = 'autonomia_documento_garantia'.freeze
  NOME_DA_APOLICE = 'apolice-seguro-garantia.pdf'.freeze
  FALHAS = [Autonomia::Seguradoras::Akad::Erro, ActiveStorage::Error].freeze

  def initialize(emissao:, agente:, cliente:)
    @emissao = emissao
    @conversa = emissao.conversation
    @agente = agente
    @cliente = cliente
  end

  def entregar
    # Lidas uma vez: sob o lock a emissão é relida, e outra passada pode já ter mandado o próximo documento.
    @anteriores = @emissao.entregas.dup
    @falharam = @emissao.saidas.select { |_documento, estado| estado == :falhou }.keys
    prontos.each { |documento, endereco, nome| isolar(documento) { enviar(documento, endereco, nome) } }
    # Pelo que está na conversa, e não pelo que saiu nesta passada: se a nota falhou, a próxima tenta de novo. Ela não se repete.
    @emissao.update!(concluida_em: Time.current) if equipe_avisada? && concluida?
  end

  private

  # A nota que falhou, sem ninguém ter avisado a equipe, segura a conclusão: a próxima passada tenta de novo. Um aviso por conjunto de
  # documentos: o boleto que chega depois de a equipe mandar os primeiros também precisa de alguém.
  def equipe_avisada?
    com_a_equipe = @emissao.saidas.select { |_documento, estado| estado == :com_a_equipe }.keys
    return true if com_a_equipe.empty?

    SeguroGarantia::AvisoAEquipe.avisar(@conversa, 'documentos_com_a_equipe', [@emissao.id, *com_a_equipe.sort].join('-'))
  end

  def concluida?
    @emissao.faltam.empty? && @emissao.saidas.values.all? { |estado| %i[saiu com_a_equipe].include?(estado) }
  end

  # A falha de um documento, ou de uma das consultas, não segura os outros: a próxima passada tenta de novo.
  def isolar(documento)
    yield
  rescue *FALHAS => e
    Rails.logger.warn("[autonomia][seguro_garantia] documento_falhou emissao=#{@emissao.id} documento=#{documento} #{e.class.name}")
    nil
  end

  # -> [[documento, endereço do PDF, nome do arquivo], …]: só o que falta e a Akad já gerou, a apólice primeiro.
  def prontos
    faltam = @emissao.faltam + @falharam
    todos = []
    todos << isolar(Registro::APOLICE) { apolice } if faltam.include?(Registro::APOLICE)
    todos.concat(isolar('boletos') { boletos }.to_a) if faltam.any? { |documento| documento != Registro::APOLICE }
    todos.compact.select { |documento, endereco, _nome| endereco && faltam.include?(documento) }
  end

  def apolice
    [Registro::APOLICE, @cliente.apolice(@emissao.certificado)&.fetch('arquivo'), NOME_DA_APOLICE]
  end

  # O boleto de um parcelamento que não é o desta emissão é de outra garantia.
  def boletos
    desta = @cliente.boletos(@emissao.certificado).select { |boleto| boleto['de'] == @emissao.parcelas }
    desta.map { |boleto| [boleto['parcela'].to_s, boleto['arquivo'], nome_do_boleto(boleto)] }
  end

  # A Akad escreve a data ao contrário do que o cliente lê.
  def nome_do_boleto(boleto)
    vence = boleto['vencimento'].to_s.split('-').reverse.join('-')
    ["boleto-#{boleto['parcela']}-de-#{@emissao.parcelas}", ("vence-#{vence}" if vence.present?)].compact.join('-').concat('.pdf')
  end

  # Se outra passada já mandou, o arquivo baixado é descartado.
  def enviar(documento, endereco, nome)
    blob = SeguroGarantia::EntregaDaMinuta.gravar(@cliente.arquivo(endereco), nome)
    mensagem = nil
    @conversa.with_lock do
      @emissao.with_lock do
        if @emissao.entregas[documento] == @anteriores[documento]
          mensagem = criar(blob, documento)
          @emissao.update!(entregas: @emissao.entregas.merge(documento => mensagem.id))
        end
      end
    end
  ensure
    Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'documento_garantia') if blob && mensagem.nil?
  end

  def criar(blob, documento)
    Messages::MessageBuilder.new(
      nil, @conversa,
      ActionController::Parameters.new(
        content: nil, attachments: [blob.signed_id], message_type: 'outgoing', sender_type: 'AgentBot',
        sender_id: Autonomia::Agents::QuemResponde.agent_inbox(@conversa)&.agent_bot_id, private: com_a_equipe?(documento),
        content_attributes: { 'autonomia_agent_id' => @agente.id, CHAVE => documento }
      )
    ).perform
  end

  def com_a_equipe?(documento)
    @falharam.include?(documento) || @conversa.assignee_id.present? || !@conversa.can_reply_automatically? || !autorizado?
  end

  def autorizado?
    ::Autonomia::Agents::Operate.authorized_agent_inbox(@conversa, iniciado_em: @emissao.tentada_em)&.agent == @agente
  end
end
