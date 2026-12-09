# Ligações de voz da caixa WAHA atendidas pelo painel (#3502): atender, recusar, desligar, senha nova do áudio, a
# ligação em curso de quem recarregou a página, e a chave da caixa (aba Ligações). Mesmos códigos do
# WhatsappCallsController: 409 para "já atendida" e "já terminou", 422 para o motor que não aceitou (e, com
# `unknown_state`, para o motor que não respondeu a tempo nem disse depois se atendeu).
# Espera e passagem (#3512) ficam no Concerns::EsperaDaLigacao; a música de espera da caixa, aqui.
class Api::V1::Accounts::WahaCallsController < Api::V1::Accounts::BaseController
  include Api::V1::Accounts::Concerns::EsperaDaLigacao

  before_action :exigir_a_flag
  before_action :set_call, only: %i[accept reject terminate audio_token resumir] + ESPERA_E_PASSAGEM
  before_action :set_inbox, only: %i[chave mudar_chave musica trocar_musica apagar_musica]
  before_action :exigir_quem_gerencia_a_caixa, only: %i[mudar_chave trocar_musica apagar_musica]

  rescue_from Voice::CallErrors::NotRinging, Voice::CallErrors::CallFailed, with: :render_call_error
  rescue_from Voice::CallErrors::AlreadyAccepted, with: :render_already_accepted
  rescue_from Voice::CallErrors::CallAlreadyEnded, with: :render_ended
  rescue_from Waha::Ligacoes::Atendimento::EstadoIncerto, with: :render_unknown_state

  def accept
    render json: { audio_url: atendimento.atender, call: Waha::Ligacoes::Dados.de(@call) }
  end

  def reject
    atendimento.recusar
    head :ok
  end

  def terminate
    atendimento.desligar
    head :ok
  end

  def audio_token
    render json: { audio_url: atendimento.endereco_do_audio }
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

  # A ligação em curso de quem pediu (a página recarregou no meio dela), ou 204.
  def ativa
    call = Current.account.calls.waha.where(accepted_by_agent_id: Current.user.id, status: 'in_progress').order(:id).last
    return head :no_content if call.nil?

    render json: Waha::Ligacoes::Dados.de(call)
  end

  # Quem vê a caixa lê a chave; só quem gerencia as caixas muda (`pode_mudar`). `motivo` diz por que ainda não dá.
  def chave
    render json: { disponivel: chave_da_caixa.disponivel?, motivo: chave_da_caixa.motivo, ligada: chave_da_caixa.ligada?,
                   pode_mudar: policy(@inbox).update? }
  end

  def mudar_chave
    chave_da_caixa.mudar!(ActiveModel::Type::Boolean.new.cast(params[:ligada]) == true)
    render json: { disponivel: true, motivo: nil, ligada: chave_da_caixa.ligada?, pode_mudar: true }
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

  def musica_da_caixa
    @musica_da_caixa ||= Waha::Ligacoes::Musica.new(@inbox)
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

  def render_ended
    render json: { error: 'already_ended' }, status: :conflict
  end
end
