# A conversa por voz com o Guia (#4086): abrir, dar sinal de vida e encerrar. O áudio vai direto do navegador para a
# OpenAI, e o que a pessoa pede vai para o `guide/chat`, como no texto.
#
# A sessão é de quem abriu: de outra pessoa responde 404, igual a uma que não existe. Quando o batimento é recusado (a
# conversa foi para outra aba, a pessoa saiu da conta), o navegador desliga a voz dele.
class Api::V1::Accounts::Autonomia::GuideVozController < Api::V1::Accounts::BaseController
  FLAG = 'guia_por_voz'.freeze
  # De quanto em quanto tempo o navegador dá sinal de vida.
  BATIMENTO_EM_SEGUNDOS = 15
  # Uma oferta de WebRTC só de áudio tem perto de 2 KB.
  MAX_SDP = 20_000

  before_action :ensure_voz_ligada, :conferir_oferta, :carregar_conversa, only: :create

  def create
    pronta = ::Autonomia::Guide::Voz::Abertura.new(account: Current.account, user: Current.user, conversa: @conversa).perform(sdp: params[:sdp])
    render json: { id: pronta.sessao.id, sdp: pronta.sdp, batimento: BATIMENTO_EM_SEGUNDOS }, status: :created
  rescue ::Autonomia::Guide::Voz::SessaoLive::Falhou => e
    Rails.logger.warn("[guia][voz] nao abriu conta=#{Current.account.id}: #{e.message}")
    head :service_unavailable
  end

  # O sinal de vida. Leva a conversa escrita quando ela nasce no meio da voz (o primeiro pedido falado).
  def update
    head bater == 1 ? :no_content : :not_found
  end

  def destroy
    sessao = minhas.find_by(id: params[:id])
    return head :not_found if sessao.nil?

    tirou = ::Autonomia::Guide::SessaoDeVoz.tirar_do_ar(minhas.where(id: sessao.id), motivo: 'pessoa')
    ::Autonomia::Guide::EncerrarVozJob.perform_later(sessao.id) if tirou.positive?
    head :no_content
  end

  private

  # A conversa é travada antes da sessão, como em quem a apaga: ao contrário, os dois se esperariam. -> quantas bateram.
  def bater
    mudancas = { batimento_em: Time.current, updated_at: Time.current }
    ::Autonomia::Guide::SessaoDeVoz.transaction do
      conversa_id = conversas.lock('FOR KEY SHARE').where(id: params[:conversa_id]).pick(:id) if params[:conversa_id].present?
      mudancas[:conversation_id] = conversa_id if conversa_id
      minhas.abertas.where(id: params[:id]).update_all(mudancas) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def minhas = ::Autonomia::Guide::SessaoDeVoz.de(Current.account, Current.user)

  def conversas = ::Autonomia::Guide::Conversa.de(Current.account, Current.user)

  def conferir_oferta
    head :unprocessable_entity unless params[:sdp].is_a?(String) && params[:sdp].size.between?(1, MAX_SDP)
  end

  # A conversa da tela pode ter sido apagada em outra aba: a voz abre sem o que foi dito antes, e o primeiro pedido começa
  # outra, como no texto. A de outra pessoa também não é achada aqui.
  def carregar_conversa
    @conversa = conversas.find_by(id: params[:conversa_id]) if params[:conversa_id].present?
  end

  def ensure_voz_ligada
    head :not_found unless Current.account.feature_enabled?(FLAG) && ::Autonomia::Guide::Seed.eligible?(Current.account)
  end
end
