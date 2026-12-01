class Api::V1::Accounts::Autonomia::Agents::PlaygroundController < Api::V1::Accounts::Autonomia::BaseController
  # Herda BaseController: gate de feature flag (404 com flag off) + check_autonomia_permission +
  # agents_scope (isolamento por conta). Sandbox puro: nada é persistido, não há conversa/inbox real.
  include DeferInteractiveAi

  before_action :fetch_agent

  # POST .../agents/:id/test -> Playground (Testar)
  # images: data-urls de fotos. documents: [{ name, data_url }] de PDFs, ate 2 e 5 MB no total.
  # Ambos sao do turno: Redis temporario, sem ActiveStorage, fontes ou embeddings.
  # PDFs sao lidos no worker, sem OCR, com teto de 20 paginas e texto limitado.
  # #1427 — na Fase 2 (fora da cotação) a foto do teste passa pelas conferências do material (FotoConferida): a recusada
  # responde 422 com o motivo, em vez de sumir calada. A foto vale só neste turno: não vira conversa, mensagem, anexo nem
  # material. Ela não é apagada na hora: fica no pedido temporário (Crm::Ai::InteractiveRequest, no Redis, até 30 min) e
  # não vai ao log do Rails (`images` no filter_parameters) nem ao Sentry (`images` no SentryHttpAuthScrubber).
  def test
    return render_unprocessable('message_required') if message_param.blank?

    fotos = Autonomia::Agents::FotosDoTeste.new(params[:images]) if conferir_fotos?
    return render json: { error: fotos.recusa, code: 'foto_recusada' }, status: :unprocessable_entity if fotos&.recusa

    documentos = Autonomia::Agents::DocumentosDoTeste.new(params[:documents])
    return render json: { error: documentos.recusa, code: documentos.error }, status: :unprocessable_entity if documentos.recusa

    defer_interactive_ai('agent_test', {
                           agent_id: @agent.id, message: message_param, history: history_param,
                           images: fotos ? fotos.data_urls : images_param,
                           documents: documentos.files
                         })
  end

  # POST .../agents/:id/suggest -> Copilot (rascunho ao atendente; sempre devolve reply)
  def suggest
    return render_unprocessable('message_required') if message_param.blank?

    defer_interactive_ai('agent_suggest', { agent_id: @agent.id, message: message_param, history: history_param })
  end

  private

  # Testar é leitura: "Ver" inclui testar o agente no playground (#452).
  def check_autonomia_permission
    check_permission_granted!('autonomia_view')
  end

  def fetch_agent
    @agent = agents_scope.find(params[:id])
    @agent.instrucao_do_sistema # Preserva o 422 de configuração incompleta antes de enfileirar.
  end

  # A Lia (instrução mantida) e as contas fora da Fase 2 ficam como na main (#1944 leva a conferência a elas).
  def conferir_fotos?
    Autonomia::Agents::Fase2.ligada?(Current.account) && !@agent.instrucao_mantida?
  end

  def message_param
    params.require(:message).to_s
  end

  # history opcional: array de [{ role, content }]; saneado no PromptBuilder. Itens em branco caem.
  def history_param
    Array(params[:history]).filter_map do |h|
      next if h.blank?

      { role: h[:role].to_s, content: h[:content].to_s }
    end
  end

  # MULTIMODAL: data-urls de imagem anexadas à mensagem atual. Validação é AUTORIDADE no BE (o FE só
  # avisa): só data:image/<allowlist>;base64,<payload>, ≤MAX_IMAGE_BYTES decodificado, ≤MAX_IMAGES.
  # Itens inválidos são DESCARTADOS (não derrubam o request — o turno segue com o texto). NUNCA loga o
  # conteúdo da imagem.
  def images_param
    Array(params[:images])
      .filter_map { |raw| valid_image_data_url(raw.to_s) }
      .first(Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE)
  end

  IMAGE_DATA_URL_RE = %r{\Adata:(?<type>image/[a-z+]+);base64,(?<data>[A-Za-z0-9+/=\s]+)\z}

  def valid_image_data_url(raw)
    match = IMAGE_DATA_URL_RE.match(raw)
    return nil if match.nil?
    return nil unless Autonomia::Agents::Config::IMAGE_CONTENT_TYPES.include?(match[:type])

    payload = match[:data].gsub(/\s+/, '')
    decoded = Base64.strict_decode64(payload)
    return nil if decoded.bytesize > Autonomia::Agents::Config::MAX_IMAGE_BYTES

    "data:#{match[:type]};base64,#{payload}"
  rescue ArgumentError
    nil # base64 inválido — descarta a imagem, mantém o turno.
  end
end
