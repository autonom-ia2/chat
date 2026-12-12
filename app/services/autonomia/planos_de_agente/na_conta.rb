# #3719 PR 5b: os agentes cobrados de uma conta, para a aba do super admin. Um cartão por agente com plano possível
# (o Agente de Cotação e cada modelo do catálogo dos contratados): o plano gravado, a situação de hoje, as ações que
# cabem e o histórico de aceites.
#
# - O Agente de Cotação fica só para leitura: a cobrança dele chega com a oferta (PR 3).
# - Contratado sem plano: "Começar plano" grava com o preço que vale pela regra de hoje (`Gratis.preco_sem_plano`): a
#   conta que nunca começou pega o da instalação; a que já começou, o padrão.
# - "Parar a cobrança" usa a mesma janela que o administrador da conta vê (`Cobranca`), com o nome do super admin na
#   linha do registro. Só aparece quando a janela existe (há aceite vigente, nos dias grátis ou pagando).
class Autonomia::PlanosDeAgente::NaConta
  Gratis = Autonomia::Agents::Contratados::Gratis

  # `liberado`: a liberação sem cobrança de verdade (plano ou marca). O Estado também diz LIBERADO para o preço 0, que
  # não é liberação: o cartão separa os dois.
  Cartao = Data.define(:agente, :contratado, :plano, :estado, :liberado, :preco_para_comecar, :janela_de_parar, :historico) do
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
  end

  def initialize(account, quem:)
    @account = account
    @quem = quem
  end

  def cartoes
    Autonomia::PlanoDeAgente.agentes.map { |agente| cartao(agente) }
  end

  # -> o agente contratado mais recente do modelo na conta (o que a janela de parar nomeia), ou nil.
  def self.agente_do_modelo(account, chave)
    Autonomia::Agents::Agent.where(account_id: account.id)
                            .where("config->'#{Autonomia::Agents::Contratados::MARCA}'->>'modelo' = ?", chave)
                            .order(:created_at).last
  end

  private

  def cartao(agente)
    plano = Autonomia::PlanoDeAgente.de(@account, agente)
    contratado = Autonomia::Agents::Contratados::MODELOS.key?(agente)
    Cartao.new(agente: agente, contratado: contratado, plano: plano,
               estado: (Gratis.estado(@account, agente, plano: plano) if contratado),
               liberado: contratado && Gratis.liberado?(@account, agente, plano),
               preco_para_comecar: (preco_para_comecar(agente) if contratado && plano.nil?),
               janela_de_parar: (janela_de_parar(agente) if contratado && plano),
               historico: Autonomia::AceiteDeAgente.where(account_id: @account.id, agente: agente).order(created_at: :desc, id: :desc).to_a)
  end

  def preco_para_comecar(agente)
    Gratis.preco_sem_plano(agente, Gratis.inicio(@account, agente))
  end

  def janela_de_parar(agente)
    agent = self.class.agente_do_modelo(@account, agente)
    return if agent.nil?

    Autonomia::PlanosDeAgente::Cobranca.new(agent: agent, quem: @quem).estado(administrador: true).dig('janelas', 'parar')
  end
end
