require 'rails_helper'

# #3530 — o jeito de falar ao telefone. A voz troca o formato do texto (JSON) pelas fontes, então a regra de identidade
# do texto vem copiada no bloco de voz, e a agente não promete o que ninguém vai cumprir depois que a ligação acaba.
RSpec.describe Autonomia::Agents::Voz::Instrucao do
  let(:bloco) { described_class::BLOCO }

  it 'nunca diz que é IA nem que é humana, nem perguntada direto (#3699)', :aggregate_failures do
    expect(bloco).to include('Nunca diga que é "IA", "robô", "assistente virtual", "recepção virtual" ou "atendimento automático"',
                             'nem que a conversa é gravada, nem quando perguntarem direto',
                             'também não afirme que é uma pessoa de verdade',
                             'responda com leveza, como alguém da equipe, com o seu nome e o da empresa', 'e volte ao assunto')
    expect(bloco).not_to include('honestidade')
  end

  it 'na ligação, não pede falado o que vai por escrito e fala só a opção recomendada e mais uma (P6 e P7, #3734)', :aggregate_failures do
    expect(bloco).to include('O que o cliente vai completar depois, por escrito ou num link, não se pede falado')
    expect(bloco).to include('fale a recomendada e no máximo mais uma, com o valor quando houver, e mande todas por escrito')
    expect(bloco).not_to include('duas ou três')
  end

  it 'não promete mandar nada depois da ligação nem ligar de volta' do
    expect(bloco).not_to include('mande depois da ligação')
    expect(bloco).to include('Nunca prometa mandar nada depois que a ligação acabar.')
    expect(bloco).to include('Nunca prometa ligar de volta')
  end

  describe '.partes (#3713)' do
    let(:account) { conta_da_fase2 }
    let(:conversation) { create(:conversation, account: account, contact: create(:contact, account: account, name: 'Carla')) }
    let(:bia) { criar_principal(account, nome: 'Bia', config: { 'with_knowledge' => false }) }
    let(:pedido) { linha_da_memoria(id: 9, rotulo: 'Pedido encerrado', valor: 'Higienização de 2 splits, R$ 360 no total') }

    before { memoria_do_crm(leitura_da_memoria(antes: [pedido])) }

    it 'a memória do CRM vai no contexto, para a voz e para o backend, e sai junto com ele no corte do Live' do
      partes = described_class.partes(agent: bia, conversation: conversation)

      expect(partes[:contexto]).to include('O QUE O CLIENTE JÁ CONTOU ANTES DESTA CONVERSA', 'R$ 360 no total')
      expect(described_class.do_apoio(described_class.juntar(partes))).to include('R$ 360 no total')

      cortadas = partes.merge(mensagens: [])
      expect(Autonomia::Agents::Voz::CabeNoLive.cortar!(cortadas, 1)).to eq(['contexto', partes[:contexto].bytesize])
      expect(described_class.juntar(cortadas)).not_to include('R$ 360')
      expect(described_class.juntar(cortadas)).to include(Autonomia::Agents::Voz::CabeNoLive::AVISO)
    end
  end

  # #3642 PR 0 — o contratado (e a Lia, quando voltar a ter ligação) atende com a instrução do modelo e, depois do jeito de falar ao telefone,
  # o que vale na ligação sobre ela: sem cotar nem emitir, o pedido coletado e a cotação pelo WhatsApp, com a equipe.
  describe 'a instrução mantida na ligação' do
    let(:account) { conta_da_fase2 }
    let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }
    let(:mantida) { described_class::MANTIDA }

    def contratado(modelo)
      marca = { 'modelo' => modelo, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                       config: { 'contratado' => marca })
    end

    def instrucao(agente)
      described_class.para(agent: agente, conversation: conversation)
    end

    it 'o agente comum segue sem ela, com o jeito de falar no fim' do
      expect(instrucao(criar_principal(account))).to end_with(bloco)
      expect(instrucao(criar_principal(account))).not_to include(mantida)
    end

    it 'a Lia: a instrução dela e, no fim, o que vale na ligação', :aggregate_failures do
      lia = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active,
                                             enabled: true, instruction: 'Cote o seguro.')

      expect(instrucao(lia)).to include('Cote o seguro.')
      expect(instrucao(lia)).to end_with("#{bloco}\n\n#{mantida}")
    end

    %w[seguro_viagem_universal seguro_auto_justos].each do |modelo|
      it "o contratado #{modelo}: a instrução do modelo e, no fim, o que vale na ligação", :aggregate_failures do
        agente = contratado(modelo)

        expect(instrucao(agente)).to include(Autonomia::Agents::Contratados::Instrucao.renderizar(agente).lines.first.strip)
        expect(instrucao(agente)).to end_with("#{bloco}\n\n#{mantida}")
      end
    end

    it 'não cota nem emite e leva o pedido à equipe, sem prometer quem nem quando', :aggregate_failures do
      expect(mantida).to include('você não cota, não simula, não faz proposta, não emite e não consulta pagamento')
      expect(mantida).to include('a cotação chega aqui no WhatsApp, sem prometer quem manda nem em quanto tempo')
      expect(mantida).to include('mandar_por_escrito', 'chamar_alguem_da_equipe')
      expect(mantida).to include('se o cliente pediu cotação, use encerrar_ligacao', 'depende_da_equipe verdadeiro')
      expect(mantida).to include('Se foi só uma dúvida, encerre como acima.')
    end

    # A instrução do contratado proíbe aviso de espera (Universal e Justos, 7.5); na ligação, o silêncio parece queda.
    it 'o aviso de espera vale na ligação, por cima da instrução da empresa' do
      expect(mantida).to include('diga "um momento" ou parecido, mesmo que as instruções da empresa proíbam aviso de espera')
    end

    # #3642 — o contratado só atende com a instrução de voz dele (#3723): a do WhatsApp fica fechada, mesmo que coubesse
    # (decisão do Rodrigo, 11/12/2026). O agente comum mede em tokens do Live.
    describe '.cabe?' do
      %w[seguro_viagem_universal seguro_auto_justos].each do |modelo|
        it "o contratado #{modelo} fica fechado" do
          expect(described_class.cabe?(contratado(modelo))).to be(false)
        end
      end

      it 'o contratado com uma instrução de texto que caberia em tokens continua fechado, sem medir' do
        agente = contratado('seguro_viagem_universal')
        allow(Autonomia::Agents::Contratados::Instrucao).to receive(:renderizar).and_return('Atenda a ligação da corretora.')
        allow(Autonomia::Agents::OrcamentoDeContexto).to receive(:tokens).and_call_original

        expect(described_class.cabe?(agente)).to be(false)
        expect(Autonomia::Agents::OrcamentoDeContexto).not_to have_received(:tokens)
      end

      it 'o agente comum com instrução curta cabe' do
        agente = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'sdr', instruction: 'Atenda a ligação.')

        expect(described_class.cabe?(agente)).to be(true)
      end

      it 'o agente comum que passa do teto em tokens não cabe' do
        linhas = (1..900).map { |n| "| Plano #{n} | #{10_000 + n}-#{n % 10} | R$ #{n}.#{n % 100},17 | #{n % 30} dias |" }
        agente = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'sdr', instruction: linhas.join("\n"))

        expect(described_class.cabe?(agente)).to be(false)
      end
    end

    # A instrução do contratado (56 a 64 KB) passa do teto do GPT-Live: a base é cortada, e isto fica.
    it 'no GPT-Live, o corte da base não a tira', :aggregate_failures do
      partes = described_class.partes(agent: contratado('seguro_viagem_universal'), conversation: conversation)
      instrucao, corte = Autonomia::Agents::Voz::CabeNoLive.caber(partes) { |cabem| described_class.juntar(cabem) }

      expect(corte['bytes_que_sairam']).to include('bloco')
      expect(Autonomia::Agents::Voz::CabeNoLive.tokens(instrucao)).to be <= Autonomia::Agents::Voz::CabeNoLive::TETO_EM_TOKENS
      expect(instrucao).to end_with("#{bloco}\n\n#{mantida}")
    end
  end
end
