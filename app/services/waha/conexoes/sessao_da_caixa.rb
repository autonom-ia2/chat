# Confere no motor a configuração gravada na caixa, antes de reconectar ou de apagar (#3349). Quem diz de qual caixa é a sessão
# são os conectores que ela tem: cada um aponta para uma conta e uma caixa.
#
# - Quem gerencia: só para quando a sessão tem conector e nenhum é desta caixa. Desde a #3407 (frente D), a recusa diz de quem
#   é o número (Waha::Conexoes::DonoDoNumero): outra caixa desta conta, inclusive a duplicada que divide a sessão, uma caixa de
#   outra conta, ou outro sistema. A sobra deste painel, cujo conector aponta para uma caixa que não existe mais, não para:
#   `sobra?` diz, e quem reconecta a reaproveita. Sem nenhum conector, segue como antes.
# - Apagar a caixa: só vale o conector dela.
# - Membro: o conector registrado na caixa está na sessão, é desta caixa e é o único ligado. Senão, outro continuaria levando
#   mensagens enquanto o número do celular não é conferido.
class Waha::Conexoes::SessaoDaCaixa
  # `motivo`: same_account (com a `outra` caixa), other_account ou outside, para a tela dizer o passo. Vazio: só não confere.
  NaoConfere = Class.new(Waha::Conexoes::Conector::NaoConfirmado) do
    attr_reader :motivo, :outra

    def initialize(message = 'configuração da caixa não confere', motivo: nil, outra: nil)
      super(message)
      @motivo = motivo
      @outra = outra
    end
  end

  MOTIVOS = { esta_conta: 'same_account', outra_conta: 'other_account', fora: 'outside' }.freeze

  # Com o limite das telas. Quem só roda em job passa o dele (`limite: {}` é o padrão do cliente).
  def initialize(canal, client:, limite: Waha::Client::LIMITE_DA_TELA)
    @canal = canal
    @client = client
    @limite = limite
    @atributos = canal.additional_attributes.to_h
  end

  def conferir!
    return unless sem_conector_de?([@canal])

    dono = Waha::Conexoes::DonoDoNumero.new(@atributos['session'], account: @canal.account).dono(apps, menos: @canal.inbox)
    return if dono.caso == :sobra

    nao_confere!(motivo: MOTIVOS[dono.caso], outra: dono.caixa)
  end

  # A sessão só tem conectores deste painel de caixas que não existem mais: ninguém mais usa o número.
  def sobra?
    sem_conector_de?([@canal]) && Waha::Conexoes::DonoDoNumero.new(@atributos['session'], account: @canal.account).dono(apps).caso == :sobra
  end

  def conector_do_membro!
    registrado = conectores.find { |app| app['id'] == @atributos['app_id'] }
    outros_ligados = conectores.without(registrado).reject { |app| app['enabled'] == false }
    nao_confere! unless registrado && da_caixa?(registrado) && outros_ligados.empty?
    registrado
  end

  def conferir_conector!(app)
    nao_confere! unless da_caixa?(app)
  end

  def nao_confere?
    sem_conector_de?([@canal])
  end

  # O que sai do motor quando a caixa é apagada: os conectores dela e o App de números registrado nela.
  def apps_da_caixa
    apps.select { |app| da_caixa?(app) || app['id'] == @atributos['phone_numbers_app_id'] }
  end

  private

  # A sessão do WhatsApp Híbrido não tem conector, e nunca é de uma caixa do WhatsApp API.
  def sem_conector_de?(canais)
    return true if WhatsappHybrid::Connection.exists?(session_name: @atributos['session'])

    conectores.any? && conectores.none? { |app| canais.any? { |canal| da_caixa?(app, canal) } }
  end

  def apps
    @apps ||= Array(@client.list_apps(@atributos['session'], **@limite))
  end

  def conectores
    apps.select { |app| app['app'] == 'chatwoot' }
  end

  # O identificador é único da caixa. Sem ele, o endereço deste painel e o id dela.
  def da_caixa?(app, canal = @canal)
    config = app['config'].to_h
    return false unless app['app'] == 'chatwoot' && app['session'] == @atributos['session']
    return false unless config['accountId'].to_s == canal.account_id.to_s

    config['inboxIdentifier'] == canal.identifier || destino?(config, canal.inbox)
  end

  def destino?(config, inbox)
    return false if inbox.nil? || config['url'].blank?

    config['url'].to_s.strip.chomp('/') == Waha::Config.chatwoot_base_url && config['inboxId'].to_s == inbox.id.to_s
  end

  # Só o id da caixa no log.
  def nao_confere!(motivo: nil, outra: nil)
    Rails.logger.error("[waha][conexao] configuração da caixa não confere inbox=#{@canal.inbox&.id}")
    raise NaoConfere.new(motivo: motivo, outra: outra)
  end
end
