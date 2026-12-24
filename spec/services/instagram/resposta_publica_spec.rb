require 'rails_helper'

# #4059: a resposta no Instagram que saiu sem a confirmação da Meta não sai de novo, nos dois tipos de login. No do Facebook a cópia pode vir
# sem `from`: sem o id gravado, a releitura a tomaria por comentário de cliente, e a tela ofereceria enviar outra vez.
RSpec.describe Instagram::RespostaPublica do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:texto) { 'Temos sim! 😊' }

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  def responder(channel, conteudo = texto)
    described_class.new(channel, client: Instagram::CommentsClient.new(channel), user: user).enviar('c1', conteudo)
  end

  # `arroba`: o @ que a Meta diz para a resposta que veio sem `from`.
  def na_meta(host, *respostas)
    respostas.each do |resposta|
      stub_request(:get, %r{#{host}/v[\d.]+/#{resposta[:id]}\?})
        .to_return(status: 200, headers: json, body: { id: resposta[:id], username: resposta.fetch(:arroba, 'loja') }.to_json)
    end
    corpo = { data: respostas.map { |resposta| { timestamp: Time.current.iso8601, text: texto }.merge(resposta.except(:arroba)) } }
    stub_request(:get, %r{#{host}/v[\d.]+/c1/replies}).to_return(status: 200, headers: json, body: corpo.to_json)
  end

  def sem_confirmacao(host)
    stub_request(:post, %r{#{host}/v[\d.]+/c1/replies}).to_timeout
  end

  def gravadas
    Crm::MetaAdsCommentAction.where(action: 'page_reply').pluck(:comment_id)
  end

  {
    'login do Instagram' => { host: 'https://graph.instagram.com', login: 'instagram', page_id: nil, from: { id: '900', username: 'loja' } },
    'login do Facebook' => { host: 'https://graph.facebook.com', login: 'facebook', page_id: '700', from: nil }
  }.each do |nome, dados|
    describe nome do
      let(:host) { dados[:host] }
      let(:channel) do
        stub_request(:post, /subscribed_apps/).to_return(status: 200, headers: json, body: { success: true }.to_json)
        create(:channel_instagram, account: account, instagram_id: '900', provider_name: 'loja', login: dados[:login],
                                   page_id: dados[:page_id])
      end
      let(:publicada) { { id: 'r1', from: dados[:from] }.compact }

      it 'a confirmação se perdeu e a resposta saiu: acha, grava o id e vale como enviada' do
        sem_confirmacao(host)
        na_meta(host, publicada)

        expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r1' })
        expect(gravadas).to eq(%w[r1])

        # A releitura, mesmo sem o `from` e sem a cópia de cima, a vê como da conta: o comentário não espera mais.
        lida = [{ 'id' => 'c1', 'from' => { 'id' => '501' }, 'replies' => { 'data' => [{ 'id' => 'r1', 'text' => texto }] } }]
        fios = Crm::MetaAds::InstagramCommentThreads.build(lida, channel, account.id)
        expect(fios.own?(fios.replies(lida.first).sole)).to be(true)
      end

      it 'só apareceu na Meta depois: "Enviar de novo" a encontra e não manda a segunda' do
        envio = sem_confirmacao(host)
        na_meta(host)
        expect(responder(channel)).to have_attributes(ok: false, http_code: nil)

        na_meta(host, publicada)
        expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r1' })
        expect(envio).to have_been_made.once
        expect(gravadas).to eq(%w[r1])
      end

      it 'com outro texto e a primeira já publicada: a segunda não sai, e a releitura diz que o comentário já foi respondido' do
        envio = sem_confirmacao(host)
        na_meta(host)
        responder(channel)

        na_meta(host, publicada)
        expect(responder(channel, 'Outro texto')).to have_attributes(ok: false, transient?: true)
        expect(envio).to have_been_made.once
        expect(gravadas).to eq(%w[r1])
      end
    end
  end

  describe 'o que não é a resposta desta tentativa' do
    let(:host) { 'https://graph.instagram.com' }
    let(:channel) { create(:channel_instagram, account: account, instagram_id: '900', provider_name: 'loja') }

    it 'a de outra pessoa, a de antes, a de outro texto e a já confirmada não contam: a pessoa pode enviar de novo' do
      Crm::MetaAdsCommentAction.record_reply(account: account, ad_id: nil, reply_id: 'r0', user: user)
      sem_confirmacao(host)
      na_meta(host, { id: 'r0' }, { id: 'r2', from: { id: '501', username: 'ana' } }, { id: 'r3', timestamp: 1.hour.ago.iso8601 },
              { id: 'r4', text: 'Oi' })

      expect(responder(channel).ok).to be(false)

      novo = stub_request(:post, %r{#{host}/v[\d.]+/c1/replies}).to_return(status: 200, headers: json, body: { id: 'r5' }.to_json)
      expect(responder(channel).ok).to be(true)
      expect(novo).to have_been_made.times(2)
      expect(gravadas).to match_array(%w[r0 r5])
    end

    it 'igual e na mesma hora, sem o autor, mas com o @ de outra pessoa: não é a da conta' do
      stub_request(:get, %r{#{host}/v[\d.]+/me\?}).to_return(status: 200, headers: json, body: { username: 'loja' }.to_json)
      sem_confirmacao(host)
      na_meta(host, { id: 'r6', arroba: 'ana' })

      expect(responder(channel).ok).to be(false)
      expect(gravadas).to be_empty
    end

    it 'a conta trocou de @: a resposta com o @ de agora é a dela' do
      stub_request(:get, %r{#{host}/v[\d.]+/me\?}).to_return(status: 200, headers: json, body: { username: 'loja.nova' }.to_json)
      sem_confirmacao(host)
      na_meta(host, { id: 'r7', arroba: 'loja.nova' })

      expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r7' })
    end

    it 'não deu para procurar a primeira: a segunda não sai, e a tentativa continua valendo' do
      envio = sem_confirmacao(host)
      stub_request(:get, %r{#{host}/v[\d.]+/c1/replies}).to_return(status: 500, body: '')
      2.times { expect(responder(channel)).to have_attributes(ok: false, transient?: true) }
      expect(envio).to have_been_made.once

      na_meta(host, { id: 'r1' })
      expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r1' })
      expect(envio).to have_been_made.once
    end

    it 'não deu para saber de quem é a resposta igual: nem vale como a da conta, nem libera outra' do
      envio = sem_confirmacao(host)
      na_meta(host, { id: 'r8', arroba: 'loja.nova' })
      stub_request(:get, %r{#{host}/v[\d.]+/r8\?}).to_return(status: 500, body: '')
      2.times { expect(responder(channel).ok).to be(false) }

      # O @ de quem escreveu veio, e o de agora da conta, não.
      na_meta(host, { id: 'r8', arroba: 'loja.nova' })
      stub_request(:get, %r{#{host}/v[\d.]+/me\?}).to_return(status: 500, body: '')
      expect(responder(channel).ok).to be(false)

      expect(envio).to have_been_made.once
      expect(gravadas).to be_empty
    end

    describe 'a Meta confirmou, e a nossa resposta não chegou ao navegador' do
      let!(:envio) do
        stub_request(:post, %r{#{host}/v[\d.]+/c1/replies}).to_return({ status: 200, headers: json, body: { id: 'r1' }.to_json },
                                                                      { status: 200, headers: json, body: { id: 'r9' }.to_json })
      end

      before do
        responder(channel)
        na_meta(host, { id: 'r1' }, { id: 'r9' })
      end

      it 'o mesmo pedido outra vez devolve a que já está lá, sem mandar nem gravar de novo' do
        expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r1' })
        expect(envio).to have_been_made.once
        expect(gravadas).to eq(%w[r1])
      end

      it 'outro texto sai; o mesmo, depois de apagado no Instagram, também' do
        expect(responder(channel, 'Outro texto').data['id']).to eq('r9')
        stub_request(:get, %r{#{host}/v[\d.]+/r9\?}).to_return(status: 400, headers: json, body: { error: { code: 100, error_subcode: 33 } }.to_json)
        expect(responder(channel, 'Outro texto').ok).to be(true)
        expect(envio).to have_been_made.times(3)
      end

      it 'sem conseguir conferir se ela está lá, não manda outra' do
        [{ status: 500, body: '' }, { status: 400, headers: json, body: { error: { code: 100 } }.to_json }].each do |sem_leitura|
          stub_request(:get, %r{#{host}/v[\d.]+/r1\?}).to_return(sem_leitura)
          expect(responder(channel).ok).to be(false)
        end
        expect(envio).to have_been_made.once
      end

      it 'a mesma frase para outra pessoa do mesmo fio é outro envio' do
        cliente = Instagram::CommentsClient.new(channel)
        para = ->(quem) { described_class.new(channel, client: cliente, user: user).enviar('c1', texto, a_quem: quem) }

        expect(para.call('r20').data['id']).to eq('r9')
        expect(envio).to have_been_made.twice
        expect(para.call('r20').ok).to be(true)
        expect(envio).to have_been_made.twice
      end
    end

    it 'a recusa da Meta (4xx) é certeza: não procura nem lembra' do
      stub_request(:post, %r{#{host}/v[\d.]+/c1/replies}).to_return(status: 400, headers: json, body: { error: { code: 100 } }.to_json)
      procura = na_meta(host)

      2.times { expect(responder(channel).ok).to be(false) }
      expect(procura).not_to have_been_made
    end

    it 'a requisição cortada no meio do envio também é lembrada' do
      cliente = instance_double(Instagram::CommentsClient)
      allow(cliente).to receive(:reply).and_raise(RuntimeError, 'cortada')
      expect { described_class.new(channel, client: cliente, user: user).enviar('c1', texto) }.to raise_error('cortada')

      envio = sem_confirmacao(host)
      na_meta(host, { id: 'r1' })
      expect(responder(channel)).to have_attributes(ok: true, data: { 'id' => 'r1' })
      expect(envio).not_to have_been_made
    end

    it 'nunca guarda o texto' do
      sem_confirmacao(host)
      na_meta(host)
      allow(Rails.cache).to receive(:write).and_call_original

      responder(channel)

      expect(Rails.cache).to have_received(:write) { |_chave, valor, **| expect(valor.to_s).not_to include('Temos') }
    end
  end
end
