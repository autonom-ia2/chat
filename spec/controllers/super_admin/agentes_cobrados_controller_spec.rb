require 'rails_helper'

# #3719 PR 5b — a aba "Agentes cobrados" da conta no super admin: começar o plano, liberar e tirar a liberação e parar
# a cobrança (decisão 11). CAMINHO DO DINHEIRO: cada ação tem o caminho feliz e o triste.
RSpec.describe 'Super Admin Agentes cobrados', type: :request do
  let(:super_admin) { create(:super_admin, name: 'Rita Lima', email: 'rita@exemplo.com') }
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:chave) { 'seguro_viagem_universal' }
  let(:gratis) { Autonomia::Agents::Contratados::Gratis }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => chave, 'nome_agente' => 'Bia' } }).tap do |criado|
      criado.update_columns(created_at: comeco) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def acao(nome, **params)
    post "/super_admin/accounts/#{account.id}/agentes_cobrados/#{chave}/#{nome}", params: params
  end

  def pagina
    get "/super_admin/accounts/#{account.id}"
    Nokogiri::HTML(response.body)
  end

  def cartao(nome = chave) = pagina.at_css("[data-agente-cobrado='#{nome}']")

  def em(ano, mes, dia, &)
    travel_to(sao_paulo.local(ano, mes, dia, 12), &)
  end

  it 'exige super admin' do
    acao(:liberar)

    expect(response).to have_http_status(:redirect)
    expect(gratis.estado(account, chave).situacao).not_to eq('liberado')
  end

  describe 'com o super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'conta sem plano: o cartão oferece começar com o preço que vai valer, e começar grava o plano' do
      expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.acoes.comecar', preco: 'R$ 197,00'))

      acao(:comecar)

      expect(response).to redirect_to("/super_admin/accounts/#{account.id}?aba=agentes_cobrados")
      expect(Autonomia::PlanoDeAgente.de(account, chave)).to have_attributes(preco_mensal_centavos: 19_700, origem: 'super_admin')
      acao(:comecar)
      expect(flash[:notice]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.ja_tem_plano'))
    end

    it 'preço 0 não é liberação: o cartão diz o preço e oferece liberar, não tirar' do
      Autonomia::PlanoDeAgente.create!(account: account, agente: chave, preco_mensal_centavos: 0, moeda: 'BRL', dias_gratis: 7,
                                       origem: 'contratacao', gratis_desde: comeco)

      expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.situacoes.preco_zero'))
      expect(cartao.text).not_to include(I18n.t('super_admin.agentes_cobrados.acoes.tirar_liberacao'))
    end

    # #3719 PR 3b: o cartão da Cotação tem as ações dos contratados e mais o bloqueio.
    it 'o cartão da Cotação sem plano oferece começar, liberar e bloquear; começar abre a Cotação nos dias grátis' do
      i18n = 'super_admin.agentes_cobrados'
      texto = cartao('agente_de_cotacao').text
      expect(texto).to include(I18n.t("#{i18n}.situacoes.nao_comecou"), I18n.t("#{i18n}.acoes.liberar"), I18n.t("#{i18n}.acoes.bloquear"))
      expect(pagina.at_css('dialog#comecar-agente_de_cotacao').text).to include(I18n.t("#{i18n}.comecar.nao_contratou_cotacao"))

      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/comecar"

      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao')).to have_attributes(origem: 'super_admin', liberado: false)
      expect(Autonomia::Insurance::Config.plano(account.reload)).to be_present
      # Sem agente, os dias não estão correndo: o selo não diz "faltam 7 dias".
      texto = cartao('agente_de_cotacao').text
      expect(texto).to include(I18n.t("#{i18n}.situacoes.guardados"), I18n.t("#{i18n}.notas.guardados_cotacao", count: 7))
      expect(texto).not_to include(I18n.t("#{i18n}.situacoes.gratis", count: 7))
    end

    it 'as janelas de bloquear e desbloquear dizem o que acontece com esta conta' do
      i18n = 'super_admin.agentes_cobrados'
      bloquear = pagina.at_css('dialog#bloquear-agente_de_cotacao').text
      expect(bloquear).to include(I18n.t("#{i18n}.bloquear.oferta"))
      expect(bloquear).not_to include(I18n.t("#{i18n}.bloquear.agente"), I18n.t("#{i18n}.bloquear.pagina"))

      Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote')
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: 'agente_de_cotacao', origem: 'super_admin', gratis_desde: 30.days.ago)
      bloquear = pagina.at_css('dialog#bloquear-agente_de_cotacao').text
      expect(bloquear).to include(I18n.t("#{i18n}.bloquear.agente"), I18n.t("#{i18n}.bloquear.pagina"), I18n.t("#{i18n}.bloquear.cobranca"))
      expect(bloquear).not_to include(I18n.t("#{i18n}.bloquear.dias"))

      Autonomia::Insurance::Config.bloquear!(account)
      acabou = (30.days.ago.in_time_zone(gratis.fuso_da_conta(account)).to_date + 7).strftime('%d/%m/%Y')
      expect(pagina.at_css('dialog#desbloquear-agente_de_cotacao').text).to include(I18n.t("#{i18n}.desbloquear.pausa", dia: acabou))
    end

    it 'a Cotação com um agente antigo: a janela diz que os dias começam hoje, e o plano não nasce pausado' do
      i18n = 'super_admin.agentes_cobrados'
      lia = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote')
      lia.update_columns(created_at: 60.days.ago) # rubocop:disable Rails/SkipsModelValidations
      expect(cartao('agente_de_cotacao').at_css('[data-situacao]').text).to include(I18n.t("#{i18n}.situacoes.tem_sem_plano"))
      expect(pagina.at_css('dialog#comecar-agente_de_cotacao').text).to include(I18n.t("#{i18n}.comecar.cotacao_com_agente", count: 7))

      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/comecar"

      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao').gratis_desde).to be_within(1.minute).of(Time.current)
      expect(Autonomia::Agents::Contratados::Gratis.estado(account, 'agente_de_cotacao').situacao).to eq('gratis')
    end

    it 'bloquear pela janela do cartão para a Cotação, o selo diz desde quando, e desbloquear volta como estava' do
      i18n = 'super_admin.agentes_cobrados'
      Autonomia::Insurance::Liberacao.mudar!(account, true)
      janela = pagina.at_css('dialog#bloquear-agente_de_cotacao')
      expect(janela.text).to include(I18n.t("#{i18n}.bloquear.titulo"))

      aba = "/super_admin/accounts/#{account.id}?aba=agentes_cobrados"
      post janela.at_css('form[action*="bloquear_insurance"]')['action'], headers: { 'HTTP_REFERER' => aba }

      expect(response).to redirect_to(aba)
      expect(Autonomia::Insurance::Config.bloqueada?(account.reload)).to be(true)
      hoje = Time.current.in_time_zone(gratis.fuso_da_conta(account)).strftime('%d/%m/%Y')
      expect(cartao('agente_de_cotacao').at_css('[data-situacao]').text).to include(I18n.t("#{i18n}.situacoes.bloqueada", dia: hoje))
      expect(pagina.at_css('dialog#desbloquear-agente_de_cotacao')).to be_present

      post "/super_admin/accounts/#{account.id}/desbloquear_insurance"

      expect(Autonomia::Insurance::Config.bloqueada?(account.reload)).to be(false)
      expect(cartao('agente_de_cotacao').at_css('[data-situacao]').text).to include(I18n.t("#{i18n}.situacoes.liberado"))
    end

    it 'os contratados não têm o bloqueio' do
      expect(cartao.text).not_to include(I18n.t('super_admin.agentes_cobrados.acoes.bloquear'))
      expect(pagina.at_css("dialog#bloquear-#{chave}")).to be_nil
    end

    # #3719 PR 3a: liberar e tirar a liberação da Cotação passam pela marca dela, espelhada no plano.
    it 'liberar e tirar a liberação da Cotação mexem na marca e no plano juntos' do
      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/liberar"
      expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be(true)
      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao')).to have_attributes(liberado: true, origem: 'super_admin')

      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/tirar_liberacao"
      expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be(false)
      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao').liberado?).to be(false)
    end

    # #3912: a Prospecção tem as mesmas ações, sem o bloqueio. Liberar e tirar passam pela marca dela, espelhada no plano.
    describe 'a Prospecção' do
      let(:i18n) { 'super_admin.agentes_cobrados' }

      it 'sem plano: começar a R$ 47,00, sem bloqueio; começar abre a Prospecção com os dias contando de hoje' do
        texto = cartao('prospeccao').text
        expect(texto).to include(I18n.t("#{i18n}.prospeccao.situacoes.nao_comecou"), I18n.t("#{i18n}.acoes.comecar", preco: 'R$ 47,00'))
        expect(texto).not_to include(I18n.t("#{i18n}.acoes.bloquear"))
        expect(pagina.at_css('dialog#comecar-prospeccao').text).to include(I18n.t("#{i18n}.prospeccao.comecar.nao_contratou"))

        em(2026, 11, 2) { post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/comecar" }

        plano = Autonomia::PlanoDeAgente.de(account, 'prospeccao')
        expect(plano).to have_attributes(origem: 'super_admin', liberado: false, preco_mensal_centavos: 4_700)
        expect(plano.gratis_desde).to be_present
        em(2026, 11, 10) do
          expect(cartao('prospeccao').text).to include(I18n.t("#{i18n}.prospeccao.situacoes.pausado"))
        end
      end

      it 'liberar e tirar a liberação de um plano começado mexem na marca e no plano juntos' do
        post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/comecar"
        post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/liberar"
        expect(Autonomia::Prospecting::Config.marca?(account.reload)).to be(true)
        expect(Autonomia::PlanoDeAgente.de(account, 'prospeccao')).to have_attributes(liberado: true, origem: 'super_admin')

        post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/tirar_liberacao"
        expect(Autonomia::Prospecting::Config.marca?(account.reload)).to be(false)
        expect(Autonomia::PlanoDeAgente.de(account, 'prospeccao').liberado?).to be(false)
      end

      it 'parar: a janela da Prospecção (sem agente), gravada no histórico com o nome do super admin' do
        em(2026, 11, 2) { post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/comecar" }
        cobranca = Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(account, user: admin)
        em(2026, 11, 5) do
          cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
          janela = cobranca.estado(administrador: true).dig('janelas', 'parar')
          expect(pagina.text).to include(janela['titulo'])

          post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/parar", params: { versao: janela['versao'] }
        end

        ate = Autonomia::AceiteDeAgente.ultima(account, 'prospeccao').atende_ate
        expect(flash[:notice]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.parado', ate: ate.strftime('%d/%m/%Y')))
        expect(cobranca.historico.first).to include('acao' => 'parou', 'por' => 'Super admin: Rita Lima · rita@exemplo.com')
      end

      it 'parar a Prospecção numa conta sem plano é recusado e não cria o plano' do
        post "/super_admin/accounts/#{account.id}/agentes_cobrados/prospeccao/parar", params: { versao: 'qualquer' }

        expect(flash[:alert]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.recusa.sem_agente'))
        expect(Autonomia::PlanoDeAgente.de(account, 'prospeccao')).to be_nil
        expect(Autonomia::AceiteDeAgente.where(account_id: account.id, agente: 'prospeccao')).to be_empty
      end

      it 'a marca sem plano: o selo diz liberada, e tirar a liberação avisa que a Prospecção sai da conta' do
        Autonomia::Prospecting::Config.enable_for!(account)

        expect(cartao('prospeccao').at_css('[data-situacao]').text).to include(I18n.t("#{i18n}.situacoes.liberado"))
        expect(pagina.at_css('dialog#tirar_liberacao-prospeccao').text).to include(I18n.t("#{i18n}.prospeccao.tirar_liberacao.cotacao_sai"))
      end
    end

    it 'agente fora do catálogo de planos: 404' do
      post "/super_admin/accounts/#{account.id}/agentes_cobrados/outro_agente/liberar"
      expect(response).to have_http_status(:not_found)
    end

    it 'liberar a conta pausada: o agente volta na hora; tirar a liberação pausa de novo' do
      agente
      em(2026, 11, 20) do
        expect(gratis.pausado?(agente)).to be(true)

        acao(:liberar)
        expect(gratis.pausado?(agente.reload)).to be(false)
        expect(Autonomia::PlanoDeAgente.de(account, chave)).to have_attributes(liberado: true, origem: 'super_admin')
        expect(pagina.text).to include(I18n.t('super_admin.agentes_cobrados.tirar_liberacao.pausa', dia: '09/11/2026'))

        acao(:tirar_liberacao)
        expect(gratis.pausado?(agente.reload)).to be(true)
        expect(Autonomia::Agents::Contratados::Liberacao.liberado?(account.reload, chave)).to be(false)
      end
    end

    it 'parar: a mesma janela do cliente, e a linha aparece no histórico do cliente com o nome e o e-mail do super admin' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
        janela = cobranca.estado(administrador: true).dig('janelas', 'parar')
        expect(pagina.text).to include(janela['titulo'])

        acao(:parar, versao: janela['versao'])
      end

      expect(flash[:notice]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.parado', ate: '09/11/2026'))
      expect(cobranca.historico.first).to include('acao' => 'parou', 'por' => 'Super admin: Rita Lima · rita@exemplo.com')
      expect(Autonomia::AceiteDeAgente.ultima(account, chave)).to have_attributes(user_id: nil)
    end

    it 'parar o que já está parado não grava outra linha; sem aceite, recusa com o motivo' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        acao(:parar, versao: 'qualquer')
        expect(flash[:alert]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.recusa.nada_a_parar'))

        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
        cobranca.parar(versao: cobranca.estado(administrador: true).dig('janelas', 'parar', 'versao'))
        expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.situacoes.parada', dia: '09/11/2026'))

        expect { acao(:parar, versao: 'velha') }.not_to change(Autonomia::AceiteDeAgente, :count)
      end
    end

    it 'janela velha (a situação mudou) recusa sem gravar' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))

        expect { acao(:parar, versao: 'v1:parar:velha') }.not_to change(Autonomia::AceiteDeAgente, :count)
      end
      expect(flash[:alert]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.recusa.aviso_mudou'))
    end
  end
end
