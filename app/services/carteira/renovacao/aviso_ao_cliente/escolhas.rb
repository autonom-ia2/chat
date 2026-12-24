# Ligar, desligar e trocar o WhatsApp do lembrete da renovação (#4143), conferidos antes de entrar na linha de ajustes da
# conta (Carteira::Renovacao::SalvarAjustes). Só muda o que veio:
# - `avisarCliente`: true liga e guarda desde quando; ligar o que já está ligado não muda a data. false desliga;
# - `avisoCaixaId`: um dos WhatsApps da conta que mandam o lembrete. Sem ele, ligar escolhe um sozinho.
# Recusas: `escolha_invalida`, `caixa_invalida` e `sem_whatsapp` (não há nenhum para mandar).
class Carteira::Renovacao::AvisoAoCliente::Escolhas
  Aviso = Carteira::Renovacao::AvisoAoCliente
  CAMPOS = %w[avisarCliente avisoCaixaId].freeze

  def initialize(account, dados)
    @account = account
    @dados = dados.to_h.stringify_keys.slice(*CAMPOS)
  end

  # -> os atributos da linha de ajustes que mudam.
  def call
    return {} if @dados.empty?

    caixa.merge(ligar)
  end

  private

  def config
    @config ||= Carteira::RenovacaoConfig.find_or_initialize_by(account_id: @account.id)
  end

  def caixas
    @caixas ||= Aviso.caixas(@account)
  end

  def caixa
    return {} unless @dados.key?('avisoCaixaId')

    { aviso_inbox: caixas.find { |inbox| inbox.id.to_s == @dados['avisoCaixaId'].to_s } || recusar('caixa_invalida') }
  end

  def ligar
    return {} unless @dados.key?('avisarCliente')

    case @dados['avisarCliente']
    when true then ligado
    when false then { aviso_ligado_em: nil }
    else recusar('escolha_invalida')
    end
  end

  def ligado
    { aviso_ligado_em: config.aviso_ligado_em || Time.current,
      aviso_inbox: caixa[:aviso_inbox] || Aviso.caixa(config, caixas) || recusar('sem_whatsapp') }
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
