require 'rails_helper'

RSpec.describe Crm::MetaAds::ComentariosIa::Previa do
  let(:account) { create(:account) }
  let(:fonte) do
    instance_double(Crm::MetaAds::ComentariosIa::Fonte, legenda: 'Bolo de cenoura, receita no e-book')
  end
  let(:classificador) { instance_double(Crm::MetaAds::ComentariosIa::Classificador) }
  let(:previa) { described_class.new(account: account, fonte: fonte, para_quem: 'Quem pedir a receita') }

  def linha(id, text, network: 'instagram', post_id: '1790')
    { id: id, network: network, author: "pessoa.#{id}", text: text, momento: 1.day.ago, post_id: post_id }
  end

  before do
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_return(classificador)
    allow(classificador).to receive(:decidir!) do |texto|
      { 'Me passa a receita?' => 'private', 'Que lindo!' => 'no_reply', 'Ninguém responde' => 'to_you' }[texto]
    end
  end

  it 'um comentário que receberia e um em que não se aplica, decididos com o "para quem" do dono e a legenda do post' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Ninguém responde'), linha('2', 'Que lindo!'),
                                                                         linha('3', 'Me passa a receita?'), linha('4', 'Que lindo!')] })

    expect(previa.call).to eq(status: 'ready', resposta: nil,
                              recebe: { id: '3', author: 'pessoa.3', text: 'Me passa a receita?', network: 'instagram' },
                              nao: { id: '2', author: 'pessoa.2', text: 'Que lindo!', network: 'instagram' })
    expect(Crm::MetaAds::ComentariosIa::Classificador).to have_received(:new)
      .with(care: an_object_having_attributes(para_quem: 'Quem pedir a receita'), legenda: 'Bolo de cenoura, receita no e-book',
            foto: nil, tela: true)
    expect(classificador).to have_received(:decidir!).exactly(3).times
  end

  it 'passado o tempo de busca, para de ler e mostra o que achou, em vez de estourar a requisição', :aggregate_failures do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Que lindo!'), linha('2', 'Que lindo!'),
                                                                         linha('3', 'Me passa a receita?')] })
    allow(previa).to receive(:agora).and_return(0, 1, 1, described_class::TEMPO_DE_BUSCA + 1)

    expect(previa.call).to include(status: 'ready', nao: include(id: '1'), recebe: { sample: true }, resposta: nil)
    expect(classificador).to have_received(:decidir!).with('Que lindo!', prazo: 8).once
  end

  it 'a leitura que não acaba a tempo não leva junto os exemplos já achados', :aggregate_failures do
    com_resposta = linha('2', 'Me passa a receita?').merge(respostas: [{ author: 'pessoa.9', text: 'Também quero' }])
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Que lindo!'), com_resposta] })
    allow(classificador).to receive(:decidir!) do |texto|
      raise Crm::MetaAds::ComentariosIa::Classificador::Indisponivel, 'ai_timeout' unless texto == 'Que lindo!'

      'no_reply'
    end

    expect(previa.call).to include(status: 'ready', nao: include(id: '1'), recebe: { sample: true }, resposta: nil)
  end

  # #2454: no anúncio nas duas redes, cada comentário usa a leitura da foto do post da própria rede, como o motor.
  it 'cada comentário decide com a leitura da foto do post da própria rede' do
    Crm::MetaAdsPostReading.create!(account: account, network: 'instagram', post_id: '1790', description: 'Foto no Instagram')
    Crm::MetaAdsPostReading.create!(account: account, network: 'facebook', post_id: '555_888', description: 'Foto no Facebook')
    no_facebook = linha('2', 'Me passa a receita?', network: 'facebook', post_id: '555_888')
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Que lindo!'), no_facebook] })

    previa.call

    expect(Crm::MetaAds::ComentariosIa::Classificador).to have_received(:new).with(hash_including(foto: 'Foto no Instagram')).once
    expect(Crm::MetaAds::ComentariosIa::Classificador).to have_received(:new).with(hash_including(foto: 'Foto no Facebook')).once
  end

  describe 'a resposta dentro de um comentário (#2454)' do
    let(:com_resposta) do
      linha('1', 'Que lindo!').merge(respostas: [{ author: 'pessoa.9', text: 'Me passa a receita?' }])
    end

    before { allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [com_resposta, linha('2', 'Me passa a receita?')] }) }

    it 'uma resposta, decidida com o comentário de cima, aparece dentro dele' do
      resultado = previa.call

      expect(resultado[:resposta]).to eq(author: 'pessoa.9', text: 'Me passa a receita?', network: 'instagram', kind: 'recebe',
                                         parent: { id: '1', author: 'pessoa.1', text: 'Que lindo!', network: 'instagram' })
      expect(classificador).to have_received(:decidir!).with('Me passa a receita?', pai: 'Que lindo!', prazo: be_between(1, 10))
      # Com o id, a tela põe a resposta dentro do cartão do comentário de cima, sem repetir o de cima.
      expect(resultado[:nao]).to eq(id: '1', author: 'pessoa.1', text: 'Que lindo!', network: 'instagram')
      expect(resultado[:recebe]).to include(id: '2')
    end
  end

  it 'sem comentário que receberia: um exemplo dito como exemplo; sem "não se aplica": nil' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Ninguém responde')] })

    expect(previa.call).to eq(status: 'ready', recebe: { sample: true }, nao: nil, resposta: nil)
  end

  it 'lê no máximo LIMITE comentários' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: Array.new(15) { |indice| linha(indice.to_s, 'Ninguém responde') } })

    previa.call

    expect(classificador).to have_received(:decidir!).exactly(described_class::LIMITE).times
  end

  it 'IA fora do ar: ai_unavailable, nunca uma prévia vazia que parece "ninguém recebe"' do
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Me passa a receita?')] })
    allow(classificador).to receive(:decidir!).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel.new('ai_unavailable'))

    expect(previa.call).to eq(status: 'ai_unavailable')
  end

  it 'leitura que não ficou pronta: devolve o status' do
    allow(fonte).to receive(:ler).and_return({ status: 'meta_unavailable', linhas: [] })

    expect(previa.call).to eq(status: 'meta_unavailable')
  end

  it 'com a flag desligada, o Classificador de verdade barra a IA e a prévia diz que a IA não está disponível' do
    allow(Crm::MetaAds::ComentariosIa::Classificador).to receive(:new).and_call_original
    allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'Me passa a receita?')] })

    expect(previa.call).to eq(status: 'ai_unavailable')
  end

  describe 'com a IA escrevendo as respostas (#2458)' do
    let(:base) { create(:crm_meta_ads_comment_care, account: account, note: 'Atendo até as 18h') }
    let(:inbox) { create(:inbox, account: account) }
    let(:escrita) { instance_double(Crm::MetaAds::ComentariosIa::Escrita) }
    let(:previa) do
      described_class.new(account: account, fonte: fonte, para_quem: 'Quem pedir a receita', base: base,
                          escrita: { assunto_proibido: 'reembolso', tom: 'mais formal' })
    end

    before do
      account.enable_features!(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
      allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new).and_return(escrita)
      allow(classificador).to receive(:decidir!) do |texto|
        { 'Me passa a receita?' => 'private', 'Que lindo!' => 'no_reply', 'E o reembolso?' => 'owner_topic' }[texto]
      end
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('1', 'E o reembolso?'), linha('2', 'Que lindo!'),
                                                                           linha('3', 'Me passa a receita?').merge(inbox_id: inbox.id)] })
    end

    it 'o exemplo que recebe leva o que a IA escreveria, pela caixa do comentário e com o que o dono escreveu', :aggregate_failures do
      allow(escrita).to receive(:textos).and_return(privado: 'Olá! A receita está no e-book.', publico: 'Enviei no direct.')

      resultado = previa.call

      expect(resultado[:recebe]).to include(id: '3', written: { dm: 'Olá! A receita está no e-book.', comment: 'Enviei no direct.' })
      expect(resultado[:dono]).to eq(id: '1', author: 'pessoa.1', text: 'E o reembolso?', network: 'instagram')
      expect(escrita).to have_received(:textos).with('private', comentario: 'Me passa a receita?')
      expect(Crm::MetaAds::ComentariosIa::Escrita).to have_received(:new)
        .with(care: an_object_having_attributes(note: 'Atendo até as 18h', assunto_proibido: 'reembolso', tom: 'mais formal'),
              inbox: inbox, legenda: 'Bolo de cenoura, receita no e-book', foto: nil)
    end

    # #3306: a mensagem com botão aceita 640 letras, e o motor manda a do dono quando a da IA não cabe.
    it 'o escrito que não cabe com o link ou o arquivo da tela aparece como sai: a mensagem do dono', :aggregate_failures do
      longo = 'a' * 650
      allow(escrita).to receive(:textos).and_return(privado: longo, publico: 'Enviei no direct.')
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('PK'), filename: 'tabela.xlsx')
      dm = lambda do |quem|
        described_class.new(account: account, fonte: fonte, para_quem: 'Quem pedir a receita', base: base, quem: quem).call[:recebe][:written][:dm]
      end

      expect(dm.call({})).to eq(longo)
      expect(dm.call({ button: { 'title' => 'Ver', 'url' => 'https://loja.com/' } })).to eq(base.message)
      expect(dm.call({ file: blob })).to eq(base.message)
      base.update!(file: blob)
      expect(dm.call({})).to eq(base.message)
      expect(dm.call({ file: nil })).to eq(longo)
      expect(base.reload.file).to be_attached
    end

    it 'a mensagem que o dono está escrevendo vale no lugar da gravada; sem ela, a gravada', :aggregate_failures do
      allow(escrita).to receive(:textos).and_return({})
      nova = described_class.new(account: account, fonte: fonte, para_quem: 'Quem pedir a receita', base: base, escrita: { message: 'Nova' })

      [nova, previa].each(&:call)

      [['Nova', nil], [base.message, 'reembolso']].each do |message, assunto|
        expect(Crm::MetaAds::ComentariosIa::Escrita).to have_received(:new)
          .with(hash_including(care: an_object_having_attributes(message: message, assunto_proibido: assunto)))
      end
    end

    it 'a escrita que não cabe na requisição não leva junto o exemplo', :aggregate_failures do
      stub_const("#{described_class}::TEMPO_TOTAL", 0.5)
      stub_const("#{described_class}::ESCRITA_MINIMA", 0)
      allow(escrita).to receive(:textos) { sleep 2 }

      expect(previa.call).to include(status: 'ready', nao: include(id: '2'), recebe: include(id: '3'))
      expect(escrita).to have_received(:textos).once
    end

    it 'sem tempo para escrever, nem pergunta ao agente', :aggregate_failures do
      stub_const("#{described_class}::TEMPO_TOTAL", described_class::ESCRITA_MINIMA)
      allow(escrita).to receive(:textos)

      expect(previa.call[:recebe]).to eq(id: '3', author: 'pessoa.3', text: 'Me passa a receita?', network: 'instagram')
      expect(escrita).not_to have_received(:textos)
    end

    it 'o agente não saberia: o exemplo diz que fica com o dono' do
      allow(escrita).to receive(:textos).and_return(dono: 'no_knowledge')

      expect(previa.call[:recebe]).to include(kept_for_owner: true)
    end

    it 'com o assunto proibido, segue procurando o exemplo do dono depois dos outros dois' do
      allow(escrita).to receive(:textos).and_return({})
      allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: [linha('2', 'Que lindo!'), linha('3', 'Me passa a receita?'),
                                                                           linha('1', 'E o reembolso?')] })

      expect(previa.call[:dono]).to include(id: '1')
    end

    describe 'a resposta no próprio comentário (#3306)' do
      let(:linhas) { [linha('1', 'Cobre bagagem?'), linha('2', 'Que lindo!'), linha('3', 'Vai para Marte?'), linha('4', 'Tem em Campinas?')] }

      def previa_com(modes)
        described_class.new(account: account, fonte: fonte, para_quem: '', base: base, quem: { modes: modes, agent_id: nil })
      end

      before do
        allow(fonte).to receive(:ler).and_return({ status: 'ready', linhas: linhas })
        allow(classificador).to receive(:decidir!) { |texto| texto == 'Que lindo!' ? 'no_reply' : 'public' }
      end

      it 'mostra a pergunta do post que o agente sabe responder, com a resposta, e ninguém que receberia', :aggregate_failures do
        allow(escrita).to receive(:textos).with('public', comentario: 'Cobre bagagem?').and_return(dono: 'no_knowledge')
        allow(escrita).to receive(:textos).with('public', comentario: 'Vai para Marte?').and_return(publico: 'Ainda não!', material: [])

        resultado = previa_com(['comment']).call

        expect(resultado).to include(recebe: nil, nao: include(id: '2'), dono: nil)
        expect(resultado[:publico]).to eq(id: '3', author: 'pessoa.3', text: 'Vai para Marte?', network: 'instagram', answer: 'Ainda não!')
        expect(classificador).to have_received(:decidir!).exactly(3).times
      end

      # #4039: não é "não precisava de resposta" nem o assunto proibido: fica com o dono, com o motivo certo.
      it 'só no comentário, quem pediu o que o post promete vira o exemplo `material`, sem ler comentário a mais', :aggregate_failures do
        allow(classificador).to receive(:decidir!) do |texto|
          { 'Cobre bagagem?' => 'material_request', 'Que lindo!' => 'no_reply' }.fetch(texto, 'public')
        end
        allow(escrita).to receive(:textos).and_return(publico: 'Ainda não!')

        resultado = previa_com(['comment']).call

        expect(resultado).to include(material: include(id: '1'), nao: include(id: '2'), publico: include(id: '3'), dono: nil)
        expect(classificador).to have_received(:decidir!).exactly(3).times
        expect(previa_com(%w[comment private]).call).not_to have_key(:material)
      end

      it 'depois de ESCRITAS_DO_PUBLICO sem o agente saber, para de tentar e vai sem exemplo' do
        allow(escrita).to receive(:textos).and_return(dono: 'no_knowledge')

        expect(previa_com(['comment']).call[:publico]).to be_nil
        expect(escrita).to have_received(:textos).exactly(described_class::ESCRITAS_DO_PUBLICO).times
      end

      it 'com os dois, o exemplo do privado continua; só no privado, não há `publico`', :aggregate_failures do
        allow(escrita).to receive(:textos).and_return(publico: 'Cobre sim!')

        expect(previa_com(%w[comment private]).call).to include(recebe: { sample: true }, publico: include(id: '1'))
        expect(previa_com(['private']).call).not_to have_key(:publico)
      end
    end

    it 'nas frases fixas (sem agente que possa escrever), o exemplo fica como antes' do
      allow(escrita).to receive(:textos).and_return({})

      expect(previa.call[:recebe]).to eq(id: '3', author: 'pessoa.3', text: 'Me passa a receita?', network: 'instagram')
    end
  end
end
