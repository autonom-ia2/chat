# Por que o agente não conseguiu falar do seguro (#4148), anotado a cada consulta dele (Native::SegurosDoCliente). A que dá certo apaga o
# motivo que estava aberto. Nunca levanta: a resposta ao cliente não depende disto.
class Carteira::ComAEquipe::Motivo
  EQUIPE = Carteira::ComAEquipe
  DA_CONSULTA = {
    precisa_confirmar: EQUIPE::QUEM, falta_cpf: EQUIPE::QUEM, empresa: EQUIPE::QUEM, cpf_invalido: EQUIPE::QUEM, cpf_nao_escrito: EQUIPE::QUEM,
    falta_dado: EQUIPE::QUEM, dado_invalido: EQUIPE::QUEM, nao_bateu: EQUIPE::QUEM, muitas_tentativas: EQUIPE::QUEM,
    a_conferir: EQUIPE::CONFERIR, sem_seguro: EQUIPE::SEM_SEGURO
  }.freeze
  DEU_CERTO = %i[seguros lendo].freeze

  # pedido: o que o modelo mandou na consulta. dados: o que ela respondeu.
  def self.anotar(delivery, agente, situacao, pedido:, dados:)
    new(delivery, agente, situacao, pedido, dados).anotar
  rescue StandardError => e
    Rails.logger.warn("[carteira][com_a_equipe] motivo_nao_anotado conv=#{delivery&.conversation&.id} #{e.class}")
    nil
  end

  def initialize(delivery, agente, situacao, pedido, dados)
    @delivery = delivery
    @conversa = delivery.conversation
    @agente = agente
    @situacao = situacao.to_sym
    @pedido = pedido.to_h
    @dados = dados
  end

  def anotar
    EQUIPE::Documento.lembrar_o_do_cliente(@conversa, @pedido['cpf']) if @pedido['cpf'].present?
    motivo, apolice = o_motivo
    ultimo = EQUIPE.ultimo(@conversa)
    return deu_certo(ultimo) if motivo.nil?

    registrar(motivo, apolice) unless ja_anotado?(ultimo, motivo, apolice)
  end

  private

  def deu_certo(ultimo)
    EQUIPE.seguir(ultimo, EQUIPE::PASSOU) if DEU_CERTO.include?(@situacao) && ultimo&.metadata.to_h['passo'] == EQUIPE::PEDINDO
  end

  def o_motivo
    return [DA_CONSULTA[@situacao], (a_conferir if @situacao == :a_conferir)] if DA_CONSULTA.key?(@situacao)

    do_pdf if @situacao == :seguros && @pedido['cobertura'] == true
  end

  # A pergunta era de cobertura, e o seguro dela não tem o PDF, ou tem um que não bate com o cadastro. O PDF que ninguém consegue ler não
  # tem botão que resolva.
  def do_pdf
    linha = Array(@dados[:seguros]).find { |seguro| seguro[:coberturas] == Carteira::SegurosParaOAgente::SEM_COBERTURAS }
    apolice = linha && da_linha(linha)
    return if apolice.nil?
    return [EQUIPE::SEM_PDF, apolice] unless apolice.pdf.attached?

    [EQUIPE::PDF_DIFERENTE, apolice] if Carteira::Pdf::Conferencia.aviso(apolice)
  end

  def da_linha(linha)
    dele = Carteira::ComAEquipe::Reconhecido.new(@conversa).seguros
    dele.where(numero: linha[:numero_da_apolice], seguradora: linha[:seguradora], tipo: linha[:tipo], fim_vigencia: linha[:termina]).first
  end

  def a_conferir = Carteira::ComAEquipe::Reconhecido.new(@conversa).a_conferir.first

  # A mesma pergunta, consultada duas vezes no turno.
  def ja_anotado?(ultimo, motivo, apolice)
    return false if ultimo.nil? || ultimo.message_id != mensagem

    dados = ultimo.metadata.to_h
    dados['passo'] == EQUIPE::PEDINDO && dados['motivo'] == motivo && dados['apolice'] == apolice&.id
  end

  def mensagem = @delivery.origin_message_id || @delivery.janela.max || @conversa.messages.incoming.maximum(:id)

  def registrar(motivo, apolice)
    Autonomia::Agents::AgentEvent.create!(
      agent: @agente, account_id: @conversa.account_id, conversation_id: @conversa.id, message_id: mensagem, event_type: :seguro_com_a_equipe,
      metadata: { 'passo' => EQUIPE::PEDINDO, 'motivo' => motivo, 'apolice' => apolice&.id, 'cobertura' => (true if @pedido['cobertura'] == true),
                  'parecidos' => parecidos(motivo) }.compact
    )
  end

  # De quem são os seguros com o CPF ou com a placa que ele mandou: a tela os mostra primeiro.
  def parecidos(motivo)
    return unless motivo == EQUIPE::QUEM

    da_conta = Carteira::Apolice.where(account_id: @conversa.account_id)
    documento = Carteira::DonoDoSeguro.canonico(@pedido['cpf'])
    placa = Carteira::ClienteDoNumero.placa(@pedido['placa'])
    achadas = da_conta.none
    achadas = achadas.or(da_conta.where(dono_documento: documento)) if documento
    achadas = achadas.or(da_conta.where(placa: placa)) if Carteira::DadosDoSegurado.placa?(placa)
    achadas.order(id: :desc).limit(EQUIPE::Clientes::MAXIMO).map { |apolice| EQUIPE::Clientes.ref_da(apolice) }.uniq.presence
  end
end
