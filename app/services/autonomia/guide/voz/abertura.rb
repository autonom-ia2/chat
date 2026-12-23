# O toque em "Conversar" (#4086): cria a sessão na OpenAI, guarda e tira o lugar da que a pessoa tinha aberta em outra
# aba, aparelho ou conta.
class Autonomia::Guide::Voz::Abertura
  Pronta = Struct.new(:sessao, :sdp, keyword_init: true)

  def initialize(account:, user:, conversa: nil)
    @account = account
    @user = user
    @conversa = conversa
  end

  # -> Pronta. Levanta `SessaoLive::Falhou`: a tela segue pelo texto.
  def perform(sdp:, locale: I18n.locale)
    live = ::Autonomia::Guide::Voz::SessaoLive.new(account: @account)
    aberta = live.abrir(sdp: sdp, historico: @conversa&.historico || [], locale: locale)
    sessao, antigas = guardar(aberta)
    antigas.each { |id| ::Autonomia::Guide::EncerrarVozJob.perform_later(id) }
    Pronta.new(sessao: sessao, sdp: aberta.sdp)
  end

  private

  # Dois toques ao mesmo tempo: o índice único recusa o segundo, que tenta de novo e fica no lugar do primeiro.
  def guardar(aberta)
    tentou = false
    begin
      ::Autonomia::Guide::SessaoDeVoz.transaction(requires_new: true) { [tirar_as_antigas, criar(aberta)].reverse }
    rescue ActiveRecord::RecordNotUnique
      raise if tentou

      tentou = true
      retry
    end
  end

  def tirar_as_antigas
    abertas = ::Autonomia::Guide::SessaoDeVoz.abertas.where(user_id: @user.id)
    ids = abertas.pluck(:id)
    ::Autonomia::Guide::SessaoDeVoz.tirar_do_ar(abertas.where(id: ids), motivo: 'substituida')
    ids
  end

  def criar(aberta)
    ::Autonomia::Guide::SessaoDeVoz.create!(account: @account, user: @user, conversa: @conversa, sessao_id: aberta.id,
                                            modelo: ::Autonomia::Guide::Voz::SessaoLive::MODELO,
                                            origem_da_chave: aberta.origem_da_chave.to_s, batimento_em: Time.current)
  end
end
