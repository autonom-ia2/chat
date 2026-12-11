require 'rails_helper'

# #3700: a descrição de uma foto fica gravada e todas as IAs a leem; de cartão e documento, ela diz o tipo, sem o número.
RSpec.describe Crm::Ai::VisionCaptioner do
  let(:account) { create(:account) }
  let(:mensagem) { create(:message, account: account) }
  let(:foto) do
    mensagem.attachments.create!(account: account, file_type: :image,
                                 file: fixture_file_upload(Rails.root.join('spec/assets/sample.png'), 'image/png'))
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  it 'pede o tipo do documento e proíbe copiar o número do cartão, o código de segurança e o CPF inteiro', :aggregate_failures do
    allow(cliente).to receive(:create).and_return(text: 'Foto de um cartão de crédito Visa.')

    expect(described_class.new(client: cliente).caption(foto)).to eq('Foto de um cartão de crédito Visa.')
    expect(cliente).to have_received(:create).with(hash_including(input: [hash_including(content: array_including(
      hash_including(text: described_class::PROMPT), hash_including(type: 'input_image')
    ))]))
    expect(described_class::PROMPT).to include('só os quatro últimos dígitos', 'nunca o número inteiro, o código de segurança nem a validade',
                                               'só os dois últimos dígitos')
  end

  it 'tira o número de cartão e o CPF que o modelo deixar escapar' do
    allow(cliente).to receive(:create).and_return(text: 'Cartão 4111 1111 1111 1111 e CNH com CPF 111.444.777-35.')

    expect(described_class.new(client: cliente).caption(foto))
      .to eq('Cartão [cartão final 1111] e CNH com CPF [número terminado em 35].')
  end
end
