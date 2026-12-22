require 'rails_helper'

# O link do Direct do lado da tela (#4012): nasce pronto, e avisa quando o @ que está nele mudou.
RSpec.describe Instagram::Portas::Link do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:channel_instagram, account: account, provider_name: 'lojaexemplo').inbox }
  let(:cliente) { instance_double(Instagram::CommentsClient) }

  before { allow(Instagram::CommentsClient).to receive(:new).and_return(cliente) }

  # Cada abertura da tela é um objeto novo.
  def link
    described_class.new(inbox)
  end

  def no_instagram(arroba, code: nil)
    allow(cliente).to receive(:username).and_return(
      Meta::AdsGraphClient::Result.new(ok: arroba.present?, http_code: arroba ? 200 : 400, error_code: code, data: arroba && { 'username' => arroba })
    )
  end

  it 'nasce pronto, ligado e com o nosso código, uma vez só', :aggregate_failures do
    no_instagram('lojaexemplo')
    tela = link.na_tela
    porta = Instagram::Porta.find_by!(inbox: inbox, tipo: 'link')

    expect(porta).to be_ligada
    expect(tela).to include(endereco: 'ig.me/m/lojaexemplo', url: "https://ig.me/m/lojaexemplo?ref=#{porta.codigo}", antigo: nil,
                            chegadas: 0, agente: nil, mensagem: porta.mensagem)
    expect(link.na_tela[:url]).to eq(tela[:url])
  end

  it 'o @ mudou depois de copiado: mostra o antigo até o dono trocar', :aggregate_failures do
    no_instagram('lojaexemplo')
    link.copiado!
    no_instagram('lojanova')
    # Copiar o novo não é dizer que trocou o antigo.
    link.copiado!
    expect(link.na_tela).to include(endereco: 'ig.me/m/lojanova', antigo: 'ig.me/m/lojaexemplo')

    link.trocado!
    expect(link.na_tela).to include(endereco: 'ig.me/m/lojanova', antigo: nil)
  end

  it 'o Instagram parou de responder depois da mudança: o endereço antigo não volta, e o aviso fica', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    no_instagram('lojanova')
    link.copiado!('lojaexemplo')
    link.na_tela

    travel 2.hours do
      no_instagram(nil)
      expect(link.na_tela).to include(endereco: 'ig.me/m/lojanova', antigo: 'ig.me/m/lojaexemplo')
    end
  end

  it 'guarda o @ que a pessoa levou, mesmo que ele tenha mudado com a tela aberta', :aggregate_failures do
    no_instagram('lojanova')
    link.copiado!('lojaexemplo')
    expect(link.na_tela).to include(endereco: 'ig.me/m/lojanova', antigo: 'ig.me/m/lojaexemplo')

    # O que não é nome de usuário não entra: vale o de agora.
    link.trocado!('loja nova/<b>')
    expect(link.porta.arroba).to eq('lojanova')
  end

  it 'só aceita texto na mensagem', :aggregate_failures do
    [nil, false, 12, '  '].each { |texto| expect { link.salvar!(texto) }.to raise_error(ActiveRecord::RecordInvalid) }
  end

  it 'quem nunca levou o link não vê aviso' do
    no_instagram('lojaexemplo')
    link.na_tela
    no_instagram('lojanova')

    expect(link.na_tela).to include(endereco: 'ig.me/m/lojanova', antigo: nil)
  end

  it 'o Instagram não respondeu: vale o último que conhecemos, sem aviso', :aggregate_failures do
    no_instagram(nil)
    expect(link.na_tela).to include(endereco: 'ig.me/m/lojaexemplo', antigo: nil)

    inbox.channel.update!(provider_name: nil)
    expect(link.na_tela).to include(endereco: nil, url: nil)
  end

  it 'o login venceu: a caixa pede para entrar de novo, e o link continua', :aggregate_failures do
    no_instagram(nil, code: 190)

    expect(link.na_tela[:endereco]).to eq('ig.me/m/lojaexemplo')
    expect(inbox.channel).to be_reauthorization_required
  end

  it 'recusa a mensagem vazia ou comprida demais', :aggregate_failures do
    ['', ' ', nil, 'a' * 301].each { |texto| expect { link.salvar!(texto) }.to raise_error(ActiveRecord::RecordInvalid) }

    link.salvar!(' Bem-vindo! ')
    expect(link.porta.mensagem).to eq('Bem-vindo!')
  end
end
