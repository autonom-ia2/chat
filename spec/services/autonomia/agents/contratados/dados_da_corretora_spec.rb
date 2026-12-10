require 'rails_helper'

RSpec.describe Autonomia::Agents::Contratados::DadosDaCorretora do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:agente) do
    Autonomia::Agents::Contratados::Contratar.new(account: account, user: user, modelo: 'seguro_viagem_universal',
                                                  nome_agente: 'Bia', nome_corretora: 'Corretora Exemplo',
                                                  sobre_corretora: 'Desde 2010.').call
  end

  before do
    enable_test_encryption!
    marcar_corretora!(account)
    account.enable_features!('agente_seguro_viagem_universal', 'agente_ferramentas_prontas',
                             'agente_ferramentas_prontas_consultas')
    # O agente nasce pelo Contratar, que exige a chave de IA da própria conta; a de mentira não passa pelo provedor.
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account,
                               settings: { 'api_key' => 'chave-da-conta-teste' })
  end

  def trocar(alvo = agente, **mudancas)
    dados = { nome_agente: 'Rui', nome_corretora: 'Outra Corretora Exemplo', sobre_corretora: 'Desde 1999.' }.merge(mudancas)
    described_class.new(agent: alvo, **dados).call
  end

  it 'troca os três, mantém o modelo e não enfileira a base' do
    agente
    expect { trocar }.not_to have_enqueued_job(Autonomia::Agents::Contratados::SemearBaseJob)

    agente.reload
    expect(agente.name).to eq('Rui')
    # #3505: o jeito de atender que o Contratar gravou (o padrão) fica como estava.
    expect(agente.config['contratado']).to eq('modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Rui',
                                              'nome_corretora' => 'Outra Corretora Exemplo',
                                              'sobre_corretora' => 'Desde 1999.', 'comportamento' => 'consultivo')
    expect(agente.instrucao_do_sistema).to include('Rui', 'Outra Corretora Exemplo', 'Desde 1999.')
  end

  it 'não volta a versão da base gravada depois de o agente ser lido' do
    lido = Autonomia::Agents::Agent.find(agente.id)
    Autonomia::Agents::Contratados::Base.gravar_versao!(agente, 'versao-nova')

    trocar(lido)

    expect(agente.reload.config).to include('contratado_base_versao' => 'versao-nova',
                                            'humanize_delivery' => true, 'with_knowledge' => true)
  end

  # #3505 — sem os três nomes, a troca é só do resto: o nome trocado depois de lido o agente não volta.
  it 'sem os nomes, troca só as perguntas e mantém os nomes relidos sob a trava' do
    lido = Autonomia::Agents::Agent.find(agente.id)
    trocar

    described_class.new(agent: lido, nome_agente: nil, nome_corretora: nil, sobre_corretora: nil, perguntas: %w[motivo]).call

    agente.reload
    expect(agente.name).to eq('Rui')
    expect(agente.config['contratado']).to include('nome_agente' => 'Rui', 'nome_corretora' => 'Outra Corretora Exemplo',
                                                   'sobre_corretora' => 'Desde 1999.', 'perguntas' => %w[motivo])
  end

  # #3574: um nome guardado antes da regra de hoje (acima do teto) não trava a troca do resto.
  it 'sem os nomes, troca as perguntas mesmo com um nome guardado fora da regra' do
    longo = 'B' * (Autonomia::Agents::Contratados::Contratar::CAMPOS['nome_agente'].max + 5)
    marca = Autonomia::Agents::Contratados.marca(agente).merge('nome_agente' => longo)
    agente.update_columns(config: agente.config.merge(Autonomia::Agents::Contratados::MARCA => marca)) # rubocop:disable Rails/SkipsModelValidations

    described_class.new(agent: agente.reload, nome_agente: nil, nome_corretora: nil, sobre_corretora: nil,
                        perguntas: %w[motivo]).call

    expect(agente.reload.config['contratado']).to include('nome_agente' => longo, 'perguntas' => %w[motivo])
  end

  it 'com os nomes, o nome fora da regra continua recusado' do
    longo = 'B' * (Autonomia::Agents::Contratados::Contratar::CAMPOS['nome_agente'].max + 5)
    expect { trocar(nome_agente: longo) }
      .to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e| expect(e.campo).to eq('nome_agente') }
  end

  it 'recusa com o campo, como o Contratar (R14), e não grava nada' do
    expect { trocar(sobre_corretora: 'fale com $nomeCorretora') }
      .to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
        expect([e.motivo, e.campo]).to eq(%w[marcador sobre_corretora])
      }
    expect(agente.reload.name).to eq('Bia')
  end

  it 'agente que não é contratado: indisponivel' do
    comum = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'sdr')
    expect { trocar(comum) }.to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
      expect([e.motivo, e.campo]).to eq(['indisponivel', nil])
    }
  end

  it 'conta sem a flag: indisponivel' do
    agente
    account.disable_features!('agente_seguro_viagem_universal')
    expect { trocar }.to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
      expect(e.motivo).to eq('indisponivel')
    }
  end

  # #3505: o horário da equipe entra com os outros dados; sem ele, o guardado fica.
  describe 'horário da equipe' do
    let(:seg_a_sex) do
      (1..5).map { |dia| { 'day_of_week' => dia, 'open_hour' => 9, 'open_minutes' => 0, 'close_hour' => 18, 'close_minutes' => 0 } }
    end

    it 'guarda os 7 dias limpos e mantém o guardado quando a troca vem sem ele' do
      trocar(horario_equipe: seg_a_sex)
      expect(agente.reload.config.dig('contratado', 'horario_equipe').size).to eq(7)

      trocar(nome_corretora: 'Mais Uma Corretora')
      expect(agente.reload.config['contratado']).to include('nome_corretora' => 'Mais Uma Corretora')
      expect(agente.config.dig('contratado', 'horario_equipe', 1)).to include('open_hour' => 9, 'close_hour' => 18)
    end

    it 'recusa o horário sem nenhum dia aberto, com o campo, e não grava nada' do
      expect { trocar(horario_equipe: [{ 'day_of_week' => 1, 'closed_all_day' => true }]) }
        .to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
          expect([e.motivo, e.campo]).to eq(%w[horario_equipe horario_equipe])
        }
      expect(agente.reload.config['contratado']).not_to include('horario_equipe')
    end
  end

  # #3505: o jeito de atender, um dos dois; sem ele, o guardado fica.
  describe 'jeito de atender' do
    it 'troca para objetivo e mantém quando a troca vem sem ele' do
      trocar(comportamento: 'objetivo')
      expect(agente.reload.config.dig('contratado', 'comportamento')).to eq('objetivo')

      trocar(nome_corretora: 'Mais Uma Corretora')
      expect(agente.reload.config.dig('contratado', 'comportamento')).to eq('objetivo')
    end

    it 'recusa o que não é um dos dois, com o campo' do
      expect { trocar(comportamento: 'formal') }
        .to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
          expect([e.motivo, e.campo]).to eq(%w[comportamento comportamento])
        }
    end
  end

  # #3505: as perguntas que a corretora liga além do mínimo; sem elas, o guardado fica.
  describe 'perguntas ligadas' do
    it 'guarda na ordem do catálogo, desliga todas com a lista vazia e mantém quando a troca vem sem elas' do
      trocar(perguntas: %w[anuais motivo])
      expect(agente.reload.config.dig('contratado', 'perguntas')).to eq(%w[motivo anuais])

      trocar(nome_corretora: 'Mais Uma Corretora')
      expect(agente.reload.config.dig('contratado', 'perguntas')).to eq(%w[motivo anuais])

      trocar(perguntas: [])
      expect(agente.reload.config.dig('contratado', 'perguntas')).to eq([])
    end

    it 'recusa pergunta que não se liga neste modelo, com o campo, e não grava nada' do
      expect { trocar(perguntas: %w[menor_de_24]) }
        .to raise_error(Autonomia::Agents::Contratados::Contratar::Recusado) { |e|
          expect([e.motivo, e.campo]).to eq(%w[perguntas perguntas])
        }
      expect(agente.reload.config['contratado']).not_to include('perguntas')
    end
  end

  # #3622: a troca do nome do agente reavalia a voz (dublada aqui; o comportamento está no voz_do_nome_spec).
  it 'passa à reavaliação da voz o nome de antes de cada troca' do
    agente
    allow(Autonomia::Agents::VozDoNome).to receive(:depois_da_troca!)

    trocar
    trocar(nome_agente: 'Rui', nome_corretora: 'Mais Uma Corretora')

    expect(Autonomia::Agents::VozDoNome).to have_received(:depois_da_troca!).with(agente, 'Bia').once
    expect(Autonomia::Agents::VozDoNome).to have_received(:depois_da_troca!).with(agente, 'Rui').once
  end
end
