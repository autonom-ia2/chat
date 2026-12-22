require 'rails_helper'

# #3306: como responderia o agente só de comentários que ainda não foi criado, com perguntas do próprio post.
RSpec.describe Crm::MetaAds::ComentariosIa::Ensaio do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:fonte) do
    instance_double(Crm::MetaAds::ComentariosIa::Fonte, legenda: 'Guia da sala pequena',
                                                        redes: { 'instagram' => { inbox_id: inbox.id, post_id: '1790' } })
  end
  let(:agente) { Autonomia::Agents::Agent.new(account: account, name: 'Bia', agent_type: 'custom', instruction: 'Atendemos Campinas.') }
  let(:classificador) { instance_double(Crm::MetaAds::ComentariosIa::Classificador) }
  let(:escrita) { instance_double(Crm::MetaAds::ComentariosIa::Escrita, recuo: nil) }
  let(:ensaio) do
    described_class.new(fonte: fonte, agente: agente, material: 'Visita com hora marcada', assunto_proibido: ' preço ',
                        perguntas: ['Como funciona?', 'Vocês atendem onde?', 'E a terceira?'])
  end

  def linha(id, text)
    { id: id, network: 'instagram', author: "pessoa.#{id}", text: text, momento: 1.day.ago, post_id: '1790', inbox_id: inbox.id }
  end

  before do
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new).and_return(escrita)
    allow(classificador).to receive(:decidir!) do |texto|
      { 'Atendem em Campinas?' => 'public', 'Que lindo!' => 'no_reply', 'Quanto custa?' => 'owner_topic', 'E em Marte?' => 'public' }[texto]
    end
    allow(escrita).to receive(:textos) do |_decisao, comentario:|
      comentario == 'E em Marte?' ? { dono: 'no_knowledge' } : { publico: "Sobre #{comentario}", material: [] }
    end
  end

  def com(*textos)
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: textos.each_with_index.map { |texto, i| linha(i.to_s, texto) } })
  end

  it 'mostra o que responderia e o que ficaria com o dono, em até dois exemplos do post, sem gravar nada', :aggregate_failures do
    com('Que lindo!', 'Atendem em Campinas?', 'Quanto custa?', 'E em Marte?')

    resultado = nil
    expect { resultado = ensaio.call }.not_to(change { [Autonomia::Agents::Agent.count, Crm::MetaAdsCommentCare.count] })

    expect(resultado).to eq(status: 'ready', do_post: true, exemplos: [
                              { author: 'pessoa.1', text: 'Atendem em Campinas?', network: 'instagram', answer: 'Sobre Atendem em Campinas?' },
                              { author: 'pessoa.2', text: 'Quanto custa?', network: 'instagram', answer: nil }
                            ])
    expect(classificador).to have_received(:decidir!).exactly(3).times
  end

  it 'escreve com o agente em memória, o arquivo dele e o assunto que fica com o dono' do
    com('Atendem em Campinas?')

    ensaio.call

    esperado = { care: an_object_having_attributes(modes: ['comment'], assunto_proibido: 'preço'), inbox: inbox, legenda: 'Guia da sala pequena',
                 foto: nil, ensaio: { agente: agente, material: 'Visita com hora marcada' } }
    expect(Crm::MetaAds::ComentariosIa::Escrita).to have_received(:new).with(**esperado).twice
  end

  it 'a pergunta que o agente não sabe responder aparece como do dono' do
    com('E em Marte?')

    expect(ensaio.call[:exemplos]).to eq([{ author: 'pessoa.0', text: 'E em Marte?', network: 'instagram', answer: nil }])
  end

  # #4039
  it 'quem pediu o que o post promete aparece como do dono, com esse motivo, sem a IA escrever' do
    allow(classificador).to receive(:decidir!).and_return('material_request')
    com('Quero o guia')

    expect(ensaio.call[:exemplos]).to eq([{ author: 'pessoa.0', text: 'Quero o guia', network: 'instagram', answer: nil, material: true }])
    expect(escrita).not_to have_received(:textos)
  end

  it 'post sem pergunta: as perguntas da tela, ditas como exemplo' do
    com('Que lindo!')

    expect(ensaio.call).to eq(status: 'ready', do_post: false, exemplos: [
                                { text: 'Como funciona?', network: 'instagram', answer: 'Sobre Como funciona?' },
                                { text: 'Vocês atendem onde?', network: 'instagram', answer: 'Sobre Vocês atendem onde?' }
                              ])
  end

  it 'conta sem chave, IA fora do ar ou leitura que falhou: o motivo, nunca exemplos vazios', :aggregate_failures do
    com('Atendem em Campinas?')
    allow(escrita).to receive(:textos).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel.new('writing_unavailable'))
    expect(ensaio.call).to eq(status: 'ai_unavailable')

    allow(escrita).to receive(:recuo).and_return('sem_chave')
    expect(described_class.new(fonte: fonte, agente: agente).call).to eq(status: 'sem_chave')

    allow(fonte).to receive(:ler).and_return({ status: 'needs_permission', linhas: [] })
    expect(ensaio.call).to eq(status: 'needs_permission')
  end
end
