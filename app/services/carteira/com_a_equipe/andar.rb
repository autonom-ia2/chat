# O que acontece depois do toque (#4148), no Carteira::ComAEquipeJob: espera a leitura do PDF, aplica o que foi resolvido, espera a leitura
# das coberturas quando a pergunta era sobre elas, devolve a conversa ao agente e o faz responder. -> quanto esperar para olhar de novo, ou
# nil quando acabou.
#
# Ninguém fala por cima de ninguém: a ligação e o turno em curso esperam, e a pergunta que uma pessoa da equipe já respondeu não é respondida
# de novo (o que foi resolvido vale do mesmo jeito). Se o agente não consegue, a conversa volta para quem estava com ela.
class Carteira::ComAEquipe::Andar
  EQUIPE = Carteira::ComAEquipe
  OPERATE = Autonomia::Agents::Operate
  ESPERA = 5.seconds
  # A recusa que tentar de novo não resolve volta à pergunta que a resolve.
  PERGUNTA_DA_RECUSA = { 'documento_obrigatorio' => EQUIPE::QUEM, 'cliente_sumiu' => EQUIPE::QUEM, 'seguro_sumiu' => EQUIPE::QUEM,
                         'leitura_expirou' => EQUIPE::SEM_SEGURO }.freeze
  # Quantos seguros têm as coberturas lidas de uma vez, na pergunta que não disse de qual.
  SEGUROS_LIDOS = 3

  def initialize(registro)
    @registro = registro
    @conversa = Conversation.find_by(id: registro.conversation_id, account_id: registro.account_id)
  end

  # Quem anda é sempre o último passo: o que foi desfeito, ou que outro job já levou adiante, acaba aqui.
  def call
    andar if @conversa && ultimo?
  rescue StandardError => e
    Rails.logger.warn("[carteira][com_a_equipe] conv=#{@conversa&.id} falhou: #{e.class.name}")
    falhou
  end

  # O passo em que parou: quem espera volta por ele.
  attr_reader :registro

  private

  def andar
    case passo
    when EQUIPE::LENDO then conferir_a_leitura
    when EQUIPE::PRONTO then (responder if aplicar)
    when EQUIPE::APLICANDO then responder
    end
  end

  def dados = @registro.metadata.to_h

  def passo = dados['passo']

  def ultimo? = EQUIPE.ultimo(@conversa)&.id == @registro.id

  # Só segue de onde este job está: se a pessoa desfez enquanto isso, vale o que ela fez. -> o novo passo, ou nil.
  def seguir(passo, **novos)
    @conversa.with_lock do
      @registro = EQUIPE.seguir(@registro, passo, **novos) if ultimo?
    end
  end

  # A leitura parada além do prazo é a que falhou.
  def conferir_a_leitura
    item = Carteira::DeFora.item_da(@conversa.contact, dados['leitura'])
    return nao_leu if item.nil?
    return ESPERA if item.estado == 'lendo' && item.created_at > Carteira::LerItem::PRAZO.ago

    item.estado == 'lido' ? com_o_lido(EQUIPE::SeguroLido.new(@conversa, item)) : nao_leu
  end

  def com_o_lido(lido)
    noutra_ficha = lido.na_ficha_de_outro
    return perguntar(EQUIPE::QUEM, leitura: nil, parecidos: [EQUIPE::Clientes.ref_da(noutra_ficha)]) if noutra_ficha
    return perguntar(EQUIPE::CONFERIR) if !dados['dono_confirmado'] && lido.de_outra_pessoa?
    return perguntar(EQUIPE::FALTA_DADO) if lido.faltam.any?

    responder if seguir(EQUIPE::PRONTO) && aplicar
  end

  def nao_leu = perguntar(EQUIPE::SEM_SEGURO, leitura: nil, nao_leu: true)

  # -> nil
  def perguntar(motivo, **novos)
    seguir(EQUIPE::PEDINDO, motivo: motivo, volta: nil, **novos)
    nil
  end

  # O que muda e o passo que diz que mudou ficam juntos. -> o novo passo, ou nil.
  def aplicar
    @conversa.with_lock do
      next unless ultimo?

      apolice = dados['aplicado'] ? nil : EQUIPE::Aplicar.new(@conversa, @registro).call
      @registro = EQUIPE.seguir(@registro, EQUIPE::APLICANDO, aplicado: true, volta: nil, **{ apolice: apolice&.id }.compact)
    end
    voltar_se_parar if @registro.metadata['passo'] == EQUIPE::APLICANDO
  rescue CustomExceptions::CarteiraRecusa => e
    raise unless PERGUNTA_DA_RECUSA.key?(e.codigo)

    perguntar(PERGUNTA_DA_RECUSA[e.codigo], cliente: nil, leitura: nil, apolice: nil)
  end

  # Se o processo morrer com a conversa já na mão do agente, este job a devolve à equipe. Se a resposta saiu, ele só encerra. -> o passo.
  def voltar_se_parar
    Carteira::ComAEquipeJob.set(wait: EQUIPE::TETO + 5.minutes).perform_later(@registro.id)
    @registro
  end

  def responder
    evento = EQUIPE::Evento.new(@registro)
    return fim if evento.motivo_para_calar(@conversa)
    return falhou if @registro.created_at < EQUIPE::TETO.ago
    return ESPERA if esperar?
    return perguntar(EQUIPE::PDF_DIFERENTE, aplicado: nil) if pdf_diferente?

    falou?(evento) || evento.motivo_para_calar(@conversa) ? fim : falhou
  end

  def falou?(evento)
    vinculo = EQUIPE::Devolver.new(@conversa, @registro).call(desde: evento.pedida_em)
    return false if vinculo.nil?

    EQUIPE::Responder.new(conversation: @conversa, agent_inbox: vinculo, evento: evento).perform.status == :replied
  end

  def esperar? = lendo_as_coberturas? || ocupada?

  def ocupada?
    Autonomia::Agents::Voz::NaLigacao.segura?(@conversa) || OPERATE::TurnoEmCurso.em_curso?(@conversa.id) ||
      OPERATE::FalaEmCurso.ocupada_por_outro?(@conversa.id, nil)
  end

  def lendo_as_coberturas?
    return false unless dados['cobertura']

    seguros = apolice ? [apolice] : EQUIPE::Reconhecido.new(@conversa).atuais.where(cancelado_em: nil).order(fim_vigencia: :desc).first(SEGUROS_LIDOS)
    seguros.each do |seguro|
      Carteira::Coberturas.pedir(seguro, agora: true) unless Carteira::Coberturas.lendo?(seguro) || Carteira::Coberturas.desistiu?(seguro)
    end
    seguros.any? { |seguro| Carteira::Coberturas.lendo?(seguro.reload) }
  end

  def pdf_diferente? = dados['cobertura'] && apolice.present? && Carteira::Pdf::Conferencia.aviso(apolice).present?

  def apolice = dados['apolice'] && Carteira::Apolice.find_by(id: dados['apolice'], account_id: @conversa.account_id)

  # -> nil
  def fim
    seguir(EQUIPE::RESPONDIDO)
    nil
  end

  # A conversa que o agente recebeu de volta e não respondeu é de quem estava com ela, mesmo que ele tenha anotado outro motivo. -> nil
  def falhou
    @conversa&.with_lock { EQUIPE::Devolver.new(@conversa, @registro).voltar_para_a_equipe }
    seguir(EQUIPE::FALHOU, volta: nil) if @conversa
    nil
  end
end
