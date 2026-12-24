# O que a faixa da conversa mostra agora (#4148), ou nil.
#
#   { evento:, motivo:, estado: 'pedindo' | 'lendo' | 'pronto' | 'esperando' | 'falhou' | 'falta',
#     seguro: { tipo:, ramoOriginal:, seguradora:, bem: }, apoliceId:, segurado:, outroNome:, outroDocumento:, podeDesfazer:, faltam: [...], naoLeu:,
#     podeGuardar:, pdf:, foraDoPrazo:, porModelo:, chamado:, pergunta: }
#
# pergunta: o que o cliente perguntou, quando é a pessoa que vai responder ('falhou' e 'falta').
# foraDoPrazo: passou o prazo do canal, e o agente só responde quando o cliente escrever. porModelo: no WhatsApp oficial, um modelo de
# mensagem o chama de volta. chamado: a equipe já mandou um.
#
# A pergunta aparece só quando ela serve: a conversa está na mão da equipe, ninguém respondeu o cliente depois da pergunta e o motivo ainda
# é verdade. Nunca leva o CPF.
class Carteira::ComAEquipe::Estado
  EQUIPE = Carteira::ComAEquipe

  attr_reader :registro

  def initialize(conversa, registro = EQUIPE.ultimo(conversa))
    @conversa = conversa
    @registro = registro
    @dados = @registro&.metadata.to_h
  end

  def call
    return unless aparece?

    { evento: @registro.id, motivo: motivo, estado: estado, seguro: seguro, apoliceId: apolice&.id, segurado: segurado,
      outroNome: outro_nome?, outroDocumento: outro_documento?, podeDesfazer: pode_desfazer?, faltam: faltam, naoLeu: @dados['nao_leu'] == true,
      podeGuardar: le_pdf?, pdf: pdf, foraDoPrazo: fora_do_prazo?, porModelo: @conversa.inbox.whatsapp?,
      chamado: EQUIPE.chamado?(@conversa, @registro), pergunta: pergunta }
  end

  def motivo = @dados['motivo']

  def passo = @dados['passo']

  # O que ficou no meio do caminho (o job morreu) é oferecido de novo.
  def estado
    return passo unless a_caminho?
    return EQUIPE::FALHOU if parou?
    return EQUIPE::LENDO if lendo?

    fora_do_prazo? ? EQUIPE::ESPERANDO : EQUIPE::PRONTO
  end

  def pergunta = (EQUIPE::Pergunta.new(@registro).texto if [EQUIPE::FALHOU, EQUIPE::FALTA].include?(estado))

  # Ainda é verdade que falta alguém resolver isto.
  def vale?
    case motivo
    when EQUIPE::QUEM then sem_seguro? && !reconhecido.confirmado_depois_de?(@registro.created_at)
    when EQUIPE::SEM_SEGURO then sem_seguro? && le_pdf?
    when EQUIPE::CONFERIR, EQUIPE::FALTA_DADO then item.present? || a_conferir?
    else EQUIPE.falta_no_pdf?(motivo, apolice)
    end
  end

  def apolice
    return @apolice if defined?(@apolice)

    @apolice = @dados['apolice'] && Carteira::Apolice.find_by(id: @dados['apolice'], account_id: @conversa.account_id)
  end

  # O PDF lido, enquanto não vira seguro.
  def item
    return @item if defined?(@item)

    @item = @dados['leitura'] && Carteira::DeFora.item_da(@conversa.contact, @dados['leitura'])
  end

  # O arquivo que a pessoa vai conferir (PDF_NAO_CONFIRMADO).
  def pdf = (apolice&.pdf&.blob_id if motivo == EQUIPE::PDF_NAO_CONFIRMADO)

  # APLICANDO já mudou o que tinha de mudar.
  def pode_desfazer?
    return false if @dados['volta'].blank? || @dados['aplicado'] == true

    passo == EQUIPE::PEDINDO || ([EQUIPE::LENDO, EQUIPE::PRONTO].include?(passo) && !parou?)
  end

  # Espera a equipe, e ninguém respondeu o cliente.
  def aberta? = !acabou? && com_a_equipe?

  private

  # O que parou no meio aparece mesmo com a conversa na mão do agente: é ali que alguém volta a cuidar dela.
  def aparece?
    return false if acabou?
    return true if a_caminho?

    com_a_equipe? && (passo != EQUIPE::PEDINDO || vale?)
  end

  def acabou?
    @registro.nil? || [EQUIPE::PASSOU, EQUIPE::RESPONDIDO].include?(passo) || @conversa.resolved? ||
      EQUIPE.pessoa_respondeu?(@conversa, @registro) || EQUIPE.outro_numero?(@conversa, @registro) || respondeu_e_parou?
  end

  # A resposta que falhou e foi reenviada pela conversa também chegou.
  def respondeu_e_parou?
    parado = a_caminho? ? parou? || passo == EQUIPE::ESPERANDO : passo == EQUIPE::FALHOU
    parado && Carteira::ComAEquipe::Evento.new(@registro).respondeu?(@conversa)
  end

  def a_caminho? = [*EQUIPE::EM_ANDAMENTO, EQUIPE::ESPERANDO].include?(passo)

  def lendo?
    return passo == EQUIPE::LENDO unless [EQUIPE::PRONTO, EQUIPE::APLICANDO].include?(passo) && apolice

    EQUIPE.lendo?(apolice, Array(@dados['assuntos']))
  end

  def fora_do_prazo?
    return @fora_do_prazo if defined?(@fora_do_prazo)

    @fora_do_prazo = EQUIPE.fora_do_prazo?(@conversa)
  end

  def sem_seguro? = reconhecido.atuais.none?

  # Com o agente que só avisa (`agente_so_informa`), a conversa segue no nome dele: o aviso é o sinal.
  def com_a_equipe?
    @conversa.assignee_id.present? || @conversa.awaiting_person? ||
      Autonomia::Agents::AgentEvent.avisou_que_chama_alguem.where(conversation_id: @conversa.id).exists?(['id > ?', origem])
  end

  # Sem a leitura de PDF na conta, não há como guardar o seguro daqui.
  def le_pdf? = Carteira::Leitor::Liberado.para?(@conversa.account)

  def origem = @dados['origem'] || @registro.id

  # A espera pelo cliente não tem prazo: ele conta de quando ele volta a escrever.
  def parou?
    return @registro.created_at < EQUIPE::TETO.ago unless passo == EQUIPE::ESPERANDO

    !fora_do_prazo? && @conversa.messages.incoming.maximum(:created_at).to_i < EQUIPE::TETO.ago.to_i
  end

  def reconhecido = @reconhecido ||= Carteira::ComAEquipe::Reconhecido.new(@conversa)

  def a_conferir? = apolice.present? && reconhecido.a_conferir.exists?(id: apolice.id)

  def lido = @lido ||= item && Carteira::ComAEquipe::SeguroLido.new(@conversa, item)

  def seguro
    return if [EQUIPE::QUEM, EQUIPE::SEM_SEGURO].include?(motivo) && apolice.nil? && item.nil?
    return EQUIPE.do_seguro(apolice) if apolice
    return if lido.nil? || lido.certo('tipo').nil?

    { tipo: lido.certo('tipo'), ramoOriginal: lido.certo('ramo_original'), seguradora: lido.certo('seguradora'), bem: lido.certo('bem') }
  end

  # Em nome de quem o seguro está: o PDF, enquanto o que foi lido dele está guardado. Sem isso a pessoa vê o seguro antes de responder.
  def segurado
    return unless motivo == EQUIPE::CONFERIR
    return lido&.certo('segurado_nome') unless apolice

    do_lote = Carteira::LeituraItem.where(account_id: @conversa.account_id, apolice_id: apolice.id, estado: 'trazido').order(:id).last
    do_lote && Carteira::ItemLido.new(do_lote).certo('segurado_nome')
  end

  def outro_nome?
    nome = segurado
    nome.present? && !Carteira::NomeDoSegurado.combina?(@conversa.contact.name, nome)
  end

  # O CPF do seguro não é o deste cliente. O número não vai para a tela.
  def outro_documento?
    return false unless motivo == EQUIPE::CONFERIR
    return lido&.outro_documento? == true unless apolice

    dela = reconhecido.documento_da_pessoa
    apolice.dono_documento.present? && dela.present? && apolice.dono_documento != dela
  end

  def faltam = motivo == EQUIPE::FALTA_DADO && passo == EQUIPE::PEDINDO && lido ? lido.faltam : []
end
