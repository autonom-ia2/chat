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
    encerrar = sessao.encerrando? ? [*antigas, sessao.id] : antigas
    encerrar.each { |id| ::Autonomia::Guide::EncerrarVozJob.perform_later(id) }
    raise ::Autonomia::Guide::Voz::SessaoLive::Falhou, 'saiu_da_conta' if sessao.encerrando?

    Pronta.new(sessao: sessao, sdp: aberta.sdp)
  end

  private

  # Quando o banco desfaz esta gravação para outra passar, ela tenta de novo: a sessão já existe na OpenAI, e sem registro
  # ninguém a encerra.
  def guardar(aberta)
    tentou = false
    begin
      ::Autonomia::Guide::SessaoDeVoz.transaction(requires_new: true) { trocar(aberta) }
    rescue ActiveRecord::Deadlocked
      raise if tentou

      tentou = true
      retry
    end
  end

  # A pessoa pode ter saído da conta enquanto a OpenAI respondia. O vínculo é relido com trava, a mesma linha que a saída
  # apaga: ou a saída encontra esta sessão aberta, ou ela já nasce para ser encerrada, e a tela não a recebe.
  #
  # As travas vêm antes das sessões, na ordem da saída (vínculo, conversa, sessão). Ao contrário, as duas se esperariam.
  # A da pessoa é a primeira: duas aberturas, mesmo em contas diferentes, passam uma por vez, e a exclusão dela
  # (`User#cobrar_a_voz_do_guia`) ou encontra esta sessão para cobrar, ou já aconteceu e a voz não abre.
  def trocar(aberta)
    raise ::Autonomia::Guide::Voz::SessaoLive::Falhou, 'pessoa_excluida' unless pessoa?

    return [criar(aberta, status: ::Autonomia::Guide::SessaoDeVoz::ENCERRANDO, motivo: 'saiu_da_conta'), []] unless membro?

    # A conversa escrita pode ter sido apagada nesse meio-tempo. A trava só impede apagar: uma exclusiva esperaria o
    # batimento da sessão antiga, que esperaria por esta.
    conversa_id = ::Autonomia::Guide::Conversa.lock('FOR KEY SHARE').where(id: @conversa&.id).pick(:id)
    antigas = tirar_as_antigas
    [criar(aberta, conversation_id: conversa_id), antigas]
  end

  # Não segura quem só aponta para a pessoa (uma conversa nova, por exemplo).
  def pessoa? = User.lock('FOR NO KEY UPDATE').where(id: @user.id).pick(:id).present?

  def membro? = AccountUser.lock.where(account_id: @account.id, user_id: @user.id).pick(:id).present?

  def tirar_as_antigas
    abertas = ::Autonomia::Guide::SessaoDeVoz.abertas.where(user_id: @user.id)
    ids = abertas.pluck(:id)
    ::Autonomia::Guide::SessaoDeVoz.tirar_do_ar(abertas.where(id: ids), motivo: 'substituida')
    ids
  end

  def criar(aberta, **atributos)
    ::Autonomia::Guide::SessaoDeVoz.create!(atributos.merge(account: @account, user: @user, sessao_id: aberta.id,
                                                            modelo: ::Autonomia::Guide::Voz::SessaoLive::MODELO,
                                                            origem_da_chave: aberta.origem_da_chave.to_s, batimento_em: Time.current))
  end
end
