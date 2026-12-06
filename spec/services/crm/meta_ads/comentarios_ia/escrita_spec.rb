require 'rails_helper'

# #2458 (PR 2 do #2436): a IA escreve a frase do comentário e a mensagem do privado, pelo agente da porta da caixa em que
# o comentário chegou. Sem agente que possa escrever, as frases fixas, nunca mudo: o motivo vai ao log, só com ids.
RSpec.describe Crm::MetaAds::ComentariosIa::Escrita do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:care) do
    create(:crm_meta_ads_comment_care, account: account, target_id: '1790', note: 'Atendo de segunda a sexta',
                                       tom: 'mais formal', offer: { 'offer' => 'Seguro viagem', 'price' => 'R$ 39' })
  end
  let(:formato) { Autonomia::Agents::Answerer::FormatoDoComentario }
  let(:chamadas) { [] }
  let(:resultado) { Autonomia::Agents::AnswerResult.new(reply: 'Te mandei no direct!', confidence: 0.9, handoff: { should: false }) }

  def agente(**atributos)
    Autonomia::Agents::Agent.create!(account: account, name: 'Porta', agent_type: 'custom', status: :active, enabled: true,
                                     **atributos)
  end

  def na_porta(agent, caixa = inbox)
    Autonomia::Agents::Operate::InboxConnector.new(agent: agent, inbox: caixa).perform(connect: true)
    agent
  end

  def escrita(caixa = inbox)
    described_class.new(care: care, inbox: caixa, legenda: 'Seguro viagem para a Europa', foto: 'Uma mala e um avião')
  end

  def com_chave!
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, account: account, app_id: 'crm_kanban_ai', hook_type: :account, settings: { 'api_key' => 'chave-da-conta' })
  end

  before do
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_call_original
    allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(true)
    allow(Rails.logger).to receive(:info)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**kwargs|
      chamadas << kwargs
      instance_double(Autonomia::Agents::Answerer, answer: resultado)
    end
  end

  describe 'agente da porta que pode falar com cliente' do
    before do
      com_chave!
      na_porta(agente)
    end

    it 'só para quem segue (#3306): no Instagram, escreve só a frase do comentário; o privado é o que o dono montou', :aggregate_failures do
      care.update!(attributes_for(:crm_meta_ads_comment_care, :so_quem_segue).slice(:delivery, :path_texts))
      instagram = create(:channel_instagram, account: account).inbox
      na_porta(agente(name: 'Do Instagram'), instagram)

      expect(escrita(instagram).textos('private', comentario: 'Quero!')).to eq(publico: 'Te mandei no direct!', material: [])
      expect(chamadas.sole[:formato]).to eq(formato::PUBLICO_COM_BOTAO)
      expect(escrita.textos('private', comentario: 'Quero!')).to include(:privado, :publico)
      expect(chamadas.last[:formato]).to eq(formato::PUBLICO)
    end

    it 'escreve no formato pedido, sem ferramenta nem busca, com o comentário como dado de terceiro', :aggregate_failures do
      escrito = escrita.escrever(formato::PUBLICO, comentario: 'Quanto custa?', pai: 'Alguém já fez?')

      expect(escrito).to have_attributes(status: :escrito, texto: 'Te mandei no direct!')
      chamada = chamadas.sole
      codigo = formato.codigo(care.id)
      expect(chamada).to include(formato: formato::PUBLICO, trust_instruction: false, allow_web_search: false, delivery: nil,
                                 audience: :customer, feature: described_class::FEATURE, retrieval_query: 'Quanto custa?')
      expect(chamada[:query]).to start_with("[COMENTARIO##{codigo}]")
      expect(JSON.parse(chamada[:query].split(': ', 2).last)).to eq(
        'comentario' => 'Quanto custa?', 'comentario_de_cima' => 'Alguém já fez?',
        'legenda_do_post' => 'Seguro viagem para a Europa', 'o_que_se_ve_na_foto' => 'Uma mala e um avião'
      )
      expect(chamada[:contexto_do_turno]).to include(formato.regra_do_dado(codigo), 'Seguro viagem', 'R$ 39',
                                                     'Atendo de segunda a sexta', 'mais formal')
      expect(chamada[:contexto_do_turno]).not_to include('should_handoff')
    end

    describe 'a mensagem que o dono escreveu (#3306)' do
      before { care.update!(message: 'Aqui está o catálogo: studioacme.com.br/catalogo. Use o cupom POST10!') }

      it 'vai ao agente só no privado: em público, o link e o preço dela não saem', :aggregate_failures do
        escrita.textos('private', comentario: 'Quero o catálogo')

        privado, publico = chamadas.pluck(:contexto_do_turno)
        expect(privado).to include('«Aqui está o catálogo: studioacme.com.br/catalogo. Use o cupom POST10!»')
        expect(publico).not_to include('studioacme.com.br/catalogo')
      end

      it 'quem pede o que ela entrega a recebe mesmo perguntando outra coisa: a exceção vai só no privado', :aggregate_failures do
        escrita.textos('private', comentario: 'Quero o catálogo. Serve pra sala de 12 metros?')

        privado, publico = chamadas.pluck(:contexto_do_turno)
        expect(privado).to include('Exceção à regra de quando não souber', 'Quem só pergunta o que você não sabe fica com o dono')
        expect(publico).not_to include('Exceção à regra de quando não souber')
      end

      it 'o assunto proibido vem depois da exceção e antes de qualquer outra regra', :aggregate_failures do
        care.update!(assunto_proibido: 'reembolso')

        escrita.escrever(formato::PRIVADO, comentario: 'Quero o catálogo. E o meu reembolso?')

        contexto = chamadas.sole[:contexto_do_turno]
        expect(contexto).to include('mesmo pedindo também outra coisa', 'Isto vem antes de qualquer outra regra')
        expect(contexto.index('Exceção à regra')).to be < contexto.index('reembolso')
      end

      it 'com o link no texto do agente, sai o texto do agente' do
        texto = 'Oi, Ana! O catálogo está em studioacme.com.br/catalogo e o cupom é POST10 😊'
        allow(resultado).to receive(:reply).and_return(texto)

        expect(escrita.escrever(formato::PRIVADO, comentario: 'Quero o catálogo').texto).to eq(texto)
      end

      it 'sem o link no texto do agente, sai a mensagem do dono como ela está' do
        allow(resultado).to receive(:reply).and_return('Oi, Ana! Já te mando o catálogo.')

        expect(escrita.escrever(formato::PRIVADO, comentario: 'Quero o catálogo').texto).to eq(care.message)
      end
    end

    it 'o assunto proibido também vai ao agente: se o Classificador errar, o agente passa em vez de falar dele' do
      care.update!(assunto_proibido: 'reembolso')

      escrita.escrever(formato::PUBLICO, comentario: 'Quanto custa?')

      expect(chamadas.sole[:contexto_do_turno]).to include('reembolso', 'Não fale disso', 'should_handoff=true')
    end

    it 'textos: o privado e o público, os dois escritos antes de qualquer envio' do
      expect(escrita.textos('private', comentario: 'Quanto custa?'))
        .to eq(privado: 'Te mandei no direct!', publico: 'Te mandei no direct!', material: [])
      expect(chamadas.pluck(:formato)).to eq([formato::PRIVADO, formato::PUBLICO])
    end

    it 'textos: o preço que o dono escreveu vale no lugar da frase pública: só o privado é escrito', :aggregate_failures do
      care.update!(price_reply: 'R$ 39 no direct')

      expect(escrita.textos('price', comentario: 'Quanto custa?')).to eq(privado: 'Te mandei no direct!', material: [])
      expect(chamadas.pluck(:formato)).to eq([formato::PRIVADO])
    end

    it 'o agente não sabe: fica com o dono, com o motivo' do
      allow(resultado).to receive_messages(reply: 'fallback', handoff: { should: true, reason: 'no_knowledge' })

      expect(escrita.textos('private', comentario: 'Tem para Marte?')).to eq(dono: 'no_knowledge')
    end

    it 'a resposta fora do formato (longa, com o código) fica com o dono, e o log diz por quê', :aggregate_failures do
      allow(resultado).to receive(:reply).and_return('a' * 301)

      expect(escrita.escrever(formato::PUBLICO, comentario: 'Quanto custa?')).to have_attributes(status: :fica_com_o_dono,
                                                                                                 motivo: 'reply_out_of_format')
      expect(Rails.logger).to have_received(:info)
        .with("[comentarios_ia] fica com o dono motivo=reply_out_of_format formato=#{formato::PUBLICO} account=#{account.id} care=#{care.id}")
    end

    it 'o pedido de passagem do agente vai ao log só com ids, sem o motivo escrito pelo modelo' do
      allow(resultado).to receive_messages(reply: 'fallback', handoff: { should: true, reason: 'Carla quer falar com gente' })

      escrita.escrever(formato::PRIVADO, comentario: 'Quero falar com alguém')

      expect(Rails.logger).to have_received(:info)
        .with("[comentarios_ia] fica com o dono motivo=agent_handoff formato=#{formato::PRIVADO} account=#{account.id} care=#{care.id}")
    end

    it 'textos na pergunta respondida no comentário (#3306): só a resposta de lá, no formato sem privado', :aggregate_failures do
      expect(escrita.textos('public', comentario: 'Cobre bagagem?')).to eq(publico: 'Te mandei no direct!', material: [])
      expect(chamadas.pluck(:formato)).to eq([formato::SO_NO_COMENTARIO])
    end

    it 'IA fora do ar: Indisponivel, para o job tentar de novo antes de qualquer envio' do
      allow(resultado).to receive(:error).and_return('timeout')

      expect { escrita.escrever(formato::PRIVADO, comentario: 'Quanto custa?') }
        .to raise_error(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel)
    end
  end

  it 'sem agente que escreva, a pergunta respondida no comentário (#3306) fica com o dono, nunca com a frase fixa', :aggregate_failures do
    com_chave!

    expect(escrita.textos('public', comentario: 'Cobre bagagem?')).to eq(dono: 'sem_porta')
    expect(Autonomia::Agents::Answerer).not_to have_received(:new)
  end

  describe 'o ensaio do agente que ainda não existe (#3306)' do
    let(:novo) { Autonomia::Agents::Agent.new(account: account, name: 'Bia', agent_type: 'custom', instruction: 'Atendemos Campinas.') }

    def ensaiada
      described_class.new(care: care, inbox: inbox, ensaio: { agente: novo, material: 'Visita com hora marcada' })
    end

    it 'escreve com ele, sem agente na porta, e com o arquivo do dono na regra do turno', :aggregate_failures do
      com_chave!

      expect(ensaiada.textos('public', comentario: 'Atendem em Campinas?')).to include(publico: 'Te mandei no direct!')
      expect(chamadas.sole).to include(agent: novo, contexto_do_turno: include('Visita com hora marcada'))
    end

    it 'sem a chave da conta, o motivo é o dela' do
      expect(ensaiada.recuo).to eq('sem_chave')
    end
  end

  describe 'recuo para as frases fixas, nunca mudo' do
    def expect_frases_fixas(motivo, caixa = inbox)
      escrito = escrita(caixa).escrever(formato::PRIVADO, comentario: 'Quanto custa?')

      expect(escrito).to have_attributes(status: :frases_fixas, motivo: motivo)
      expect(escrita(caixa).textos('private', comentario: 'Quanto custa?')).to eq({})
      expect(Autonomia::Agents::Answerer).not_to have_received(:new)
      expect(Rails.logger).to have_received(:info).with("[comentarios_ia] frases fixas motivo=#{motivo} account=#{account.id} care=#{care.id}")
                                                  .at_least(:once)
    end

    it 'sem caixa' do
      com_chave!
      expect_frases_fixas('sem_caixa', nil)
    end

    it 'caixa de outra conta, mesmo com agente na porta dela' do
      com_chave!
      outra = create(:inbox)
      Autonomia::Agents::Agent.create!(account: outra.account, name: 'Porta', agent_type: 'custom', status: :active, enabled: true)
                              .then { |agent| na_porta(agent, outra) }

      expect_frases_fixas('outra_conta', outra)
    end

    it 'conta sem a chave dela' do
      na_porta(agente)
      expect_frases_fixas('sem_chave')
    end

    it 'caixa sem agente na porta' do
      com_chave!
      expect_frases_fixas('sem_porta')
    end

    it 'a Lia na porta: insurance_quote não fala em comentário público' do
      com_chave!
      na_porta(agente(agent_type: 'insurance_quote'))
      expect_frases_fixas('lia')
    end

    it 'agente da porta parado (pausado ou desligado)' do
      com_chave!
      na_porta(agente).update!(enabled: false)
      expect_frases_fixas('porta_parada')
    end

    it 'agentes desligados na conta' do
      com_chave!
      na_porta(agente)
      allow(Autonomia::Agents::Config).to receive(:enabled?).with(account).and_return(false)
      expect_frases_fixas('agentes_desligados')
    end

    it 'agente de outra conta na porta (vínculo corrompido)' do
      com_chave!
      de_fora = Autonomia::Agents::Agent.new(account_id: create(:account).id, agent_type: 'custom')
      allow(Autonomia::Agents::QuemResponde).to receive(:porta_da_caixa).and_return(instance_double(Autonomia::Agents::AgentInbox, agent: de_fora))
      expect_frases_fixas('outra_conta')
    end

    it 'agente em piloto, só para telefones de teste: quem comenta nunca está na lista' do
      com_chave!
      na_porta(agente(config: { 'test_allowlist_phones' => ['+55 11 99999-0000'] }))
      expect_frases_fixas('piloto')
    end

    it 'agente da porta interno (copiloto): não fala com cliente' do
      com_chave!
      agent = na_porta(agente)
      allow(agent).to receive(:atende_cliente?).and_return(false)
      allow(Autonomia::Agents::QuemResponde).to receive(:porta_da_caixa).and_return(instance_double(Autonomia::Agents::AgentInbox, agent: agent))
      expect_frases_fixas('porta_parada')
    end
  end
end
