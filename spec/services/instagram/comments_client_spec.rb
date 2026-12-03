require 'rails_helper'

# Comentários do Instagram pela Graph do login do Instagram (#2196): o token da caixa vai só na query da chamada e
# nunca no log; erro da Meta vira Result com o código, para quem chama separar falta de permissão de falha passageira.
RSpec.describe Instagram::CommentsClient do
  subject(:client) { described_class.new(channel) }

  let(:channel) { create(:channel_instagram, instagram_id: '17841400000000001') }
  let(:base) { 'https://graph.instagram.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }

  it 'lista os comentários da mídia com as respostas, seguindo o cursor' do
    request = stub_request(:get, "#{base}/1790000000000001/comments")
              .with(query: hash_including('access_token' => channel.access_token, 'after' => 'C1', 'limit' => '25'))
              .to_return(status: 200, headers: json,
                         body: { data: [{ id: '1', text: 'Tem M?' }], paging: { cursors: { after: 'C2' }, next: 'x' } }.to_json)

    result = client.comments('1790000000000001', after: 'C1')

    expect(result.ok).to be(true)
    expect(result.data['data'].first['text']).to eq('Tem M?')
    expect(request.with(query: hash_including('fields' => described_class::COMMENT_FIELDS))).to have_been_made
  end

  # #2454, revisão da Agentes IA: a leitura da foto roda dentro da requisição; quem chama dá um prazo menor.
  it 'com um prazo menor, a Meta que não responde nele vira falha de rede, sem subir' do
    allow(HTTParty).to receive(:get).and_call_original
    stub_request(:get, "#{base}/1790000000000001").with(query: hash_including({})).to_timeout

    result = described_class.new(channel, timeout: 3).media('1790000000000001')

    expect(HTTParty).to have_received(:get).with(anything, hash_including(timeout: 3))
    expect(result).to have_attributes(ok: false, http_code: nil)
    expect(result.transient?).to be(true)
  end

  it 'lê a legenda da mídia, para a IA saber do que o comentário fala (#2424)' do
    stub_request(:get, "#{base}/1790000000000001").with(query: hash_including('fields' => 'caption'))
                                                  .to_return(status: 200, headers: json, body: { caption: 'Promo de verão', id: '1' }.to_json)

    expect(client.caption('1790000000000001').data).to include('caption' => 'Promo de verão')
  end

  it 'manda botões no privado, escreve a quem já falou e lê quem segue e o @ do perfil (#3306)', :aggregate_failures do
    botoes = { attachment: { type: 'template' } }
    privado = stub_request(:post, "#{base}/17841400000000001/messages")
              .with(query: hash_including({}), body: { recipient: { comment_id: '1' }, message: botoes }.to_json)
              .to_return(status: 200, body: { message_id: 'm1' }.to_json, headers: json)
    direto = stub_request(:post, "#{base}/17841400000000001/messages")
             .with(query: hash_including({}), body: { recipient: { id: '9' }, message: botoes }.to_json)
             .to_return(status: 200, body: { message_id: 'm2' }.to_json, headers: json)
    stub_request(:get, "#{base}/9").with(query: hash_including('fields' => 'is_user_follow_business'))
                                   .to_return(status: 200, body: { is_user_follow_business: false, id: '9' }.to_json, headers: json)
    stub_request(:get, "#{base}/me").with(query: hash_including('fields' => 'username'))
                                    .to_return(status: 200, body: { username: 'loja' }.to_json, headers: json)

    client.private_reply('1', botoes)
    client.send_message('9', botoes)

    expect(privado).to have_been_made
    expect(direto).to have_been_made
    expect(client.follows_business('9').data).to include('is_user_follow_business' => false)
    expect(client.username.data).to include('username' => 'loja')
  end

  it 'responde em público, oculta, apaga e manda a resposta no privado pelo id do comentário' do
    reply = stub_request(:post, "#{base}/1/replies").with(query: { 'access_token' => channel.access_token },
                                                          body: 'message=Temos%20sim',
                                                          headers: { 'Content-Type' => 'application/x-www-form-urlencoded' })
                                                    .to_return(status: 200, body: { id: '2' }.to_json, headers: json)
    hide = stub_request(:post, "#{base}/1").with(query: hash_including('hide' => 'true'))
                                           .to_return(status: 200, body: { success: true }.to_json, headers: json)
    delete = stub_request(:delete, "#{base}/1").with(query: hash_including({}))
                                               .to_return(status: 200, body: { success: true }.to_json, headers: json)
    private_reply = stub_request(:post, "#{base}/17841400000000001/messages")
                    .with(query: hash_including({}), body: { recipient: { comment_id: '1' }, message: { text: 'Oi!' } }.to_json)
                    .to_return(status: 200, body: { recipient_id: '9', message_id: 'm1' }.to_json, headers: json)

    expect(client.reply('1', 'Temos sim').data).to eq('id' => '2')
    expect(client.hide('1', hidden: true).ok).to be(true)
    expect(client.delete('1').ok).to be(true)
    expect(client.private_reply('1', 'Oi!').data).to eq('recipient_id' => '9', 'message_id' => 'm1')
    expect([reply, hide, delete, private_reply]).to all(have_been_requested.once)
  end

  # #2406: a caixa do login único fala com graph.facebook.com, e a resposta no privado sai pela Página.
  it 'no login do Facebook usa graph.facebook.com e manda o privado pela Página' do
    facebook = create(:channel_instagram, instagram_id: '17841400000000002', login: 'facebook', page_id: '104000000000001')
    facebook_base = 'https://graph.facebook.com/v22.0'
    read = stub_request(:get, "#{facebook_base}/1").with(query: hash_including({}))
                                                   .to_return(status: 200, body: { id: '1' }.to_json, headers: json)
    private_reply = stub_request(:post, "#{facebook_base}/104000000000001/messages").with(query: hash_including({}))
                                                                                    .to_return(status: 200, body: {}.to_json, headers: json)

    client = described_class.new(facebook)
    client.comment('1')
    client.private_reply('1', 'Oi!')

    expect([read, private_reply]).to all(have_been_requested.once)
  end

  it 'falta de permissão vem com o código e sem o token no log' do
    stub_request(:get, %r{#{base}/1790000000000001/comments})
      .to_return(status: 400, headers: json, body: { error: { code: 10, message: "sem permissão #{channel.access_token}" } }.to_json)
    allow(Rails.logger).to receive(:warn)

    result = client.comments('1790000000000001')

    expect(result.ok).to be(false)
    expect(result.scope_error?).to be(true)
    expect(Rails.logger).to have_received(:warn).with(satisfy { |line| line.exclude?(channel.access_token) })
  end

  # #2327: a mensagem de erro da Meta pode repetir o texto enviado; o log leva só o caminho, o HTTP e o código.
  it 'erro da Meta não leva a mensagem dela ao log' do
    error = { error: { code: 100, message: 'Texto: Oi, Carla' } }
    stub_request(:post, "#{base}/1/replies").with(query: hash_including({})).to_return(status: 400, headers: json, body: error.to_json)
    allow(Rails.logger).to receive(:warn)

    expect(client.reply('1', 'Oi, Carla')).to have_attributes(ok: false, error_code: 100)
    expect(Rails.logger).to have_received(:warn).with('[InstagramComments] POST 1/replies http=400 code=100')
  end

  # #2454: a recusa do privado em resposta é decidida e gravada pelo código e pelo subcódigo, nunca pela mensagem.
  it 'recusa da Meta vem com o código e o subcódigo' do
    error = { error: { code: 10, error_subcode: 2_534_023, message: 'Fora da janela' } }
    stub_request(:post, "#{base}/#{channel.instagram_id}/messages").with(query: hash_including({}))
                                                                   .to_return(status: 400, headers: json, body: error.to_json)

    expect(client.private_reply('1', 'Oi')).to have_attributes(ok: false, error_code: 10, error_subcode: 2_534_023)
  end

  it 'falha de rede vira resultado passageiro, sem levantar' do
    stub_request(:get, %r{#{base}/1790000000000001/comments}).to_raise(Errno::ECONNRESET)

    result = client.comments('1790000000000001')

    expect(result.ok).to be(false)
    expect(result.transient?).to be(true)
  end

  it 'erro de rede vira resultado sem http_code; erro nosso sobe' do
    stub_request(:post, %r{graph\.instagram\.com/v22\.0/18000000000000001/replies}).to_timeout
    expect(client.reply('18000000000000001', 'Oi')).to have_attributes(ok: false, http_code: nil)

    [Net::ProtocolError, Zlib::DataError, HTTParty::RedirectionTooDeep.new(nil)].each do |error|
      allow(HTTParty).to receive(:post).and_raise(error)
      expect(client.reply('18000000000000001', 'Oi')).to have_attributes(ok: false, http_code: nil)
    end

    allow(HTTParty).to receive(:post).and_raise(NoMethodError)
    expect { client.reply('18000000000000001', 'Oi') }.to raise_error(NoMethodError)
  end
end
