require 'rails_helper'

# #3211 (rodada 1): o Guia nunca grava o login da seguradora (a senha ficaria na conversa). Contratar o agente pronto não tem
# desfazer (a semeadura da base é paga pela conta).
RSpec.describe Autonomia::Guide::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:guia) { described_class.new(account: conta, user: admin) }
  let(:gravar_acesso) { 'POST autonomia/agents/:agent_id/acesso_da_seguradora' }
  let(:contratar) { 'POST autonomia/contratados/:modelo' }

  it 'gravar o login da seguradora é a pessoa quem digita: fora do catálogo, com o caminho da tela', :aggregate_failures do
    expect(described_class::EXIGE_A_MAO).to include(gravar_acesso => 'acesso_da_seguradora')
    # Catálogo vazio passaria no `not_to include`: o `contratar` prova que é o de verdade.
    expect(guia.catalogo).to include(contratar)
    expect(guia.catalogo).not_to include(gravar_acesso)
    I18n.with_locale(:pt_BR) do
      expect { guia.conferir!(gravar_acesso, { 'agent_id' => 1, 'login' => 'corretor.teste', 'senha' => 's3nha-teste' }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.by_hand.acesso_da_seguradora'))
    end
  end

  # #3273 (T8): a comissão da corretora é financeiro, e o app conectado não a troca; o Guia troca quando a pessoa pede (#4085).
  # O acesso só tem PATCH (nenhum PUT nasce para listar como outra escrita).
  it 'o Guia troca a comissão, o app conectado não, e o acesso não tem PUT', :aggregate_failures do
    trocar_comissao = 'PATCH autonomia/agents/:agent_id/acesso_da_seguradora'
    put_do_acesso = 'PUT autonomia/agents/:agent_id/acesso_da_seguradora'
    app = Mcp::Plataforma::Acoes.new(app_name: 'App', account: conta, user: admin)
    expect(guia.catalogo).to include(contratar, trocar_comissao)
    expect(guia.catalogo).not_to include(put_do_acesso)
    expect(app.catalogo).to include(contratar)
    expect(app.catalogo).not_to include(trocar_comissao, put_do_acesso)
    I18n.with_locale(:pt_BR) do
      expect { app.conferir!(trocar_comissao, { 'agent_id' => 1, 'comissao_percentual' => 15 }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.only_on_screen.comissao_do_contratado'))
    end
  end

  it 'contratar está no catálogo e não tem desfazer', :aggregate_failures do
    expect(guia.catalogo).to include(contratar)
    expect(described_class::SEM_DESFAZER).to include(contratar)
    expect(guia.desfazivel?(contratar)).to be(false)
  end
end
