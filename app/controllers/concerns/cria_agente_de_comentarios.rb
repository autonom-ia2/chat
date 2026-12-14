# Criar, a partir de um post ou anúncio, o agente que só responde comentários (#3306). As rotas são do cuidado do alvo
# (SeusPostsCuidadoController e Crm::MetaAdsCuidadoController), com as guardas dele: as flags, a chave de mudar, o alvo ser da
# conta e a pessoa ver a caixa. Some a de criar agente: administrador ou `autonomia_manage`, e os agentes ligados na conta.
#
# POST …/cuidado/agente/ensaio  texto, assunto_proibido, perguntas[], arquivo → 202 com poll_url (EnsaioNaFila): { status,
#      do_post, exemplos, arquivo_lido, assunto_proibido }, como ele responderia, sem gravar nada. `status` diferente de
#      'ready' é o motivo de não haver exemplos. Sem `assunto_proibido`, nas duas rotas, vale o que o dono já escreveu.
# POST …/cuidado/agente         nome, texto, arquivo, ligar, assunto_proibido → 201 { agente: { id, name }, ligou }. Com
#      `ligar`, o post já fica com ele, só no comentário (CriarAgente: tudo ou nada).
#
# Quem inclui tem `ensure_manage`, `painel`, `fonte`, `alvo` e `audit_care!`, e recusa com Painel::Error.
module CriaAgenteDeComentarios
  extend ActiveSupport::Concern
  include DeferInteractiveAi

  CRIAR = Crm::MetaAds::ComentariosIa::CriarAgente

  included do
    before_action :ensure_pode_criar_agente, only: [:ensaiar_agente, :criar_agente]
  end

  def ensaiar_agente
    arquivo = arquivo_do_agente
    lido = arquivo && CRIAR.texto(arquivo, Current.account)
    defer_interactive_ai(Crm::MetaAds::ComentariosIa::EnsaioNaFila::OPERACAO,
                         { alvo: alvo, inbox_ids: fonte.redes.values.pluck(:inbox_id), texto: do_agente(:texto), material: lido,
                           arquivo_lido: arquivo.nil? || lido.present?, perguntas: perguntas,
                           assunto_proibido: assunto_proibido || painel.cuidado&.assunto_proibido.to_s })
  end

  def criar_agente
    ligar = ActiveModel::Type::Boolean.new.cast(params[:ligar]) == true
    agente = CRIAR.montar(account: Current.account, user: Current.user, nome: do_agente(:nome), texto: do_agente(:texto))
    CRIAR.new(agente: agente, arquivo: arquivo_do_agente).call(painel: (painel if ligar), assunto_proibido: assunto_proibido)
    audit_care!('save') if ligar
    render json: { agente: { id: agente.id, name: agente.name }, ligou: ligar }, status: :created
  end

  private

  # A chave de mudar o cuidado é a do alvo (`ensure_manage` de quem inclui); a de criar agente, a da área de Agentes.
  def ensure_pode_criar_agente
    return head :not_found unless Autonomia::Agents::Config.enabled?(Current.account)

    check_permission_granted!('autonomia_manage')
    ensure_manage
  end

  def agente_params
    @agente_params ||= params.permit(:nome, :texto, :assunto_proibido, perguntas: [])
  end

  # Só texto, como no cuidado: o que chegou e os strong params tiraram veio na forma errada.
  def do_agente(campo)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, "invalid_#{campo}" if params.key?(campo) && !agente_params.key?(campo)

    agente_params[campo].to_s
  end

  # nil quando o campo não veio.
  def assunto_proibido
    do_agente(:assunto_proibido) if params.key?(:assunto_proibido)
  end

  def perguntas
    Array(agente_params[:perguntas]).grep(String).map { |pergunta| pergunta.strip.first(Crm::MetaAdsCommentCare::NOTE_LIMIT) }.compact_blank
  end

  # O arquivo vem só como upload: um texto em `arquivo` seria lido pelo ActiveStorage como o id de um blob que já existe.
  def arquivo_do_agente
    arquivo = params[:arquivo].presence
    return if arquivo.nil?
    return arquivo if arquivo.is_a?(ActionDispatch::Http::UploadedFile) && arquivo_aceito?(arquivo)

    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_file'
  end

  def arquivo_aceito?(arquivo)
    CRIAR::TIPOS.include?(CRIAR.tipo(arquivo)) && arquivo.size <= Autonomia::Agents::Source::MAX_FILE_BYTES
  end
end
