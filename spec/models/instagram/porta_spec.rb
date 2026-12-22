require 'rails_helper'

RSpec.describe Instagram::Porta do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }

  def porta(*tracos, **atributos)
    build(:instagram_porta, *tracos, account: account, inbox: inbox, **atributos)
  end

  it 'nasce em rascunho, desligada e sem dizer que leu o que está no Instagram', :aggregate_failures do
    nova = described_class.new

    expect(nova).to have_attributes(estado: 'rascunho', ligada: false, perguntas: [], sugestao: [], antes: nil, chegadas_count: 0)
  end

  it 'guarda a diferença entre não ter lido e não haver nada no Instagram' do
    salva = create(:instagram_porta, account: account, inbox: inbox)
    expect { salva.update!(antes: []) }.to change { salva.reload.antes }.from(nil).to([])
  end

  it 'recusa tipo e estado fora das listas', :aggregate_failures do
    expect(porta(tipo: 'story')).not_to be_valid
    expect(porta(estado: 'no_ar')).not_to be_valid
  end

  describe 'uma por lugar' do
    it 'aceita as perguntas e um link na mesma caixa, e recusa repetir cada um', :aggregate_failures do
      porta.save!
      porta(:link).save!

      expect(porta).not_to be_valid
      expect(porta(:link)).not_to be_valid
    end

    it 'aceita vários anúncios na mesma caixa, um por anúncio em cada conta', :aggregate_failures do
      porta(:anuncio, ad_id: '120').save!

      expect(porta(:anuncio, ad_id: '121')).to be_valid
      expect(porta(:anuncio, ad_id: '120')).not_to be_valid
      expect(build(:instagram_porta, :anuncio, account: create(:account), ad_id: '120')).to be_valid
    end

    it 'o banco recusa a repetida mesmo sem passar pela validação', :aggregate_failures do
      porta(:link).save!
      porta(:anuncio, ad_id: '120').save!

      [porta(:link), porta(:anuncio, ad_id: '120')].each do |repetida|
        expect { described_class.transaction(requires_new: true) { repetida.save!(validate: false) } }
          .to raise_error(ActiveRecord::RecordNotUnique)
      end
    end

    it 'só o anúncio leva o id de um anúncio', :aggregate_failures do
      expect(porta(:anuncio, ad_id: nil)).not_to be_valid
      expect(porta(:anuncio, ad_id: ' ')).not_to be_valid
      expect(porta(ad_id: '120')).not_to be_valid
      expect(porta(ad_id: '').ad_id).to be_nil
    end
  end

  describe 'o código do link' do
    it 'nasce com o link e é sempre nosso, mesmo quando alguém manda outro', :aggregate_failures do
      link = porta(:link, codigo: 'promo')
      link.save!

      expect(link.codigo).to start_with('c2y-')
      expect(link.codigo.length).to eq(20)
    end

    it 'não muda num link salvo', :aggregate_failures do
      link = porta(:link)
      link.save!

      expect(link.update(mensagem: 'Oi!')).to be(true)
      ['c2y-outro', nil].each { |codigo| expect(link.update(codigo: codigo)).to be(false) }
    end

    it 'não falta porque uma porta não vira outra' do
      perguntas = porta
      perguntas.save!

      expect(perguntas.update(tipo: 'link')).to be(false)
    end

    it 'não existe nas outras portas', :aggregate_failures do
      porta.save!

      expect(described_class.last.codigo).to be_nil
      expect(porta(:anuncio, codigo: 'c2y-x')).not_to be_valid
      expect(porta(:anuncio, codigo: ' ').codigo).to be_nil
    end
  end

  describe 'a mensagem de boas-vindas' do
    it 'é obrigatória para ligar', :aggregate_failures do
      expect(porta(:link, mensagem: ' ')).not_to be_valid
      expect(porta(:link, mensagem: nil, ligada: false)).to be_valid
    end

    it 'cabe em 300 letras e nos bytes do Instagram', :aggregate_failures do
      expect(porta(:link, mensagem: 'ã' * 300)).to be_valid
      expect(porta(:link, mensagem: 'a' * 301)).not_to be_valid
      expect(porta(:link, mensagem: '😀' * 251)).not_to be_valid
    end
  end

  [:perguntas, :sugestao].each do |campo|
    it "aceita em #{campo} até quatro perguntas escritas, de até 80 letras", :aggregate_failures do
      invalidas = [%w[a b c d e], ['a' * 81], ["#{'a' * 80} "], [' '], [1], { 'a' => 'b' }]

      expect(porta(campo => ['a' * 80, 'b', 'c', 'd'])).to be_valid
      invalidas.each { |lista| expect(porta(campo => lista)).not_to be_valid }
    end
  end

  # O limite de 80 é nosso: a que já estava no Instagram passa, para o dono poder ficar com a dele (#4012, PR 2).
  it 'aceita maior a pergunta que já estava no Instagram', :aggregate_failures do
    grupo = ->(texto) { [{ 'locale' => 'default', 'call_to_actions' => [{ 'question' => texto, 'payload' => 'x' }] }] }
    salva = create(:instagram_porta, account: account, inbox: inbox, antes: grupo.call('a' * 90))

    expect(salva.update(perguntas: ['b' * 90])).to be(false)
    # Trocar os conjuntos de lugar no mesmo salvamento também vale.
    expect(salva.update(perguntas: ['a' * 90], antes: grupo.call('c'))).to be(true)
    expect(salva.update(perguntas: ['a' * 90, 'b'])).to be(true)
  end

  it 'só vale para uma caixa do Instagram da mesma conta', :aggregate_failures do
    expect(porta(inbox: create(:inbox, account: account))).not_to be_valid
    expect(porta(inbox: create(:channel_instagram).inbox)).not_to be_valid
  end

  it 'sai com a caixa' do
    porta.save!

    expect { inbox.destroy! }.to change(described_class, :count).by(-1)
  end
end
