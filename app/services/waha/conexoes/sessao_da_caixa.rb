# Confere no motor a configuração gravada na caixa, antes de reconectar ou de apagar (#3349). Quem diz de qual caixa é a sessão
# são os conectores que ela tem: cada um aponta para uma conta e uma caixa.
#
# - Quem gerencia: só para quando a sessão tem conector e ele não é desta caixa nem de outra da mesma conta que divide a sessão.
#   O motor só aceita um conector por sessão: a duplicada antiga usa a sessão com o conector da caixa nova. Sem nenhum conector,
#   segue como antes.
# - Apagar a caixa: só vale o conector dela.
# - Membro: o conector registrado na caixa está na sessão, é desta caixa e é o único ligado. Senão, outro continuaria levando
#   mensagens enquanto o número do celular não é conferido.
class Waha::Conexoes::SessaoDaCaixa
  NaoConfere = Class.new(Waha::Conexoes::Conector::NaoConfirmado)

  # Com o limite das telas. Quem só roda em job passa o dele (`limite: {}` é o padrão do cliente).
  def initialize(canal, client:, limite: Waha::Client::LIMITE_DA_TELA)
    @canal = canal
    @client = client
    @limite = limite
    @atributos = canal.additional_attributes.to_h
  end

  def conferir!
    irmas = Waha::Conexoes::MesmaSessao.outras(@canal.inbox).where(account_id: @canal.account_id)
    nao_confere! if sem_conector_de?([@canal, *irmas.includes(:channel).map(&:channel)])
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
  def nao_confere!
    Rails.logger.error("[waha][conexao] configuração da caixa não confere inbox=#{@canal.inbox&.id}")
    raise NaoConfere, 'configuração da caixa não confere'
  end
end
