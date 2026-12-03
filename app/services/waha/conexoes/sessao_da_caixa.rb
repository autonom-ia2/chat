# Confere no motor a configuração gravada na caixa, antes de reconectar ou de apagar (#3349). Quem diz de qual caixa é a sessão
# são os conectores que ela tem: cada um aponta para uma conta e uma caixa.
#
# - Quem gerencia: só para quando a sessão tem conectores e nenhum é desta caixa. A caixa que divide a sessão tem o conector
#   dela e segue como antes; a que perdeu o conector também.
# - Membro: o conector registrado na caixa está na sessão, é desta caixa e é o único ligado. Senão, outro continuaria levando
#   mensagens enquanto o número do celular não é conferido.
class Waha::Conexoes::SessaoDaCaixa
  NaoConfere = Class.new(Waha::Conexoes::Conector::NaoConfirmado)

  def initialize(canal, client:)
    @canal = canal
    @client = client
    @atributos = canal.additional_attributes.to_h
  end

  def conferir!
    nao_confere! if nao_confere?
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
    conectores.any? && conectores.none? { |app| da_caixa?(app) }
  end

  # O que sai do motor quando a caixa é apagada: os conectores dela e o App de números registrado nela.
  def apps_da_caixa
    apps.select { |app| da_caixa?(app) || app['id'] == @atributos['phone_numbers_app_id'] }
  end

  private

  def apps
    @apps ||= Array(@client.list_apps(@atributos['session']))
  end

  def conectores
    apps.select { |app| app['app'] == 'chatwoot' }
  end

  # O identificador é único da caixa. Sem ele, o endereço deste painel e o id dela.
  def da_caixa?(app)
    config = app['config'].to_h
    return false unless app['app'] == 'chatwoot' && app['session'] == @atributos['session']
    return false unless config['accountId'].to_s == @canal.account_id.to_s

    config['inboxIdentifier'] == @canal.identifier || destino_da_caixa?(config)
  end

  def destino_da_caixa?(config)
    return false if @canal.inbox.nil? || config['url'].blank?

    config['url'].to_s.strip.chomp('/') == Waha::Config.chatwoot_base_url && config['inboxId'].to_s == @canal.inbox.id.to_s
  end

  # Só o id da caixa no log.
  def nao_confere!
    Rails.logger.error("[waha][conexao] configuração da caixa não confere inbox=#{@canal.inbox&.id}")
    raise NaoConfere, 'configuração da caixa não confere'
  end
end
