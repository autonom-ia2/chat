class Api::V1::Accounts::Autonomia::Agents::SourcesController < Api::V1::Accounts::Autonomia::BaseController
  before_action :fetch_agent
  before_action :recusar_base_do_contratado, only: %i[create destroy resync]
  before_action :fetch_source, only: [:destroy, :resync]

  def index
    @sources = @agent.sources.da_agente.with_attached_file.order(created_at: :desc)
  end

  def create
    kind = resolved_kind
    return render_unprocessable(I18n.t('autonomia.source.invalid_kind')) if kind.nil?

    recusa = recusa_do_envio(kind)
    return render_unprocessable(recusa) if recusa

    @source = gravar_dentro_do_teto(kind)
    return render_unprocessable(limite_atingido) if @source.nil?

    # GAP (A) — pipeline por `kind`. knowledge segue o caminho ATUAL (ingest → embed → revisora).
    # media é caminho NOVO: NÃO enfileira IngestJob (sem embed/revisora); só armazena e marca ready.
    if @source.kind_media?
      @source.mark_media_ready!
    else
      Autonomia::Agents::Knowledge::IngestJob.perform_later(@source.id)
    end
    render :show, status: :created
  end

  # Excluir material: remove a fonte + seus trechos (knowledge_entries dependent: :delete_all) e
  # revalida a confiança geral da base (MAPA DE TEMAS/knowledge_confidence/knowledge_summary), pois
  # o conteúdo aprovado restante mudou. Best-effort assíncrono — a exclusão responde já.
  def destroy
    agent = @source.agent
    @source.destroy!
    Autonomia::Agents::Knowledge::RecomputeOverallJob.perform_later(agent.id)
    head :no_content
  end

  # Re-sincroniza a fonte: novo IngestJob gera novo sync_token que supersede qualquer ingestão em
  # andamento (jobs velhos viram no-op pelo token-guard do model).
  def resync
    # #284 (2b) — a fonte sintética "FAQ aprovadas" não tem arquivo para reprocessar.
    return render_unprocessable(I18n.t('autonomia.faq.resync_not_allowed')) if Autonomia::Agents::Faq::KnowledgeWriter.faq_source?(@source)
    # #1426 (revisão adversarial) — na Fase 2, nada de ler de novo o que ainda está sendo lido: a leitura nova não para o OCR
    # da anterior. Parado além do teto da releitura (o worker caiu) pode.
    return render_unprocessable(I18n.t('autonomia.source.lendo_ainda')) if lendo_na_fase2?

    # #1426 — a foto relida passa pelas mesmas recusas da chegada (sem a parte do upload, que já está guardado).
    recusa = foto?(@source.source_type) && recusa_da_foto_no_agente(@source.kind)
    return render_unprocessable(I18n.t("autonomia.source.#{recusa}")) if recusa

    preferir_no_site(@source)
    Autonomia::Agents::Knowledge::IngestJob.perform_later(@source.id)
    render :show, status: :accepted
  end

  private

  # #3211: a base do agente contratado é a semeada ao contratar; a conta não envia, apaga nem relê material.
  def recusar_base_do_contratado
    render_unprocessable(I18n.t('autonomia.agents.base_do_contratado')) if @agent.contratado?
  end

  # A Lia (instrução mantida) fica como na main: relê a qualquer momento.
  def lendo_na_fase2?
    Autonomia::Agents::Fase2.ligada?(Current.account) && !@source.agent&.instrucao_mantida? && @source.lendo_agora?
  end

  # #1426 (revisão adversarial) — a conferência do teto e a gravação correm sob a trava da linha do agente, como na foto
  # da criação (FotosDaCriacao): dois envios ao mesmo tempo não passam do teto. O job vai fora da trava. nil = teto.
  def gravar_dentro_do_teto(kind)
    @agent.with_lock do
      next if knowledge_limit_reached?(kind)

      source = @agent.sources.new(source_params)
      source.account = Current.account
      source.kind = kind
      attach_file(source)
      continuar_arquivo(source)
      comecar_site(source)
      source.save!
      source
    end
  end

  # #3543 — o site lido inteiro nasce com a lista vazia (a tela já mostra o domínio no "Lendo…") e, no "Ler as que
  # faltaram", com o site de origem (`source[continua_de]`, só um site deste agente).
  def comecar_site(source)
    return unless site_todo?(source)

    origem = @agent.sources.da_agente.find_by(id: params.dig(:source, :continua_de), source_type: 'link')
    source.metadata = source.metadata.to_h.merge('site' => { 'lidas' => [], 'continua_de' => origem&.id }.compact)
  end

  # #3540 — "Mandar o resto em outro arquivo": o arquivo novo continua um material deste agente lido em parte
  # (`source[continua_de]`), e o cartão do que ficou de fora daquele sai (Material::Problemas#paginas_de_fora).
  def continuar_arquivo(source)
    id = params.dig(:source, :continua_de)
    return if id.blank? || params[:file].blank?

    origem = @agent.sources.da_agente.find_by(id: id)
    source.metadata = source.metadata.to_h.merge(Autonomia::Agents::Source::CONTINUA_DE => origem.id) if origem
  end

  # #3540 — o "Mandar o resto" com o mesmo arquivo seria lido até o mesmo ponto, e o aviso voltaria no arquivo novo. A
  # conta é a mesma do ActiveStorage (Blob#checksum), feita no arquivo já em disco. Devolve o material de antes, para o
  # aviso falar em slides, páginas ou parte.
  def mesmo_arquivo
    id = params.dig(:source, :continua_de)
    return if id.blank? || params[:file].blank?

    origem = @agent.sources.da_agente.find_by(id: id)
    origem if origem&.file&.attached? &&
              ActiveStorage.checksum_implementation.file(params[:file].tempfile.path).base64digest == origem.file.blob.checksum
  end

  MESMO_ARQUIVO = { 'pptx' => 'mesmo_arquivo_slides', 'pdf' => 'mesmo_arquivo_paginas' }.freeze

  # #3543 — "Usar só a página que colei" (so_a_colada=true) e "Ler o site todo" (false) ficam no site para a leitura; o
  # "Ler de novo" da pessoa nunca é a nova tentativa sozinha (Processors::Site::TENTATIVA_SOZINHA).
  def preferir_no_site(source)
    return unless site_todo?(source)

    site = source.metadata.to_h['site'].to_h.except(Autonomia::Agents::Knowledge::Processors::Site::TENTATIVA_SOZINHA)
    site['so_a_colada'] = ActiveModel::Type::Boolean.new.cast(params[:so_a_colada]) if params.key?(:so_a_colada)
    source.update_columns(metadata: source.metadata.to_h.merge('site' => site)) # rubocop:disable Rails/SkipsModelValidations
  end

  def site_todo?(source)
    Autonomia::Agents::Knowledge::Processors::Site.aplica?(source)
  end

  # Anexa o arquivo (quando há) e popula metadata visível (byte_size/mime) a partir do upload.
  def attach_file(source)
    file = params[:file]
    return if file.blank?

    source.file.attach(file)
    source.byte_size = file.size if file.respond_to?(:size)
    source.mime = file.content_type if file.respond_to?(:content_type)
  end

  # GAP (A) — aceita `kind` em `source[:kind]` OU `descriptor[:kind]` (o FE manda no descriptor do
  # upload). Default conservador `knowledge` (caminho atual, inalterado). Retorna o valor válido OU
  # nil quando vier fora do vocabulário do enum (o create responde 422, em vez do ArgumentError 500
  # do enum setter com valor inválido).
  def resolved_kind
    raw = (params.dig(:source, :kind).presence ||
           params.dig(:descriptor, :kind).presence ||
           params[:kind].presence ||
           'knowledge').to_s
    Autonomia::Agents::Source.kinds.key?(raw) ? raw : nil
  end

  # A mensagem de recusa do envio, ou nil: arquivo que não é upload ou foto recusada. O teto da base é conferido depois,
  # sob a trava (gravar_dentro_do_teto).
  def recusa_do_envio(kind)
    return I18n.t('autonomia.source.file_invalid') unless arquivo_enviado_ou_nenhum?

    mesmo = mesmo_arquivo
    return I18n.t("autonomia.source.#{MESMO_ARQUIVO.fetch(mesmo.source_type.to_s, 'mesmo_arquivo')}") if mesmo

    recusa = recusa_da_foto(kind)
    I18n.t("autonomia.source.#{recusa}") if recusa
  end

  def limite_atingido
    I18n.t('autonomia.source.limit_reached', limit: Autonomia::Agents::Source::MAX_KNOWLEDGE_SOURCES)
  end

  # Teto só para CONHECIMENTO (mídia de envio tem pipeline próprio, sem limite). Conta as fontes
  # knowledge já existentes do agente; ao atingir o teto, o create responde 422 (o FE já desabilita
  # o dropzone, isto é a defesa de servidor).
  def knowledge_limit_reached?(kind)
    kind == 'knowledge' &&
      @agent.sources.da_agente.knowledge_sources.count >= Autonomia::Agents::Source::MAX_KNOWLEDGE_SOURCES
  end

  # #1426 (revisão adversarial) — o arquivo vem só como upload. Um texto em `file` seria lido pelo ActiveStorage como
  # signed_id e anexaria um blob que já existe, inclusive de outra conta. A tela sempre manda o arquivo.
  def arquivo_enviado_ou_nenhum?
    params[:file].blank? || params[:file].is_a?(ActionDispatch::Http::UploadedFile)
  end

  # #1426 — a foto como material (tipo `foto`, lida por OCR e revisada): só na Fase 2, só no que o agente sabe, nunca na
  # Lia (instrução mantida pela Autonom.ia) e só uma imagem de verdade, conferida pelos BYTES (FotoConferida), nunca pelo
  # tipo que o cliente declarou. Devolve a chave i18n da recusa, ou nil.
  def recusa_da_foto(kind)
    return unless foto?(source_params[:source_type])

    recusa = recusa_da_foto_no_agente(kind)
    return recusa if recusa
    return 'foto_sem_arquivo' if params[:file].blank?

    problema = foto_conferida(params[:file])
    "foto_#{problema}" if problema
  end

  # As recusas da foto que não dependem do arquivo: valem na chegada e na releitura.
  def recusa_da_foto_no_agente(kind)
    return 'foto_fora_da_fase2' unless fase2?
    return 'foto_so_no_que_sabe' unless kind.to_s == 'knowledge'

    'foto_agente_de_cotacao' if @agent.instrucao_mantida?
  end

  def foto_conferida(arquivo)
    return :tamanho if arquivo.size > Autonomia::Agents::Config::MAX_IMAGE_BYTES

    arquivo.tempfile.rewind
    Autonomia::Agents::Knowledge::FotoConferida.problema(arquivo.tempfile.read)
  ensure
    arquivo.tempfile.rewind
  end

  def foto?(source_type)
    source_type == Autonomia::Agents::Source::FOTO
  end

  def fase2?
    Autonomia::Agents::Fase2.ligada?(Current.account)
  end

  def fetch_agent
    @agent = agents_scope.find(params[:agent_id])
  end

  def fetch_source
    @source = @agent.sources.da_agente.find(params[:id])
  end

  def source_params
    params.require(:source).permit(:source_type, :reference, :external_link)
  end
end
