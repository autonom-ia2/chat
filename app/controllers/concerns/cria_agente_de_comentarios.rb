# Criar, a partir de um post ou anúncio, o agente que só responde comentários (#3306). As rotas são do cuidado do alvo
# (SeusPostsCuidadoController e Crm::MetaAdsCuidadoController), com as guardas dele: as flags, a chave de mudar, o alvo ser da
# conta e a pessoa ver a caixa. Some a de criar agente: administrador ou `autonomia_manage`, e os agentes ligados na conta.
#
# POST …/cuidado/agente/ensaio  texto, assunto_proibido, perguntas[], arquivo → { status: 'ready', do_post, exemplos,
#      arquivo_lido }: como ele responderia (Ensaio), sem gravar nada. O que não está pronto é 422 com o código.
# POST …/cuidado/agente         nome, texto, arquivo, ligar, assunto_proibido → 201 { agente: { id, name }, ligou }. Com
#      `ligar`, o post já fica com ele, só no comentário (CriarAgente: tudo ou nada).
#
# Quem inclui tem `ensure_manage`, `painel`, `fonte`, `audit_care!`, `render_error_code` e recusa com Painel::Error.
module CriaAgenteDeComentarios
  extend ActiveSupport::Concern

  ARQUIVO = Crm::MetaAds::ComentariosIa::CriarAgente

  included do
    before_action :ensure_pode_criar_agente, only: [:ensaiar_agente, :criar_agente]
  end

  def ensaiar_agente
    arquivo = arquivo_do_agente
    lido = arquivo && ARQUIVO.texto(arquivo)
    resultado = Crm::MetaAds::ComentariosIa::Ensaio.new(fonte: fonte, agente: novo_agente, material: lido, perguntas: perguntas,
                                                        assunto_proibido: do_agente(:assunto_proibido)).call
    return render_error_code(resultado[:status]) unless resultado[:status] == 'ready'

    render json: resultado.merge(arquivo_lido: arquivo.nil? || lido.present?)
  end

  def criar_agente
    ligar = ActiveModel::Type::Boolean.new.cast(params[:ligar]) == true
    agente = Crm::MetaAds::ComentariosIa::CriarAgente.new(agente: novo_agente, arquivo: arquivo_do_agente)
                                                     .call(painel: (painel if ligar), assunto_proibido: do_agente(:assunto_proibido))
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

  # O mesmo no ensaio e na criação, para a resposta que a pessoa viu ser a que vai sair. Como o agente escrito à mão
  # (AgentsController): a instrução é do dono e o andaime é o do modo manual.
  def novo_agente
    papel = { 'papel' => Autonomia::Agents::Agent::PAPEL_COMENTARIOS,
              'base' => Autonomia::Agents::PromptParts::SegmentoDoAgente.marca(Current.account) }.compact
    Autonomia::Agents::Agent.new(
      account: Current.account, created_by: Current.user, name: do_agente(:nome).strip, agent_type: 'custom', mode: :manual,
      actuation: :external, status: :active, enabled: true, instruction: do_agente(:texto).strip.presence, config: papel,
      scaffold: Api::V1::Accounts::Autonomia::AgentsController::MANUAL_SCAFFOLD
    )
  end

  def agente_params
    @agente_params ||= params.permit(:nome, :texto, :assunto_proibido, perguntas: [])
  end

  # Só texto, como no cuidado: o que chegou e os strong params tiraram veio na forma errada.
  def do_agente(campo)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, "invalid_#{campo}" if params.key?(campo) && !agente_params.key?(campo)

    agente_params[campo].to_s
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
    ARQUIVO::TIPOS.include?(ARQUIVO.tipo(arquivo)) && arquivo.size <= Autonomia::Agents::Source::MAX_FILE_BYTES
  end
end
