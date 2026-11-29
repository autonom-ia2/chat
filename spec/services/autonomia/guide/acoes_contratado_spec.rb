require 'rails_helper'

# #3211 (rodada 1): o Guia nunca grava o login da seguradora (a senha ficaria na conversa) e pede confirmação para
# contratar o agente pronto (a semeadura da base é paga pela conta, e o desfazer não devolve).
RSpec.describe Autonomia::Guide::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:guia) { described_class.new(account: conta, user: admin) }
  let(:gravar_acesso) { 'POST autonomia/agents/:agent_id/acesso_da_seguradora' }
  let(:contratar) { 'POST autonomia/contratados/:modelo' }

  it 'gravar o login da seguradora é só na tela: fora do catálogo e do formato, com o caminho da tela', :aggregate_failures do
    expect(described_class::SO_NA_TELA).to include(gravar_acesso => 'acesso_da_seguradora')
    rotas_de_escrita = Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)
    # Catálogo ou lista vazios passariam no `not_to include`: a chave some e o spec continua verde. Por isso cada um
    # precisa ter conteúdo, e o `contratar` prova que o catálogo é o de verdade.
    expect(guia.catalogo).to include(contratar)
    expect(rotas_de_escrita).not_to be_empty
    expect(guia.catalogo).not_to include(gravar_acesso)
    expect(rotas_de_escrita).not_to include(gravar_acesso)
    I18n.with_locale(:pt_BR) do
      expect { guia.conferir!(gravar_acesso, { 'agent_id' => 1, 'login' => 'corretor.teste', 'senha' => 's3nha-teste' }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.only_on_screen.acesso_da_seguradora'))
    end
  end

  # #3273 (T8): a comissão da corretora é financeiro e só se troca na tela; o acesso só tem PATCH (nenhum PUT nasce para
  # o Guia listar como outra escrita).
  it 'trocar a comissão é só na tela, e o acesso não tem PUT', :aggregate_failures do
    trocar_comissao = 'PATCH autonomia/agents/:agent_id/acesso_da_seguradora'
    put_do_acesso = 'PUT autonomia/agents/:agent_id/acesso_da_seguradora'
    rotas_de_escrita = Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)
    expect(described_class::SO_NA_TELA).to include(trocar_comissao => 'comissao_do_contratado')
    expect(guia.catalogo).to include(contratar)
    expect(rotas_de_escrita).not_to be_empty
    expect(guia.catalogo).not_to include(trocar_comissao, put_do_acesso)
    expect(rotas_de_escrita).not_to include(trocar_comissao, put_do_acesso)
    I18n.with_locale(:pt_BR) do
      expect { guia.conferir!(trocar_comissao, { 'agent_id' => 1, 'comissao_percentual' => 15 }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.only_on_screen.comissao_do_contratado'))
    end
  end

  it 'contratar está no catálogo e pede confirmação', :aggregate_failures do
    expect(guia.catalogo).to include(contratar)
    expect(described_class::SEM_DESFAZER).to include(contratar)
    expect(guia.desfazivel?(contratar)).to be(false)
  end
end
