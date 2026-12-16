# #3719 PR 5b: os agentes cobrados de uma conta, para a aba do super admin. Um cartão por agente com plano possível
# (o Agente de Cotação e cada modelo do catálogo dos contratados): o plano gravado, a situação de hoje, as ações que
# cabem e o histórico de aceites.
#
# - O Agente de Cotação tem as mesmas ações (#3719 PR 3b) e mais o bloqueio, o freio que para o agente na hora
#   do `Insurance::Config`, que só o super admin aciona: `bloqueada_em` diz desde quando, ou nil. Este cartão só lê.
# - Contratado sem plano: "Começar plano" grava com o preço que vale pela regra de hoje (`Gratis.preco_sem_plano`): a
#   conta que nunca começou pega o da instalação; a que já começou, o padrão.
# - "Parar a cobrança" usa a mesma janela que o administrador da conta vê (`Cobranca`), com o nome do super admin na
#   linha do registro. Só aparece quando a janela existe (há aceite vigente, nos dias grátis ou pagando).
class Autonomia::PlanosDeAgente::NaConta
  Gratis = Autonomia::Agents::Contratados::Gratis
  # Os que nunca mostraram preço antes do plano: "Começar plano" grava o preço da instalação (`preco_para_comecar`).
  PRECO_DA_INSTALACAO = [Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO, Autonomia::PlanoDeAgente::PROSPECCAO].freeze

  # `liberado`: a liberação sem cobrança de verdade (plano ou marca). O Estado também diz LIBERADO para o preço 0, que
  # não é liberação: o cartão separa os dois.
  # `sem_liberacao`: o Estado que vale se a liberação sair (só na conta liberada), para a janela dizer o que acontece.
  Cartao = Data.define(:agente, :contratado, :plano, :estado, :liberado, :sem_liberacao, :preco_para_comecar, :janela_de_parar,
                       :historico, :bloqueada_em) do
    def nunca_comecou?
      plano.nil? && estado&.ultimo_dia_gratis.nil?
    end

    def liberado? = liberado

    def preco_zero?
      !liberado && estado&.situacao == Gratis::LIBERADO
    end

    def parada_vigente
      estado&.parada unless estado&.situacao == Gratis::PAUSADO
    end

    # O primeiro dia cobrado do ciclo que vale (desfazer uma parada não muda o "pagando desde"). Na Cotação, o dia em
    # que o agente voltou a cotar, se a senha do Aggilizador estava recusada (#3807).
    def pagando_desde
      origem = Autonomia::AceiteDeAgente.origem_do_ciclo(historico.reverse)
      origem && Gratis.cobra_desde_do(origem.account, agente, origem)
    end

    # #3807: o OK foi dado e a cobrança espera a senha do Aggilizador voltar (ainda sem data).
    def espera_conexao?
      aceite = estado&.aceite
      aceite.present? && aceite.account.present? && Gratis.cobra_desde_do(aceite.account, agente, aceite).nil?
    end
  end

  def initialize(account, quem:)
    @account = account
    @quem = quem
  end

  # Os contratados primeiro; depois o Agente de Cotação e a Prospecção (#3912).
  def cartoes
    Autonomia::PlanoDeAgente.agentes.map { |agente| cartao(agente) }.partition(&:contratado).flatten
  end

  # -> o preço que "Começar plano" grava hoje. A Cotação nunca mostrou preço antes do plano: grava o da instalação, como
  # a oferta (#3719 PR 3c), mesmo com um agente antigo na conta. A Prospecção (#3912) também. O contratado segue
  # `Gratis.preco_sem_plano`.
  def self.preco_para_comecar(account, agente)
    return Autonomia::PrecosDosAgentes.de(agente) if PRECO_DA_INSTALACAO.include?(agente)

    Gratis.preco_sem_plano(agente, Gratis.inicio(account, agente))
  end

  # -> a cobrança do plano para o super admin: a do agente mais recente do modelo, ou a da conta na Prospecção (#3912,
  # sem agente). nil sem agente, ou a Prospecção sem plano (nada a parar: parar não pode criar o plano).
  def self.cobranca(account, chave, quem:)
    if chave == Autonomia::PlanoDeAgente::PROSPECCAO
      return Autonomia::Prospecting::Config.plano(account) && Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(account, quem: quem)
    end

    agent = agente_do_modelo(account, chave)
    agent && Autonomia::PlanosDeAgente::Cobranca.new(agent: agent, quem: quem)
  end

  # -> o agente contratado mais recente do modelo na conta (o que a janela de parar nomeia), ou nil. A Prospecção não tem
  # agente (#3912).
  def self.agente_do_modelo(account, chave)
    return if chave == Autonomia::PlanoDeAgente::PROSPECCAO
    if chave == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO
      return Autonomia::Agents::Agent.kept.where(account_id: account.id, agent_type: 'insurance_quote').order(:created_at).last
    end

    Autonomia::Agents::Agent.where(account_id: account.id)
                            .where("config->'#{Autonomia::Agents::Contratados::MARCA}'->>'modelo' = ?", chave)
                            .order(:created_at).last
  end

  private

  def cartao(agente)
    plano = Autonomia::PlanoDeAgente.de(@account, agente)
    liberado = Gratis.liberado?(@account, agente, plano)
    Cartao.new(agente: agente, contratado: Autonomia::Agents::Contratados::MODELOS.key?(agente), plano: plano,
               estado: Gratis.estado(@account, agente, plano: plano), liberado: liberado,
               sem_liberacao: (Gratis.estado_sem_liberacao(@account, agente, plano: plano) if liberado),
               preco_para_comecar: (preco_para_comecar(agente) if plano.nil?),
               janela_de_parar: (janela_de_parar(agente) if plano), historico: historico(agente),
               bloqueada_em: (Autonomia::Insurance::Config.bloqueada_em(@account) if agente == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO))
  end

  def historico(agente)
    Autonomia::AceiteDeAgente.where(account_id: @account.id, agente: agente).order(created_at: :desc, id: :desc).to_a
  end

  def preco_para_comecar(agente) = self.class.preco_para_comecar(@account, agente)

  def janela_de_parar(agente)
    self.class.cobranca(@account, agente, quem: @quem)&.estado(administrador: true)&.dig('janelas', 'parar')
  end
end
