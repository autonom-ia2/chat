require 'rails_helper'

# #3719 PR 2 (decisão 5) — o registro do aceite e da parada da cobrança de um agente contratado: só de inserção, no
# desenho do consentimento de cobranças da Meta. O banco recusa mudar e apagar; o app também.
RSpec.describe Autonomia::AceiteDeAgente do
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:chave) { 'seguro_viagem_universal' }
  let(:plano) do
    Autonomia::PlanoDeAgente.create!(account: account, agente: chave, preco_mensal_centavos: 19_700, moeda: 'BRL',
                                     dias_gratis: 7, origem: 'contratacao', gratis_desde: Time.current)
  end

  def gravar(**mudancas)
    described_class.create!({ account: account, user: admin, plano: plano, agente: chave, acao: described_class::ACEITOU,
                              de_onde: 'dias_gratis', preco_mensal_centavos: 19_700, moeda: 'BRL',
                              cobra_desde: Date.new(2026, 12, 19), versao_aviso: 'v1:aceitar:abc',
                              texto_aviso: 'Bia continua depois dos dias grátis?' }.merge(mudancas))
  end

  it 'guarda o nome de quem tocou, que sobrevive ao usuário apagado' do
    linha = gravar

    expect(linha.user_name).to eq('Ana Souza')
    admin.destroy!
    expect(linha.reload.quem).to eq('Ana Souza')
  end

  it 'sem usuário (o super admin, PR 5b), guarda o nome que veio pronto' do
    linha = gravar(user: nil, user_name: 'Super admin: Rita · rita@exemplo.com')

    expect(linha.reload.quem).to eq('Super admin: Rita · rita@exemplo.com')
  end

  it 'a última linha da conta e do agente diz o estado' do
    gravar
    parada = gravar(acao: described_class::PAROU, de_onde: 'dias_gratis', cobra_desde: nil, atende_ate: Date.new(2026, 12, 18))

    expect(described_class.ultima(account, chave)).to eq(parada)
    expect(described_class.ultima(account, 'seguro_auto_justos')).to be_nil
  end

  it 'aceite pede a partir de quando cobra; parada, até quando atende' do
    expect { gravar(cobra_desde: nil) }.to raise_error(ActiveRecord::RecordInvalid)
    expect { gravar(acao: described_class::PAROU, cobra_desde: nil) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'recusa ação, origem e agente fora da lista' do
    expect { gravar(acao: 'outra') }.to raise_error(ActiveRecord::RecordInvalid)
    expect { gravar(de_onde: 'outro') }.to raise_error(ActiveRecord::RecordInvalid)
    expect { gravar(agente: 'outro') }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'o plano é da mesma conta e do mesmo agente, e quem tocou é da conta' do
    outra = create(:account)
    plano_de_outra = Autonomia::PlanoDeAgente.create!(account: outra, agente: chave, preco_mensal_centavos: 19_700,
                                                      moeda: 'BRL', dias_gratis: 7, origem: 'contratacao')

    expect { gravar(plano: plano_de_outra) }.to raise_error(ActiveRecord::RecordInvalid)
    expect { gravar(user: create(:user)) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'gravada, não muda nem apaga pelo app' do
    linha = gravar

    expect { linha.update!(preco_mensal_centavos: 1) }.to raise_error(ActiveRecord::ReadOnlyRecord)
    expect { linha.destroy! }.to raise_error(ActiveRecord::ReadOnlyRecord)
  end

  describe 'o banco recusa mudar ou apagar (gatilho)' do
    def sql_cru(comando)
      described_class.transaction(requires_new: true) { described_class.connection.execute(comando) }
    end

    it 'UPDATE, DELETE e TRUNCATE por SQL cru' do
      linha = gravar

      expect { sql_cru("UPDATE autonomia_aceites_de_agente SET preco_mensal_centavos = 1 WHERE id = #{linha.id}") }
        .to raise_error(ActiveRecord::StatementInvalid, a_string_including('registro append-only, UPDATE recusado'))
      expect { sql_cru("DELETE FROM autonomia_aceites_de_agente WHERE id = #{linha.id}") }
        .to raise_error(ActiveRecord::StatementInvalid, a_string_including('registro append-only, DELETE recusado'))
      expect { sql_cru('TRUNCATE autonomia_aceites_de_agente') }
        .to raise_error(ActiveRecord::StatementInvalid, a_string_including('registro append-only, TRUNCATE recusado'))
      expect(described_class.find(linha.id).preco_mensal_centavos).to eq(19_700)
    end
  end
end
