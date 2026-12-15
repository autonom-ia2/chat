# As ações da aba "Agentes cobrados" da conta no super admin (#3719 PR 5b): começar o plano de um contratado, ligar e
# desligar a liberação sem cobrança e parar a cobrança (decisão 11). O preço gravado não muda aqui (decisão 1). O
# Agente de Cotação entra nas mesmas ações a partir do PR 3a (servidor); o cartão dele ganha os botões no 3b. A
# Prospecção (#3912) também, sem o bloqueio.
#
# A liberação passa pelo mesmo caminho do formulário da conta (`contratados_liberados=`), que liga a marca e espelha
# a escolha no plano. Parar usa a janela do administrador da conta (`PlanosDeAgente::Cobranca`) com o nome e o e-mail
# do super admin na linha do registro.
class SuperAdmin::AgentesCobradosController < SuperAdmin::ApplicationController
  Gratis = Autonomia::Agents::Contratados::Gratis
  I18N = 'super_admin.agentes_cobrados.avisos'.freeze

  before_action :carregar

  def comecar
    return voltar(notice: t("#{I18N}.ja_tem_plano")) if Autonomia::PlanoDeAgente.de(@account, @chave)

    Autonomia::PlanosDeAgente.comecar!(account: @account, agente: @chave, origem: 'super_admin',
                                       gratis_desde: comeco_dos_dias(Gratis.inicio(@account, @chave)),
                                       preco: Autonomia::PlanosDeAgente::NaConta.preco_para_comecar(@account, @chave))
    voltar(notice: t("#{I18N}.comecado"))
  end

  def liberar
    mudar_liberacao(true)
    voltar(notice: t("#{I18N}.liberado"))
  end

  def tirar_liberacao
    mudar_liberacao(false)
    voltar(notice: t("#{I18N}.liberacao_tirada"))
  end

  def parar
    agent = Autonomia::PlanosDeAgente::NaConta.agente_do_modelo(@account, @chave)
    return voltar(alert: t("#{I18N}.recusa.sem_agente")) if agent.nil?

    estado = Autonomia::PlanosDeAgente::Cobranca.new(agent: agent, quem: quem).parar(versao: params[:versao])
    voltar(notice: t("#{I18N}.parado", ate: Date.iso8601(estado.dig('parada', 'atende_ate')).strftime('%d/%m/%Y')))
  rescue Autonomia::PlanosDeAgente::Cobranca::Invalida => e
    voltar(alert: t("#{I18N}.recusa.#{e.codigo}"))
  end

  private

  def carregar
    @account = Account.find(params[:account_id])
    @chave = params[:agente].to_s
    head :not_found unless Autonomia::PlanoDeAgente.agentes.include?(@chave)
  end

  # Com a conta travada: duas ações ao mesmo tempo (outro modelo, outra aba) não gravam a lista uma por cima da outra.
  # A Cotação (#3719 PR 3a) liga e tira pela marca dela, com o mesmo espelho no plano do botão da conta.
  def mudar_liberacao(ligar)
    return Autonomia::Insurance::Liberacao.mudar!(@account, ligar) if @chave == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO
    return Autonomia::Prospecting::Liberacao.mudar!(@account, ligar) if @chave == Autonomia::PlanoDeAgente::PROSPECCAO

    @account.with_lock do
      atuais = Autonomia::Agents::Contratados::Liberacao.modelos(@account)
      @account.update!(contratados_liberados: ligar ? atuais | [@chave] : atuais - [@chave])
    end
  end

  def quem
    t('super_admin.agentes_cobrados.quem', nome: current_super_admin.name, email: current_super_admin.email)
  end

  def voltar(**flash)
    redirect_to super_admin_account_path(@account, aba: 'agentes_cobrados'), **flash
  end

  # A Cotação de antes do plano nunca contou dias (decisão 4): o plano que começa aqui não pode nascer pausado por um
  # agente antigo. Com o agente na conta, os dias contam de hoje; sem ele, de quando ela criar (#3719 PR 3b). A
  # Prospecção (#3912) não tem agente: conta de hoje, como a oferta. O contratado conta, como sempre, do primeiro agente
  # do modelo.
  def comeco_dos_dias(inicio)
    return Time.current if @chave == Autonomia::PlanoDeAgente::PROSPECCAO
    return inicio unless @chave == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO

    Time.current if Autonomia::PlanosDeAgente::NaConta.agente_do_modelo(@account, @chave)
  end
end
