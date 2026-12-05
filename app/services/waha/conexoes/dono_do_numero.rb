# Quem está com o número no motor (#3407 frente D). Os conectores da sessão dizem: cada um aponta para um painel, uma conta e uma
# caixa. A tela usa a resposta para dizer o que é e qual é o passo; o sistema nunca mexe sozinho numa sessão com o conector de
# outra caixa viva.
#
# - `:livre`: a sessão não tem conector.
# - `:sobra`: só conectores deste painel cuja caixa não existe mais. Ninguém mais usa o número, e ele é reaproveitado sozinho.
# - `:esta_conta`: o conector é de outra caixa viva desta conta (`caixa` diz qual).
# - `:outra_conta`: o conector é de uma caixa viva de outra conta deste painel.
# - `:fora`: o conector é de outro sistema, ou a sessão é do WhatsApp Híbrido.
class Waha::Conexoes::DonoDoNumero
  Dono = Struct.new(:caso, :caixa)

  def initialize(sessao, account:, config: Waha::Config)
    @sessao = sessao.to_s
    @account = account
    @config = config
  end

  # `apps`: os apps da sessão, como o motor responde. `menos`: a caixa que pergunta, que não conta como dona.
  def dono(apps, menos: nil)
    return Dono.new(:fora) if WhatsappHybrid::Connection.exists?(session_name: @sessao)

    conectores = conectores(apps)
    return Dono.new(:livre) if conectores.empty?
    return Dono.new(:fora) unless conectores.all? { |app| deste_painel?(app) }

    pelas_caixas(conectores.filter_map { |app| caixa_viva(app) }.uniq - [menos])
  end

  private

  def conectores(apps)
    Array(apps).select { |app| app.is_a?(Hash) && app['app'] == 'chatwoot' }
  end

  def pelas_caixas(vivas)
    return Dono.new(:sobra) if vivas.empty?

    da_conta = vivas.find { |caixa| caixa.account_id == @account.id }
    da_conta ? Dono.new(:esta_conta, da_conta) : Dono.new(:outra_conta)
  end

  def deste_painel?(app)
    base = @config.chatwoot_base_url.to_s.strip.chomp('/')
    base.present? && app['config'].to_h['url'].to_s.strip.chomp('/') == base
  end

  # O identificador é único da caixa; sem ele, a conta e o id dela.
  def caixa_viva(app)
    config = app['config'].to_h
    canal = Channel::Api.find_by(identifier: config['inboxIdentifier']) if config['inboxIdentifier'].present?
    caixa = canal&.inbox || Inbox.find_by(id: config['inboxId'], account_id: config['accountId'])
    caixa if caixa && caixa.channel.is_a?(Channel::Api)
  end
end
