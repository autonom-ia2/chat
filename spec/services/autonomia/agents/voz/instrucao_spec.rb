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

    # #3727 — a memória vai em peças, da menos recente (o que o cliente contou antes desta conversa) ao estado dela.
    it 'a memória do CRM vai na memória, para a voz e para o backend, e sai peça por peça no orçamento do Live' do
      partes = described_class.partes(agent: bia, conversation: conversation)

      expect(partes[:memoria].first).to include('O QUE O CLIENTE JÁ CONTOU ANTES DESTA CONVERSA', 'R$ 360 no total')
      expect(partes[:memoria].last).to include('ESTADO DESTA CONVERSA')
      expect(described_class.do_apoio(partes)).to include('R$ 360 no total')

      cortadas = partes.merge(mensagens: [])
      expect(Autonomia::Agents::Voz::Orcamento.cortar!(cortadas, 1)).to be_truthy
      expect(described_class.juntar(cortadas)).not_to include('R$ 360')
      expect(described_class.juntar(cortadas)).to include(Autonomia::Agents::Voz::Orcamento::AVISO, 'ESTADO DESTA CONVERSA')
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

    # Um modelo sem `voz` no catálogo: o contratado volta à instrução do WhatsApp, com o MANTIDA.
    def sem_voz_md
      allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).and_return(nil)
    end

    %w[seguro_viagem_universal seguro_auto_justos seguro_garantia_akad].each do |modelo|
      it "o contratado #{modelo} sem voz.md: a instrução do modelo e, no fim, o que vale na ligação", :aggregate_failures do
        sem_voz_md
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
      %w[seguro_viagem_universal seguro_auto_justos seguro_garantia_akad].each do |modelo|
        it "o contratado #{modelo} sem voz.md fica fechado" do
          sem_voz_md
          expect(described_class.cabe?(contratado(modelo))).to be(false)
        end

        it "o voz.md do contratado #{modelo} cabe: o portão abre sozinho" do
          expect(described_class.cabe?(contratado(modelo))).to be(true)
        end
      end

      it 'o contratado sem voz.md, com uma instrução de texto que caberia em tokens, continua fechado, sem medir' do
        sem_voz_md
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
      sem_voz_md
      partes = described_class.partes(agent: contratado('seguro_viagem_universal'), conversation: conversation)
      instrucao, registro = Autonomia::Agents::Voz::Orcamento.caber(partes) { |cabem| described_class.juntar(cabem) }

      expect(registro['cortes']['instrucao']).to be > 0
      expect(Autonomia::Agents::Voz::Orcamento.tokens(instrucao)).to be <= Autonomia::Agents::Voz::Orcamento::TETO
      expect(instrucao).to end_with("#{bloco}\n\n#{mantida}")
    end

    # #3642 — com o voz.md no catálogo, a voz recebe o voz.md no lugar da instrução do WhatsApp, sem o MANTIDA; o backend
    # do Live recebe a do WhatsApp inteira e o ADENDO no fim. Esse contratado atende só no GPT-Live (Ligacao).
    describe 'o contratado com voz.md' do
      cartao = ['você nunca pede senha nem cartão', 'Cartão por telefone: por segurança, não passa por aqui']
      pagamento = { 'seguro_viagem_universal' => [*cartao, 'o pagamento é só no link da seguradora'],
                    'seguro_auto_justos' => [*cartao, 'o pagamento é só no app da Justos'],
                    'seguro_garantia_akad' => ['você nunca pede senha, cartão nem certificado digital', 'o pagamento é por boleto'] }.freeze
      contratado_com_retomada = ['Enquanto o backend não devolver o preço nesta ligação, não existe preço',
                                 'A exceção é a cotação que já está na conversa',
                                 'que não veio do backend nem da cotação que já está na conversa']
      sem_cotacao = { 'seguro_viagem_universal' => contratado_com_retomada,
                      'seguro_auto_justos' => contratado_com_retomada,
                      'seguro_garantia_akad' => ['Enquanto ele não devolver o preço nesta ligação, não existe preço',
                                                 'só o que o backend devolveu nesta ligação'] }.freeze

      pagamento.each_key do |modelo|
        context "with #{modelo}" do
          let(:agente) { contratado(modelo) }
          let(:partes) { described_class.partes(agent: agente, conversation: conversation) }
          let(:voz_md) { Autonomia::Agents::Contratados::Instrucao.da_voz(agente) }
          let(:do_whatsapp) { Autonomia::Agents::Contratados::Instrucao.renderizar(agente) }

          it 'a voz recebe o voz.md, sem a instrução do WhatsApp nem o MANTIDA', :aggregate_failures do
            voz = described_class.juntar(partes)

            expect(described_class.voz?(agente)).to be(true)
            expect(voz).to include(voz_md, 'Você é Bia, da Corretora Exemplo')
            expect(voz).not_to include(do_whatsapp.lines.first.strip)
            expect(voz_md.bytesize).to be < do_whatsapp.bytesize
            expect(voz).not_to include(mantida)
            expect(voz).to end_with(bloco)
            expect(voz).not_to include('$nomeAgente')
          end

          it 'no GPT-Live, o voz.md cabe sem corte' do
            _instrucao, registro = Autonomia::Agents::Voz::Orcamento.caber(partes) do |cabem|
              described_class.do_live(described_class.juntar(cabem), Autonomia::Agents::Voz::Sotaque.para(agente))
            end

            expect(registro).to include('origem' => 'curada', 'cabe' => true, 'cortes' => { 'instrucao' => 0, 'memoria' => 0, 'mensagens' => 0 })
          end

          it 'o backend recebe a instrução do WhatsApp inteira e o adendo no fim, sem o voz.md', :aggregate_failures do
            apoio = described_class.do_apoio(partes)

            expect(apoio).to start_with(described_class::APOIO)
            expect(apoio).to include(Autonomia::Agents::Contratados::Instrucao.renderizar(agente), bloco)
            expect(apoio).to end_with(described_class::ADENDO)
            expect(apoio).not_to include(voz_md)
            expect(apoio).not_to include(mantida)
          end

          # #3759, a ligação 9: a voz confirmava os dados ("É isso?") e só cotava com o sim; com o sim por cima, a
          # cotação dependia de uma segunda delegação, que não vinha. Como no texto (7.5 e 7.3), a voz delega a cotação
          # com os dados completos, e o backend cota sem devolver a pergunta.
          it 'a cotação sai numa delegação só: a voz não confirma os dados e o backend cota direto', :aggregate_failures do
            apoio = described_class.do_apoio(partes)

            expect(voz_md).not_to include('É isso?')
            expect(apoio).to include('cote na hora, sem pedir confirmação ao cliente')
            expect(apoio).to include('Não peça confirmação dos dados antes de cotar').or include('não confirme os dados antes')
          end

          # #3965: num teste de voz, o GPT-Live disse ao cliente o preço do exemplo da instrução, sem cotar.
          it 'sem preço de exemplo para falar: o preço só existe depois que o backend devolve', :aggregate_failures do
            expect(voz_md).to include('com os centavos', *sem_cotacao.fetch(modelo))
            ['dois mil cento e oitenta e quatro', 'cento e vinte e quatro reais', 'sessenta mil dólares', 'trezentos e setenta e nove',
             'seiscentos e oitenta e três', 'quinhentos e vinte e quatro'].each { |valor| expect(voz_md).not_to include(valor) }
          end

          it 'a voz nunca pede cartão: o pagamento é pelo link, pelo app ou pelo boleto da seguradora' do
            expect(voz_md).to include(*pagamento.fetch(modelo))
          end
        end
      end

      it 'o agente comum não tem voz.md nem recebe o adendo', :aggregate_failures do
        principal = criar_principal(account)
        partes = described_class.partes(agent: principal, conversation: conversation)

        expect(described_class.voz?(principal)).to be(false)
        expect(described_class.do_apoio(partes)).not_to include(described_class::ADENDO)
      end

      it 'sem os dados da marca, não tem voz.md' do
        agente = contratado('seguro_viagem_universal')
        allow(Autonomia::Agents::Contratados::Instrucao).to receive(:da_voz).with(agente)
                                                                            .and_raise(Autonomia::Agents::Contratados::DadosIncompletos)

        expect(described_class.voz?(agente)).to be(false)
      end

      it 'o adendo do backend: fala curta, dado só da ferramenta, nada de IA e a espera de até uns seis segundos', :aggregate_failures do
        adendo = described_class::ADENDO

        expect(adendo).to include('uma ou duas frases', 'só sai do resultado de uma ferramenta desta ligação')
        expect(adendo).to include('nunca diz que é IA', 'mais de uns seis segundos calada')
      end
    end
  end
end
