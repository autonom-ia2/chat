require 'rails_helper'

# #4085: toda ação de escrita que o Guia alcança tem uma classe em lib/operator_guide/classes-das-acoes.yml. Ação nova sem
# classe reprova aqui: quem criou a rota lê a action e escolhe, com o motivo. O cabeçalho do arquivo diz como.
RSpec.describe Autonomia::Guide::ClassesDasAcoes do
  let(:catalogo) { Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao) }
  let(:classificadas) { described_class::POR_CLASSE.values.flatten }

  it 'não deixa nenhuma ação do Guia sem classe', :aggregate_failures do
    sem_classe = catalogo - classificadas
    que_sairam = classificadas - catalogo

    expect(sem_classe).to be_empty, <<~TEXTO
      Ações sem classe em lib/operator_guide/classes-das-acoes.yml: #{sem_classe.join(', ')}.
      Leia a action, os callbacks e os jobs dela e ponha cada uma na classe certa, com o motivo.
    TEXTO
    expect(que_sairam).to be_empty, "Ações que o Guia não alcança mais; tire do arquivo: #{que_sairam.join(', ')}"
  end

  it 'dá uma classe só a cada ação, entre as cinco que existem', :aggregate_failures do
    expect(described_class::POR_CLASSE.keys).to match_array(%w[confirma depende parcial faz sem_efeito])
    expect(classificadas.tally.select { |_acao, vezes| vezes > 1 }).to be_empty
  end

  it 'tem um motivo escrito em cada grupo' do
    grupos = YAML.safe_load(described_class::ARQUIVO.read).values.flatten

    expect(grupos.select { |grupo| grupo['motivo'].blank? || grupo['acoes'].blank? }).to be_empty
  end

  # `depende` sem código que decida faria a ação na hora, em silêncio. E regra para ação de outra classe nunca é lida, ou
  # contradiz o que o arquivo diz.
  it 'toda ação que depende do pedido tem uma regra, e toda regra é de uma ação que depende' do
    guia = Autonomia::Guide
    com_regra = guia::PeloQueFaz::REGRAS.flat_map(&:acoes) + guia::CredencialDaCaixa::ACOES + guia::MotorNovo::AJUSTES +
                guia::SaiDaPlataforma::EDITAR_AGENTE + guia::LigaComEnvio::REGRAS + guia::LigaComEnvio::ETAPAS +
                guia::RegraComDecisor::REGRAS + guia::RegraComDecisor::ETAPAS + guia::RegraComDecisor::PASSOS_DE_ETAPA

    expect(com_regra.uniq).to match_array(described_class::POR_CLASSE.fetch('depende'))
  end
end
