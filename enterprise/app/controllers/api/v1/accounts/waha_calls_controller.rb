# Ligações de voz da caixa WAHA atendidas pelo painel (#3502): atender, recusar, desligar, senha nova do áudio, a
# ligação em curso de quem recarregou a página, e a chave da caixa (aba Ligações). #3509: ligar para o cliente
# (`create`; #3564: `desistir`, o cancelamento antes de ligar), se dá para ligar numa conversa ou para um contato
# (`destino`) e o limite opcional da caixa (`limite`). Mesmos códigos do
# WhatsappCallsController: 409 para "já atendida" e "já terminou", 422 para o motor que não aceitou (e, com
# `unknown_state`, para o motor que não respondeu a tempo nem disse depois se atendeu).
# Espera e passagem (#3512) ficam no Concerns::EsperaDaLigacao; a música de espera da caixa, aqui.
class Api::V1::Accounts::WahaCallsController < Api::V1::Accounts::BaseController
  include Api::V1::Accounts::Concerns::EsperaDaLigacao

  # O `ref` é um uuid do navegador (36 caracteres); maior que isto, a marca do cancelamento não é gravada.
  TAMANHO_DO_REF = 64

  before_action :exigir_a_flag
  before_action :set_call, only: %i[accept reject terminate audio_token agente segurar_agente resumir avisar_admin] + ESPERA_E_PASSAGEM
  before_action :exigir_quem_fez, only: %i[accept reject terminate]
  before_action :set_inbox, only: %i[chave mudar_chave mudar_limite musica trocar_musica apagar_musica]
  before_action :exigir_quem_gerencia_a_caixa, only: %i[mudar_chave mudar_limite trocar_musica apagar_musica]

  rescue_from Voice::CallErrors::NotRinging, Voice::CallErrors::CallFailed, with: :render_call_error
  rescue_from Voice::CallErrors::AlreadyAccepted, with: :render_already_accepted
  rescue_from Voice::CallErrors::CallAlreadyEnded, with: :render_ended
  rescue_from Waha::Ligacoes::Atendimento::EstadoIncerto, with: :render_unknown_state
  rescue_from Waha::Ligacoes::Ligar::NaoLigou, with: :render_nao_ligou

  # Ligar para o cliente da conversa, pela caixa dela. `ref` (uuid do navegador) evita duas ligações num toque duplo.
  # `show?` é a regra de operar a conversa (a mesma do botão, canOperateConversation): quem só lê (conversation_view,
  # que passa por `view?`) é recusado.
  def create
    @conversa = Current.account.conversations.find_by!(display_id: params[:conversation_id])
    authorize @conversa, :show?
    render json: Waha::Ligacoes::Ligar.new(conversation: @conversa, agent: Current.user, ref: params.require(:ref)).ligar
  end

  # Cancelou no cartão antes de o servidor ligar (#3564): o pedido em andamento com este `ref` não chama o cliente.
  # A marca é só das ligações de quem cancelou.
  def desistir
    ref = params.require(:ref).to_s
    return head :unprocessable_entity if ref.length > TAMANHO_DO_REF

    Waha::Ligacoes::Ligar.desistir!(agent: Current.user, ref: ref)
    head :no_content
  end

  # Dá para ligar? Pela conversa (botão do topo) ou pelo contato (ficha: a conversa mais recente dele numa caixa que liga).
  def destino
    conversa = conversa_do_destino
    return render json: { pode_ligar: false } if conversa.nil?

    render json: { pode_ligar: true, conversation_id: conversa.display_id, inbox_id: conversa.inbox_id }
  end

  def accept
    render json: { audio_url: atendimento.atender, call: Waha::Ligacoes::Dados.de(@call) }
  end

  def reject
    atendimento.recusar
    head :ok
  end

  # `sem_resposta`: o cartão da ligação feita desistiu de esperar o cliente (#3509); a conversa diz "não atendeu".
  def terminate
    atendimento.desligar(sem_resposta: ActiveModel::Type::Boolean.new.cast(params[:sem_resposta]) == true)
    head :ok
  end

  def audio_token
    render json: { audio_url: atendimento.endereco_do_audio }
  end

  # "Deixar com Bia" (#3530): a agente de IA da conversa atende já, sem esperar os toques. 422 quando não há agente que
  # atenda esta ligação (desligada, sem "Atender ligações", sem a chave da conta ou parada) ou ela já parou de tocar.
  def agente
    decisao = Waha::Ligacoes::Ia::Decisao.new(@call)
    agente = decisao.quem_atende
    return render json: { error: 'no_agent' }, status: :unprocessable_entity if agente.nil? || @call.status != 'ringing' || !decisao.pode_prometer?

    Waha::Ligacoes::AgenteAtendeJob.perform_later(@call.id, agente.id, true)
    head :accepted
  end

  # "Vou atender no celular" (#3606, E1): a agente de IA espera a pessoa pegar o celular. `agente_ate` (epoch, s) é a
  # hora em que ela atende, para o cartão contar. 409 quando a ligação já parou de tocar ou a agente já foi chamada.
  def segurar_agente
    ate = Waha::Ligacoes::Ia::Decisao.new(@call).segurar!
    return render json: { error: 'not_ringing' }, status: :conflict if ate.nil?

    render json: { agente_ate: ate }
  end

  # #3508: "Tentar de novo" o resumo de uma ligação gravada (desistiu, ou a conta já pôs crédito na OpenAI). O que já
  # tem resumo, ou está sendo feito agora, não começa outro: a conta pagaria duas vezes.
  def resumir
    return head :unprocessable_entity unless Waha::Ligacoes::Gravacao::GUARDADAS.include?(Waha::Ligacoes::Gravacao.estado(@call))
    return head :conflict if Waha::Ligacoes::Resumo.feito_ou_fazendo?(@call)

    Waha::Ligacoes::Resumo.new(@call).marcar!(estado: 'fazendo')
    Waha::Ligacoes::ResumoJob.perform_later(@call.id)
    head :accepted
  end

  # #3530: a agente de IA não pôde atender (sem a chave da conta, sem crédito, chave recusada) e quem está na conversa
  # toca "Avisar {admin}": os administradores da conta recebem o pedido. Uma vez por ligação, com a marca no registro:
  # o segundo toque, de quem for, responde o mesmo sem avisar de novo. 422 na ligação em que a agente não ficou parada.
  def avisar_admin
    aviso = Waha::Ligacoes::AvisoAoAdmin.new(@call, Current.user)
    return render json: { error: 'nothing_to_report' }, status: :unprocessable_entity unless aviso.cabe?

    aviso.avisar!
    render json: { avisado: true }
  end

  # A ligação em curso de quem pediu (a página recarregou no meio dela), ou 204. Com a passagem que ele começou (#3599).
  # `tocando=1` (#3530): quem abre ou recarrega a página com uma ligação já tocando para ele recebe o toque, com a agente
  # de IA e a hora em que ela atende.
  def ativa
    return tocando_agora if params[:tocando].present?

    call = Current.account.calls.waha.where(accepted_by_agent_id: Current.user.id, status: 'in_progress').order(:id).last
    return head :no_content if call.nil?

    render json: Waha::Ligacoes::Dados.da_retomada(call, Current.user)
  end

  # Quem vê a caixa lê a chave; só quem gerencia as caixas muda (`pode_mudar`). `motivo` diz por que ainda não dá.
  def chave
    render json: dados_da_chave(pode_mudar: policy(@inbox).update?)
  end

  # O limite opcional de ligações feitas por dia (#3509): `limite_por_dia` nulo desliga.
  def mudar_limite
    valor = params[:limite_por_dia].presence&.to_i
    Waha::Ligacoes::Limite.new(@inbox).mudar!(valor)
    render json: dados_da_chave(pode_mudar: true)
  end

  def mudar_chave
    chave_da_caixa.mudar!(ActiveModel::Type::Boolean.new.cast(params[:ligada]) == true)
    render json: dados_da_chave(pode_mudar: true)
  rescue Waha::Ligacoes::Chave::Recusada => e
    Rails.logger.warn("[waha calls] chave da caixa #{@inbox.id} recusada: #{e.message}")
    render json: { error: 'not_changed' }, status: :unprocessable_entity
  end

  # A música de espera da caixa (#3512): a padrão, ou a própria que quem gerencia a caixa enviou.
  def musica
    render json: musica_da_caixa.dados.merge(pode_mudar: policy(@inbox).update?)
  end

  # `arquivo`: o WAV 16 kHz mono que o navegador preparou; `nome`: o nome do arquivo que a pessoa escolheu.
  def trocar_musica
    musica_da_caixa.trocar!(params.require(:arquivo), params[:nome].to_s)
    render json: musica_da_caixa.dados.merge(pode_mudar: true)
  rescue Waha::Ligacoes::Musica::Invalida => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue Waha::Ligacoes::Musica::Recusada
    render json: { error: 'envio' }, status: :unprocessable_entity
  end

  def apagar_musica
    musica_da_caixa.voltar_para_padrao!
    render json: musica_da_caixa.dados.merge(propria: false, nome: nil, duracao_segundos: nil, ouvir_url: nil, pode_mudar: true)
  rescue Waha::Ligacoes::Musica::Recusada
    render json: { error: 'envio' }, status: :unprocessable_entity
  end

  private

  def tocando_agora
    call = Waha::Ligacoes::Toque.tocando_para(Current.account, Current.user, pode_ver: ->(conversa) { policy(conversa).show? })
    call ? render(json: Waha::Ligacoes::Dados.de(call).merge(tocando_ha: (Time.current - call.created_at).to_i)) : head(:no_content)
  end

  def musica_da_caixa
    @musica_da_caixa ||= Waha::Ligacoes::Musica.new(@inbox)
  end

  def dados_da_chave(pode_mudar:)
    limite = Waha::Ligacoes::Limite.new(@inbox)
    { disponivel: chave_da_caixa.disponivel?, motivo: chave_da_caixa.motivo, ligada: chave_da_caixa.ligada?, pode_mudar: pode_mudar,
      liga: Waha::Ligacoes::Motor.new(@inbox).liga?, limite_por_dia: limite.por_dia, feitas_hoje: limite.feitas_hoje }
  end

  def conversa_do_destino
    candidatas = if params[:conversation_id].present?
                   Current.account.conversations.where(display_id: params[:conversation_id])
                 else
                   Current.account.conversations.where(contact_id: params.require(:contact_id)).reorder(last_activity_at: :desc).limit(10)
                 end
    candidatas.includes(:inbox, :contact, :contact_inbox).find do |conversa|
      policy(conversa).show? && Waha::Ligacoes::Ligar.disponivel?(conversa)
    end
  end

  def atendimento
    @atendimento ||= Waha::Ligacoes::Atendimento.new(call: @call, agent: Current.user)
  end

  def chave_da_caixa
    @chave_da_caixa ||= Waha::Ligacoes::Chave.new(@inbox)
  end

  # Conta sem a flag ligacoes_no_painel: as rotas não existem para ela.
  def exigir_a_flag
    head :not_found unless Current.account.feature_enabled?(Waha::Ligacoes::Chave::FLAG)
  end

  def set_call
    @call = Current.account.calls.waha.find(params[:id])
    authorize @call.conversation, :show?
  end

  # A ligação feita (#3509) é de quem ligou: só ele, ou o administrador da conta, atende, recusa ou desliga.
  def exigir_quem_fez
    return unless @call.outgoing?
    return if @call.accepted_by_agent_id == Current.user.id || Current.account_user&.administrator?

    raise Pundit::NotAuthorizedError, 'Only the agent who placed the call'
  end

  def set_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :show?
  end

  def exigir_quem_gerencia_a_caixa
    authorize @inbox, :update?
  end

  def render_call_error(error)
    render_could_not_create_error(error.message)
  end

  # Quem atendeu, ou quem está atendendo agora (o motor ainda não respondeu).
  def render_already_accepted
    @call.reload
    nome = @call.accepted_by_agent&.available_name || @call.meta.to_h.dig(Waha::Ligacoes::Atendimento::RESERVA, 'nome')
    render json: { error: 'already_accepted', accepted_by_agent_name: nome }, status: :conflict
  end

  def render_unknown_state
    render json: { error: 'unknown_state' }, status: :unprocessable_entity
  end

  # O cliente não foi chamado. Com a caixa desconectada, diz como esta pessoa reconecta ou a quem pedir (#3326).
  def render_nao_ligou(erro)
    corpo = { error: erro.motivo }
    corpo.merge!(quem_reconecta) if erro.motivo == 'caixa_desconectada'
    # Já em ligação: qual, para o cartão levar até ela ("Abrir a ligação"), com a passagem que esta pessoa começou.
    # A outra é sempre de quem pediu (Ligar#outra_em_curso). Current.user não serve: o rescue_from roda depois do
    # `Current.reset` do handle_with_exception.
    corpo[:outra] = Waha::Ligacoes::Dados.da_retomada(erro.ligacao, erro.ligacao.accepted_by_agent) if erro.ligacao
    render json: corpo, status: :unprocessable_entity
  end

  def quem_reconecta
    quem = Waha::Conexoes::QuemReconecta.new(@conversa.inbox)
    caminho = quem.caminho(Current.user, Current.account_user)
    { reconnect_via: caminho, ask_names: caminho ? [] : quem.a_quem_pedir, inbox_id: @conversa.inbox_id }
  end

  def render_ended
    render json: { error: 'already_ended' }, status: :conflict
  end
end
