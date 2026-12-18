require 'rails_helper'

# #3306: o primeiro privado é uma mensagem só. O arquivo, o link e o perfil vão em botões; sem nenhum, sai o texto de sempre.
RSpec.describe Crm::MetaAds::ComentariosIa::Mensagem do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:channel) { create(:channel_instagram, account: account) }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, message: 'Oi! Aqui está o catálogo.') }
  let(:link) { { 'title' => 'Ver o catálogo', 'url' => 'https://loja.com/catalogo' } }

  before { allow(Crm::MetaAds::ComentariosIa::PerfilDoInstagram).to receive(:url).and_return('https://www.instagram.com/loja/') }

  def direta(texto = nil, network: 'instagram')
    described_class.new(care, network: network, channel: channel).direta(texto)
  end

  def botoes(pronta)
    pronta[:modelo][:message].dig(:attachment, :payload, :buttons)
  end

  it 'sem arquivo, link nem convite: só o texto, como sempre foi' do
    expect(direta).to eq(text: 'Oi! Aqui está o catálogo.', modelo: nil)
    expect(direta('Oi, Carla!')).to eq(text: 'Oi, Carla!', modelo: nil)
  end

  it 'convite, arquivo e link: três botões, o texto com o convite e a mesma coisa por extenso', :aggregate_failures do
    care.update!(delivery: 'invite', invite_text: 'Segue a gente!', button: link)
    care.file.attach(io: StringIO.new('PK'), filename: 'tabela.xlsx', content_type: 'application/zip')
    pronta = direta('Oi, Carla!')

    expect(botoes(pronta)).to match([{ type: 'web_url', title: 'Baixar o arquivo', url: include('/arquivo/', 'lang=pt_BR') },
                                     { type: 'web_url', title: 'Ver o catálogo', url: 'https://loja.com/catalogo' },
                                     { type: 'web_url', title: 'Ver o perfil', url: 'https://www.instagram.com/loja/' }])
    expect(pronta[:modelo][:message].dig(:attachment, :payload, :text)).to eq("Oi, Carla!\n\nSegue a gente!")
    expect(pronta[:modelo][:texto]).to include('[Ver o catálogo](https://loja.com/catalogo)')
    expect(pronta[:text]).to include('Oi, Carla!', 'Ver o catálogo: https://loja.com/catalogo')
  end

  it 'no Facebook, o convite não entra: a Meta não deixa conferir nem seguir por ali' do
    care.update!(delivery: 'invite', invite_text: 'Segue a gente!')

    expect(direta(network: 'facebook')).to eq(text: 'Oi! Aqui está o catálogo.', modelo: nil)
  end

  it 'sem saber o @ do perfil, o convite vai no texto, sem o botão' do
    allow(Crm::MetaAds::ComentariosIa::PerfilDoInstagram).to receive(:url).and_return(nil)
    care.update!(delivery: 'invite', invite_text: 'Segue a gente!')

    expect(direta).to eq(text: "Oi! Aqui está o catálogo.\n\nSegue a gente!", modelo: nil)
  end

  it 'o que a IA escreveu e não cabe com o botão dá lugar à mensagem do dono' do
    care.update!(button: link)

    expect(direta('a' * 641)[:modelo][:message].dig(:attachment, :payload, :text)).to eq('Oi! Aqui está o catálogo.')
  end

  it 'o corpo que sai é o mesmo que a Prévia e o Testar mostram: o escrito, se couber com o convite', :aggregate_failures do
    mensagem = described_class.new(care, network: 'instagram', channel: channel)
    expect(mensagem.corpo('a' * 650)).to eq('a' * 650)

    care.update!(delivery: 'invite', invite_text: 'Segue a gente!')
    com_convite = described_class.new(care, network: 'instagram', channel: channel)
    expect(com_convite.corpo('a' * 630)).to eq('Oi! Aqui está o catálogo.')
    expect(com_convite.corpo('Oi, Carla!')).to eq('Oi, Carla!')
  end

  it 'por extenso, o convite sai antes do link; sem caber nem assim, não há saída sem botão', :aggregate_failures do
    care.update!(delivery: 'invite', invite_text: 'ã' * 300, button: link.merge('url' => "https://loja.com/#{'a' * 400}"))
    expect(direta[:text]).to include('https://loja.com/')
    expect(direta[:text]).not_to include('ã')

    care.update!(button: link.merge('url' => "https://loja.com/#{'a' * 1000}"))
    expect(direta[:text]).to be_nil
  end
end
