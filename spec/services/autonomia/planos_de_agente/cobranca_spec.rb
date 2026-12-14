require 'rails_helper'

# #3719 PR 2 (decisões 5, 6, 11 e 13) — aceitar e parar a cobrança do agente contratado. CAMINHO DO DINHEIRO: cada data
# que decide cobrança ou pausa tem um exemplo, no fuso da conta (São Paulo, o padrão).
RSpec.describe Autonomia::PlanosDeAgente::Cobranca do
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:chave) { 'seguro_viagem_universal' }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  # Contratou em 02/11 (07:00 em São Paulo): o último dia grátis é 09/11, e a pausa começaria em 10/11.
  let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }
  let(:marca) { { 'modelo' => chave, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' } }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => marca }).tap do |criado|
      criado.update_columns(created_at: comeco) # rubocop:disable Rails/SkipsModelValidations
    end
  end
  let(:cobranca) { described_class.new(agent: agente, user: admin) }

  def em(ano, mes, dia, hora = 12, &)
    travel_to(sao_paulo.local(ano, mes, dia, hora), &)
  end

  def versao(tipo) = cobranca.estado(administrador: true).dig('janelas', tipo, 'versao')

  def aceitar! = cobranca.aceitar(versao: versao('aceitar'))

  def parar! = cobranca.parar(versao: versao('parar'))

  def linhas = Autonomia::AceiteDeAgente.where(account_id: account.id).ordem_de_gravacao

  def gratis = Autonomia::Agents::Contratados::Gratis

  def pausado_em?(ano, mes, dia, hora = 12)
    gratis.pausado?(agente.reload, agora: sao_paulo.local(ano, mes, dia, hora))
  end

  describe 'aceitar nos dias grátis' do
    it 'não come os dias: cobra a partir do dia seguinte ao último grátis, e o agente não pausa' do
      em(2026, 11, 5) do
        estado = aceitar!

        expect(estado).to include('situacao' => 'gratis', 'dias_restantes' => 4, 'ultimo_dia_gratis' => '2026-11-09')
        expect(estado['aceite']).to include('por' => 'Ana Souza', 'cobra_desde' => '2026-11-10')
      end

      expect(linhas.sole).to have_attributes(acao: 'aceitou', de_onde: 'dias_gratis', cobra_desde: Date.new(2026, 11, 10),
                                             preco_mensal_centavos: 19_700, moeda: 'BRL', user_name: 'Ana Souza')
      expect(pausado_em?(2026, 11, 10, 0)).to be(false)
      expect(gratis.estado(account, chave, agora: sao_paulo.local(2026, 11, 10, 0))).to have_attributes(situacao: 'pagando')
    end

    it 'guarda o texto que a janela mostrou, com a linha do registro na hora do toque' do
      em(2026, 11, 5, 10) do
        janela = cobranca.estado(administrador: true).dig('janelas', 'aceitar')
        cobranca.aceitar(versao: janela['versao'])

        linha = linhas.sole
        expect(linha.versao_aviso).to eq(janela['versao'])
        expect(linha.texto_aviso).to include(janela['titulo'], janela['botao'], janela['registro'], 'Ana Souza')
        expect(janela['itens'].pluck('titulo')).to all(be_present)
        expect(janela['itens'].pluck('icone')).to eq(%w[preco quando parar])
      end
    end

    it 'a conta de antes do plano ganha o plano agora, com o preço que a tela mostrava, e o aceite aponta para ele' do
      em(2026, 11, 5) { aceitar! }

      plano = Autonomia::PlanoDeAgente.de(account, chave)
      expect(plano).to have_attributes(origem: 'legado', preco_mensal_centavos: 19_700, gratis_desde: comeco)
      expect(linhas.sole.plano_id).to eq(plano.id)
    end

    it 'o segundo toque (ou outra aba) não grava outra linha e devolve o estado' do
      em(2026, 11, 5) do
        antiga = versao('aceitar')
        cobranca.aceitar(versao: antiga)

        expect(cobranca.aceitar(versao: antiga)).to include('situacao' => 'gratis')
        expect(linhas.count).to eq(1)
      end
    end

    it 'a nova tentativa de um aceite antigo não desfaz a parada que outra pessoa gravou depois' do
      em(2026, 11, 5) do
        antiga = versao('aceitar')
        cobranca.aceitar(versao: antiga)
        parar!

        expect { cobranca.aceitar(versao: antiga) }
          .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('aviso_mudou') }
      end
      expect(linhas.last).to be_parou
    end

    it 'a janela que a tela mostrou não vale mais: recusa com aviso_mudou e não grava' do
      em(2026, 11, 5) do
        expect { cobranca.aceitar(versao: 'v1:aceitar:outra') }
          .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('aviso_mudou') }
      end
      expect(linhas).to be_empty
    end

    it 'só quem administra recebe as janelas' do
      em(2026, 11, 5) do
        expect(cobranca.estado(administrador: false)).to include('janelas' => {}, 'pode_mudar' => false,
                                                                 'quem_resolve' => ['Ana Souza'])
        expect(cobranca.estado(administrador: true)['janelas'].keys).to eq(['aceitar'])
      end
    end
  end

  describe 'parar nos dias grátis' do
    it 'atende até o último dia grátis, nada é cobrado, e depois pausa' do
      em(2026, 11, 5) { aceitar! }
      em(2026, 11, 6) do
        estado = parar!

        expect(estado['parada']).to include('atende_ate' => '2026-11-09')
        expect(estado['aceite']).to be_nil
      end

      expect(linhas.last).to have_attributes(acao: 'parou', de_onde: 'dias_gratis', atende_ate: Date.new(2026, 11, 9))
      expect(pausado_em?(2026, 11, 9, 23)).to be(false)
      expect(pausado_em?(2026, 11, 10, 0)).to be(true)
    end

    it 'parar de novo não grava outra linha' do
      em(2026, 11, 5) { aceitar! }
      em(2026, 11, 6) do
        antiga = versao('parar')
        cobranca.parar(versao: antiga)
        cobranca.parar(versao: antiga)
      end

      expect(linhas.count).to eq(2)
    end

    it 'sem aceite, não há o que parar' do
      em(2026, 11, 5) do
        expect { cobranca.parar(versao: 'qualquer') }
          .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('nada_a_parar') }
      end
    end

    it 'voltar atrás antes do fim: cobra a partir do dia seguinte ao último grátis' do
      em(2026, 11, 5) { aceitar! }
      em(2026, 11, 6) { parar! }
      em(2026, 11, 7) { aceitar! }

      expect(linhas.last).to have_attributes(acao: 'aceitou', de_onde: 'desfazer', cobra_desde: Date.new(2026, 11, 10))
      expect(pausado_em?(2026, 11, 10, 0)).to be(false)
    end
  end

  describe 'na pausa' do
    it 'OK, quero continuar: cobra a partir de hoje e o agente volta na hora' do
      expect(pausado_em?(2026, 11, 12)).to be(true)

      em(2026, 11, 12) do
        expect(cobranca.estado(administrador: true)['janelas'].keys).to eq(['aceitar'])
        aceitar!
      end

      expect(linhas.sole).to have_attributes(de_onde: 'pausa', cobra_desde: Date.new(2026, 11, 12))
      expect(pausado_em?(2026, 11, 12, 13)).to be(false)
    end

    it 'em pausa depois de parar, não há o que parar' do
      em(2026, 11, 5) { aceitar! }
      em(2026, 11, 6) { parar! }
      em(2026, 11, 12) do
        expect { cobranca.parar(versao: 'qualquer') }
          .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('nada_a_parar') }
      end
    end
  end

  describe 'pagando: mês cheio (decisão 13)' do
    before { em(2026, 11, 5) { aceitar! } }

    it 'parar atende até o fim do mês pago, contado do primeiro dia cobrado, e depois pausa' do
      # Cobra desde 10/11: os meses são 10/11–09/12 e 10/12–09/01. Parou em 05/01: atende até 09/01.
      em(2027, 1, 5) do
        janelas = cobranca.estado(administrador: true)['janelas']
        expect(janelas.keys).to eq(['parar'])
        # #3896: a garantia ("Depois, entra em pausa") e o caminho de volta em itens separados, cada um com o seu ícone.
        expect(janelas['parar']['itens'].pluck('icone')).to eq(%w[ate pausa voltar])
        parar!
      end

      expect(linhas.last).to have_attributes(acao: 'parou', de_onde: 'pagando', atende_ate: Date.new(2027, 1, 9))
      expect(pausado_em?(2027, 1, 9, 23)).to be(false)
      expect(pausado_em?(2027, 1, 10, 0)).to be(true)
    end

    it 'parar no primeiro dia de um mês novo: atende o mês inteiro' do
      em(2026, 12, 10) { parar! }

      expect(linhas.last.atende_ate).to eq(Date.new(2027, 1, 9))
    end

    it 'voltar atrás antes do fim: cobra a partir do dia seguinte ao último já pago, sem cobrar duas vezes' do
      em(2027, 1, 5) { parar! }
      em(2027, 1, 6) { aceitar! }

      expect(linhas.last).to have_attributes(acao: 'aceitou', de_onde: 'desfazer', cobra_desde: Date.new(2027, 1, 10))
      expect(pausado_em?(2027, 1, 10, 0)).to be(false)
    end

    it 'parar de novo depois de voltar atrás: atende até o mesmo fim (o mês novo ainda não começou)' do
      em(2027, 1, 5) { parar! }
      em(2027, 1, 6) { aceitar! }
      em(2027, 1, 7) { parar! }

      expect(linhas.last.atende_ate).to eq(Date.new(2027, 1, 9))
    end

    it 'aceitar com o aceite vigente não grava outra linha' do
      em(2027, 1, 5) do
        expect(cobranca.estado(administrador: true)['janelas']).not_to have_key('aceitar')
        cobranca.aceitar(versao: 'qualquer')
      end

      expect(linhas.count).to eq(1)
    end
  end

  it 'conta liberada: nada a aceitar nem parar' do
    Autonomia::Agents::Contratados::Liberacao.atribuir(account, [chave])
    account.save!

    em(2026, 11, 5) do
      expect { cobranca.aceitar(versao: 'qualquer') }
        .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('liberado') }
      expect { cobranca.parar(versao: 'qualquer') }
        .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('liberado') }
    end
  end

  it '"Zero = sem cobrança": plano com preço 0 é liberado, sem janela, e aceitar e parar devolvem liberado' do
    agente
    Autonomia::PlanoDeAgente.create!(account: account, agente: chave, preco_mensal_centavos: 0, moeda: 'BRL', dias_gratis: 7,
                                     gratis_desde: comeco, origem: 'super_admin')

    em(2026, 11, 20) do
      expect(cobranca.estado(administrador: true)).to include('situacao' => 'liberado', 'janelas' => {})
      expect { cobranca.aceitar(versao: 'qualquer') }
        .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('liberado') }
      expect { cobranca.parar(versao: 'qualquer') }
        .to raise_error(described_class::Invalida) { |erro| expect(erro.codigo).to eq('liberado') }
    end
    expect(linhas).to be_empty
    expect(pausado_em?(2026, 12, 20)).to be(false)
  end

  it 'o histórico, da linha mais nova para a mais antiga' do
    em(2026, 11, 5) { aceitar! }
    em(2026, 11, 6) { parar! }

    expect(cobranca.historico.pluck('acao', 'de_onde', 'por')).to eq([['parou', 'dias_gratis', 'Ana Souza'],
                                                                      ['aceitou', 'dias_gratis', 'Ana Souza']])
  end
end
