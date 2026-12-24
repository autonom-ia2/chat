# O que acontece depois do toque (#4148), no Carteira::ComAEquipeJob: espera a leitura do PDF, aplica o que foi resolvido, espera a leitura
# das coberturas quando a pergunta era sobre elas, devolve a conversa ao agente e o faz responder. -> quanto esperar para olhar de novo, ou
# nil quando acabou.
#
# Ninguém fala por cima de ninguém: a ligação e o turno em curso esperam, e a pergunta que uma pessoa da equipe já respondeu não é respondida
# de novo (o que foi resolvido vale do mesmo jeito). Se o agente não consegue, a conversa volta para quem estava com ela.
#
# Passadas as 24 horas do WhatsApp, o que foi resolvido também vale, e a IA não roda: a resposta espera o cliente escrever (ESPERANDO).
class Carteira::ComAEquipe::Andar
  EQUIPE = Carteira::ComAEquipe
  OPERATE = Autonomia::Agents::Operate
  ESPERA = 5.seconds
  # Quantas vezes o agente escreve antes de a conversa voltar para a equipe. O que não responde ao cliente não saiu.
  TENTATIVAS = 2
  # A recusa que tentar de novo não resolve volta à pergunta que a resolve.
  PERGUNTA_DA_RECUSA = {
    'documento_obrigatorio' => EQUIPE::QUEM, 'cliente_sumiu' => EQUIPE::QUEM, 'seguro_sumiu' => EQUIPE::QUEM, 'termo_ambiguo' => EQUIPE::QUEM,
    'apolice_repetida' => EQUIPE::QUEM, 'leitura_expirou' => EQUIPE::SEM_SEGURO,
    'arquivo_obrigatorio' => EQUIPE::SEM_PDF, 'arquivo_grande' => EQUIPE::SEM_PDF, 'tipo' => EQUIPE::SEM_PDF
  }.freeze
  # Quantos seguros têm o PDF lido de uma vez, na pergunta que não disse de qual.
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

  # O canal não entregou a resposta do agente: ela não conta, nem depois de RESPONDIDO. O aviso pode chegar com o job ainda andando: vale o
  # passo em que ele deixou. -> quanto esperar, ou nil.
  def nao_saiu(mensagem)
    @conversa&.with_lock do
      @registro = EQUIPE.ultimo(@conversa)
      next unless [EQUIPE::APLICANDO, EQUIPE::RESPONDIDO].include?(passo)

      evento = EQUIPE::Evento.new(@registro)
      falhou(fala: mensagem.id) if evento.resposta?(mensagem) && evento.motivo_para_calar(@conversa).nil?
    end
  end

  # O passo em que parou: quem espera volta por ele.
  attr_reader :registro

  private

  def andar
    case passo
    when EQUIPE::LENDO then conferir_a_leitura
    when EQUIPE::PRONTO then (responder if aplicar)
    when EQUIPE::APLICANDO then responder
    when EQUIPE::ESPERANDO then retomar
    end
  end

  def dados = @registro.metadata.to_h

  def passo = dados['passo']

  def ultimo? = EQUIPE.ultimo(@conversa)&.id == @registro.id

  # A consulta da própria volta, que errou e depois acertou, deixa PASSOU (`Motivo`): quem fecha a faixa é a resposta que saiu.
  def meu? = ultimo? || (passo == EQUIPE::APLICANDO && EQUIPE.ultimo(@conversa)&.metadata.to_h['passo'] == EQUIPE::PASSOU)

  # Só segue de onde este job está: se a pessoa desfez enquanto isso, vale o que ela fez. -> o novo passo, ou nil.
  def seguir(passo, **novos)
    @conversa.with_lock do
      @registro = EQUIPE.seguir(@registro, passo, **novos) if meu?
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

  # O que foi escolhido antes não vale para a pergunta nova. -> nil
  def perguntar(motivo, **novos)
    seguir(EQUIPE::PEDINDO, motivo: motivo, volta: nil, cliente: nil, anexo: nil, arquivo: nil, **novos)
    nil
  end

  # -> o novo passo, ou nil.
  def aplicar
    mudanca = EQUIPE::Aplicar.new(@conversa, @registro)
    mudanca.com_o_pdf { mudar(mudanca) }
    voltar_se_parar if passo == EQUIPE::APLICANDO
  rescue CustomExceptions::CarteiraRecusa => e
    raise unless PERGUNTA_DA_RECUSA.key?(e.codigo)

    voltar_a_pergunta(PERGUNTA_DA_RECUSA[e.codigo])
  end

  # O que muda e o passo que diz que mudou ficam juntos.
  def mudar(mudanca)
    @conversa.with_lock do
      next unless ultimo?

      apolice = mudanca.call unless dados['aplicado']
      @registro = EQUIPE.seguir(@registro, EQUIPE::APLICANDO, aplicado: true, volta: nil, **{ apolice: apolice&.id }.compact)
    end
  end

  # -> nil
  def voltar_a_pergunta(motivo)
    return perguntar(dados['motivo'], nao_leu: true) if motivo == EQUIPE::SEM_PDF

    perguntar(motivo, leitura: nil, apolice: nil, nao_leu: (true if motivo == EQUIPE::SEM_SEGURO))
  end

  # Se o processo morrer com a conversa já na mão do agente, este job a devolve à equipe. Se a resposta saiu, ele só encerra. -> o passo.
  def voltar_se_parar
    Carteira::ComAEquipeJob.set(wait: EQUIPE::TETO + 5.minutes).perform_later(@registro.id)
    @registro
  end

  # O cliente voltou a escrever. Quem o chamou com o modelo de mensagem esperava o agente: a conversa dela também é dele.
  def retomar
    return if EQUIPE.fora_do_prazo?(@conversa)

    return unless seguir(EQUIPE::APLICANDO, retomada: true, chamou: EQUIPE.modelo_enviado(@conversa, @registro)&.sender_id)

    voltar_se_parar
    responder
  end

  def responder
    evento = EQUIPE::Evento.new(@registro)
    return fim if evento.motivo_para_calar(@conversa)
    return falhou if @registro.created_at < EQUIPE::TETO.ago
    return perguntar(EQUIPE::SEM_PDF, aplicado: nil) if pdf_desfeito?
    return ESPERA if esperar?

    falar(evento)
  end

  # A leitura que virou o seguro já não existe: a pergunta nova é do PDF dele. -> nil
  def falar(evento)
    motivo = o_que_falta_no_pdf
    return perguntar(motivo, aplicado: nil, leitura: nil) if motivo
    return esperar_o_cliente if EQUIPE.fora_do_prazo?(@conversa)

    falou?(evento) || evento.motivo_para_calar(@conversa) ? fim : falhou
  end

  def falou?(evento)
    vinculo = EQUIPE::Devolver.new(@conversa, @registro).call(desde: evento.pedida_em)
    return false if vinculo.nil?

    TENTATIVAS.times.any? { meu? && respondeu?(evento, vinculo) }
  end

  # Se a tentativa que não falou anotou outro motivo (`Motivo`), só a equipe resolve: não há outra.
  def respondeu?(evento, vinculo)
    EQUIPE::Responder.new(conversation: @conversa, agent_inbox: vinculo, evento: evento).perform.status == :replied
  end

  def esperar? = lendo_o_pdf? || ocupada?

  def ocupada?
    Autonomia::Agents::Voz::NaLigacao.segura?(@conversa) || OPERATE::TurnoEmCurso.em_curso?(@conversa.id) ||
      OPERATE::FalaEmCurso.ocupada_por_outro?(@conversa.id, nil)
  end

  def assuntos = Array(dados['assuntos'])

  # Só o que ainda não se sabe é lido: a leitura é paga.
  def lendo_o_pdf?
    return false if assuntos.empty?

    seguros = apolice ? [apolice] : EQUIPE::Reconhecido.new(@conversa).atuais.where(cancelado_em: nil).order(fim_vigencia: :desc).first(SEGUROS_LIDOS)
    seguros.each { |seguro| pedir_a_leitura(seguro) }
    seguros.any? { |seguro| EQUIPE.lendo?(seguro.reload, assuntos) }
  end

  def pedir_a_leitura(seguro)
    return if assuntos.all? { |assunto| Carteira::Coberturas.pronta?(seguro, assunto) }

    Carteira::Coberturas.pedir(seguro, agora: true) unless Carteira::Coberturas.lendo?(seguro) || Carteira::Coberturas.desistiu?(seguro)
  end

  # Quem guardou o PDF o tirou antes de o agente falar.
  def pdf_desfeito?
    EQUIPE::DO_PDF.include?(dados['motivo']) && apolice.present? && !apolice.pdf.attached?
  end

  # O PDF lido agora também precisa da equipe. O seguro sem PDF fica com o agente, que sabe de qual deles o cliente fala.
  def o_que_falta_no_pdf
    motivo = apolice && EQUIPE.motivo_do_pdf(apolice, assuntos)
    motivo unless motivo == EQUIPE::SEM_PDF
  end

  def apolice = dados['apolice'] && Carteira::Apolice.find_by(id: dados['apolice'], account_id: @conversa.account_id)

  # -> nil
  def fim
    seguir(EQUIPE::RESPONDIDO)
    nil
  end

  # O cliente pode ter escrito neste instante, antes de haver quem o esperasse. -> quanto esperar, ou nil.
  def esperar_o_cliente(**novos)
    ESPERA if seguir(EQUIPE::ESPERANDO, volta: nil, **novos) && !EQUIPE.fora_do_prazo?(@conversa)
  end

  # A conversa que o agente recebeu de volta e não respondeu é de quem estava com ela, mesmo que ele tenha anotado outro motivo.
  # fala: a resposta que o canal não entregou. -> nil, ou quanto esperar.
  def falhou(**novos)
    return if @conversa.nil?

    @conversa.with_lock { EQUIPE::Devolver.new(@conversa, @registro).voltar_para_a_equipe }
    return esperar_o_cliente(**novos) if dados['aplicado'] && EQUIPE.fora_do_prazo?(@conversa)

    seguir(EQUIPE::FALHOU, volta: nil, **novos)
    nil
  end
end
