# A APÓLICE E OS BOLETOS NA CONVERSA (#3967), cada um uma vez, assim que a Akad gera o PDF. Vai só o arquivo, sem texto: quem fala é o
# modelo, que no turno da emissão já disse que os documentos chegam por aqui.
#
# O PDF é baixado sem lock. Sob o lock da conversa, e depois o da emissão, confere de novo se ele já saiu, cria a mensagem e marca a
# entrega, tudo na mesma transação: duas passadas ao mesmo tempo não mandam dois boletos iguais.
#
# Vira nota privada, com um aviso à equipe, quando o agente não pode escrever ao cliente: há responsável na conversa, a janela de 24
# horas do WhatsApp fechou ou o agente foi pausado.
class Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDosDocumentos
  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Registro = Autonomia::Agents::EmissaoDeGarantia
  CHAVE = 'autonomia_documento_garantia'.freeze
  NOME_DA_APOLICE = 'apolice-seguro-garantia.pdf'.freeze

  def initialize(emissao:, agente:, cliente:)
    @emissao = emissao
    @conversa = emissao.conversation
    @agente = agente
    @cliente = cliente
  end

  def entregar
    entregues = prontos.filter_map { |documento, endereco, nome| enviar(documento, endereco, nome) }
    SeguroGarantia::FalhasDaGarantia.nota(@conversa, 'documentos_com_a_equipe', @emissao.id) if entregues.any?(&:private?)
    @emissao.update!(concluida_em: Time.current) if @emissao.faltam.empty?
  end

  private

  # -> [[documento, endereço do PDF, nome do arquivo], …]: só o que falta e a Akad já gerou, a apólice primeiro.
  def prontos
    faltam = @emissao.faltam
    todos = []
    todos << apolice if faltam.include?(Registro::APOLICE)
    todos.concat(boletos) if faltam.any? { |documento| documento != Registro::APOLICE }
    todos.select { |documento, endereco, _nome| endereco && faltam.include?(documento) }
  end

  def apolice
    [Registro::APOLICE, @cliente.apolice(@emissao.certificado)&.fetch('arquivo'), NOME_DA_APOLICE]
  end

  def boletos
    @cliente.boletos(@emissao.certificado).map { |boleto| [boleto['parcela'].to_s, boleto['arquivo'], nome_do_boleto(boleto)] }
  end

  # A Akad escreve a data ao contrário do que o cliente lê.
  def nome_do_boleto(boleto)
    vence = boleto['vencimento'].to_s.split('-').reverse.join('-')
    ["boleto-#{boleto['parcela']}-de-#{@emissao.parcelas}", ("vence-#{vence}" if vence.present?)].compact.join('-').concat('.pdf')
  end

  # -> a mensagem, ou nil (já tinha saído).
  def enviar(documento, endereco, nome)
    blob = SeguroGarantia::EntregaDaMinuta.gravar(@cliente.arquivo(endereco), nome)
    mensagem = nil
    @conversa.with_lock do
      @emissao.with_lock do
        unless @emissao.entregas.key?(documento)
          mensagem = criar(blob, documento)
          @emissao.update!(entregas: @emissao.entregas.merge(documento => mensagem.id))
        end
      end
    end
    mensagem
  ensure
    Autonomia::Agents::Tools::EntregaDeArquivo.agendar_limpeza(blob, contexto: 'documento_garantia') if blob && mensagem.nil?
  end

  def criar(blob, documento)
    Messages::MessageBuilder.new(
      nil, @conversa,
      ActionController::Parameters.new(
        content: nil, attachments: [blob.signed_id], message_type: 'outgoing', sender_type: 'AgentBot',
        sender_id: Autonomia::Agents::QuemResponde.agent_inbox(@conversa)&.agent_bot_id, private: com_a_equipe?,
        content_attributes: { 'autonomia_agent_id' => @agente.id, CHAVE => documento }
      )
    ).perform
  end

  def com_a_equipe?
    @conversa.assignee_id.present? || !@conversa.can_reply_automatically? || !@agente.atende_cliente?
  end
end
