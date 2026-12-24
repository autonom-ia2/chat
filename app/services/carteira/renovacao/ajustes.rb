# "Ajustar renovações" (E5, #2898): o que a tela lê para mostrar onde ficam as renovações da conta. As escolhas de agora
# (`ajustes`), os funis que quem pede enxerga e em quantos dias cada seguro que ainda vale termina (a tela conta
# "com N dias, X seguros entram" sem outra ida ao servidor).
#
# A conta que ainda não escolheu vem com o padrão (60 dias) e sem funil: nada vira card até alguém escolher. O funil só
# vem em `ajustes` quando a escolha vale; `escolha` diz por que não vale (Carteira::RenovacaoConfig#escolha): nunca
# escolheram (`nunca_feita`), o funil escolhido foi arquivado (`funil_arquivado`) ou o funil ou a etapa foram apagados
# (`sumiu`). Nos dois últimos a renovação parou sem ninguém pedir, e a tela avisa e pede outro funil.
#
# A cotação da renovação (E8, #2901) mora em Carteira::Cotacao::Ajustes: sem a chave da cotação, as chaves dela vêm
# desligadas como na E5 (`aggerLigado`, `cotaSozinha`, `cotaSemConversa`, `agente`); com a chave, vêm de verdade, mais as
# escolhas de quem cota, quem envia, quem responde e a caixa (`ajustes`) e as caixas que a conta pode escolher.
#
# O lembrete ao cliente (#4143) vem em `aviso` (Carteira::Renovacao::AvisoAoCliente::Tela).
class Carteira::Renovacao::Ajustes
  DIAS_ATE_O_FIM = 'carteira_apolices.fim_vigencia - CAST(:hoje AS date)'.freeze
  EDITAR_CONTATOS = 'contact_manage'.freeze

  # Guardar muda uma escolha da conta inteira e diz em que funil o CRM recebe os cards: pede editar contatos e a chave de
  # funis (Autonomia::Automacao::RegraDoFunil.chave?).
  def self.pode_mudar?(account_user)
    account_user.present? && account_user.permission_granted?(EDITAR_CONTATOS) && Autonomia::Automacao::RegraDoFunil.chave?(account_user)
  end

  # As escolhas no formato que a tela lê e manda de volta (Carteira::Renovacao::SalvarAjustes).
  def self.guardados(config)
    vale = config.escolhida?
    onde = { funilId: (config.pipeline_id if vale), etapaId: (config.stage_id if vale), dias: config.dias_antes }
    Carteira::Cotacao::Liberada.para?(config.account) ? onde.merge(Carteira::Cotacao::Ajustes.guardados(config)) : onde
  end

  def self.aviso(config, quem)
    aviso = Carteira::Renovacao::AvisoAoCliente
    aviso::Tela.new(config, pode_autorizar: aviso.pode_autorizar?(quem)).call
  end

  # funis: os funis que quem pede enxerga (vazio com o CRM desligado). quem: o AccountUser de quem pede.
  def initialize(account, funis:, quem:)
    @account = account
    @funis = funis
    @quem = quem
    @hoje = Carteira::Selo.hoje(account)
  end

  def call
    { ajustes: self.class.guardados(config), escolha: config.escolha, funis: Relacionamentos::Funis.new(@funis).call,
      vencimentos: vencimentos, semPermissao: !self.class.pode_mudar?(@quem), aviso: self.class.aviso(config, @quem) }
      .merge(Carteira::Cotacao::Ajustes.new(@account, config).call)
  end

  private

  def config
    @config ||= Carteira::RenovacaoConfig.find_or_initialize_by(account_id: @account.id)
  end

  def valendo
    Carteira::Apolice.where(account_id: @account.id).where(Carteira::Consulta::VALENDO, hoje: @hoje)
                     .where(Carteira::Renovacao::EntramHoje::COM_LEMBRETE_SE_DE_FORA)
  end

  # Do que termina antes para o que termina depois.
  def vencimentos
    dias = ActiveRecord::Base.sanitize_sql_array([DIAS_ATE_O_FIM, { hoje: @hoje }])
    valendo.order(:fim_vigencia, :id).pluck(Arel.sql(dias))
  end
end
