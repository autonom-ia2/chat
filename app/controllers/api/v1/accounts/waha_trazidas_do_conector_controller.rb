# #3326 — o caminho do conector do WhatsApp para entregar o histórico pedido pelo painel (Waha::Trazidas). Só ele entra: caixa
# WAHA comum, com o token do dono gravado nela, e uma importação desta caixa em andamento.
#
# Uma rota própria, e não uma marca na API de mensagens: num painel sem esta função, a resposta é 404, e nada entra como
# mensagem nova. Para o conector, 4xx é "pare" e 5xx é "tente de novo".
#
# A mensagem vem inteira no campo `message_content`: o log do Rails esconde tudo o que tem "content" no nome, e ela é de cliente.
class Api::V1::Accounts::WahaTrazidasDoConectorController < Api::V1::Accounts::BaseController
  # O ritmo é do painel: no mínimo este intervalo entre mensagens, e mais quando o banco está lento.
  ESPERA = 100
  ESPERA_MAXIMA = 5_000

  DESFECHOS = { 'done' => 'pronta', 'stopped' => 'parou', 'failed' => 'falhou' }.freeze
  # O que o conector sabe dizer do motivo. Outro texto não é guardado.
  MOTIVOS = %w[session_disconnected engine_error panel_error].freeze

  before_action :fetch_trazida
  before_action :recusar_leitura_antiga

  def mensagens
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    resultado = Waha::Trazidas::Gravar.new(@trazida, pacote).perform
    levou = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round
    render json: { resultado: resultado.nome, motivo: resultado.motivo, message_id: resultado.mensagem&.id,
                   conversation_id: resultado.mensagem&.conversation&.display_id, created_at: resultado.mensagem&.created_at&.to_i,
                   continuar: true, esperar_ms: (levou * 2).clamp(ESPERA, ESPERA_MAXIMA) }
  rescue Waha::Trazidas::Pacote::Ilegivel
    render json: { error: 'mensagem_ilegivel' }, status: :unprocessable_entity
  rescue Waha::Trazidas::Gravar::Encerrada
    encerrada
  end

  def fim
    desfecho = DESFECHOS[params[:result]]
    return render json: { error: 'desfecho_invalido' }, status: :unprocessable_entity if desfecho.nil?

    @trazida.encerrar!(desfecho, erro: (params[:reason] if MOTIVOS.include?(params[:reason])),
                                 falharam: quantas(:failed), ja_existiam: quantas(:already_there))
    head :ok
  end

  private

  def fetch_trazida
    inbox = Current.account.inboxes.find(params[:inbox_id])
    return render json: { error: 'not_a_waha_inbox' }, status: :unprocessable_entity unless Waha::Trazidas::Oferta.caixa?(inbox)
    return render json: { error: 'forbidden' }, status: :forbidden unless conector?(inbox)

    @trazida = Waha::Trazida.where(inbox_id: inbox.id).find(params[:id])
  end

  # A pessoa continuou a importação, e esta leitura é de antes disso.
  def recusar_leitura_antiga
    encerrada if params[:run].to_s != @trazida.rodada.to_s
  end

  def encerrada
    render json: { error: 'encerrada', continuar: false }, status: :unprocessable_entity
  end

  # Pelo token de API do dono. A sessão dele no painel não serve.
  def conector?(inbox)
    dono = Waha::Trazidas::Oferta.dono_id(inbox)
    authenticate_by_access_token? && dono.present? && Current.user.is_a?(User) && Current.user.id.to_s == dono
  end

  def pacote
    mensagem = params[:message_content]
    mensagem = mensagem.to_unsafe_h if mensagem.is_a?(ActionController::Parameters)
    Waha::Trazidas::Pacote.new(mensagem, params[:attachments])
  end

  def quantas(chave)
    [params[chave].to_i, 0].max
  end
end
