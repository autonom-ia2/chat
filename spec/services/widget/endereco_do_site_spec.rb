require 'rails_helper'

# #3931 — o site de um endereço e "é o mesmo site?", pela mesma regra da tela (enderecoDoSite.js).
RSpec.describe Widget::EnderecoDoSite do
  describe '.site' do
    {
      'https://www.lojaexemplo.com.br/' => 'lojaexemplo.com.br',
      'lojaexemplo.com.br' => 'lojaexemplo.com.br',
      '  LojaExemplo.com.br/produtos?x=1 ' => 'lojaexemplo.com.br',
      'http://WWW.LojaExemplo.com.br:8080/a' => 'lojaexemplo.com.br',
      'https://loja.lojaexemplo.com.br' => 'loja.lojaexemplo.com.br',
      'https://açaí.com.br' => 'xn--aa-4iaz.com.br',
      'loja exemplo' => nil,
      'lojaexemplo.com.br:porta' => nil,
      'https://' => nil,
      'https://%E0.com' => nil,
      '' => nil,
      nil => nil
    }.each do |endereco, site|
      it "lê #{endereco.inspect} como #{site.inspect}" do
        expect(described_class.site(endereco)).to eq(site)
      end
    end
  end

  describe '.para_ler' do
    it 'mostra o acento do domínio, e nil quando não dá para ler', :aggregate_failures do
      expect(described_class.para_ler('https://www.xn--aa-4iaz.com.br')).to eq('açaí.com.br')
      expect(described_class.para_ler('https://www.loja.com.br')).to eq('loja.com.br')
      expect(described_class.para_ler('loja exemplo')).to be_nil
    end
  end

  describe '.mesmo_site?' do
    it 'conta o mesmo domínio, com ou sem www, e uma parte dele', :aggregate_failures do
      expect(described_class.mesmo_site?('https://loja.com.br', 'https://www.loja.com.br')).to be(true)
      expect(described_class.mesmo_site?('https://www.loja.com.br', 'Loja.com.br/inicio')).to be(true)
      expect(described_class.mesmo_site?('https://blog.loja.com.br', 'loja.com.br')).to be(true)
    end

    it 'não conta o domínio parecido, o de cima, o de outra terminação nem o que não dá para ler', :aggregate_failures do
      expect(described_class.mesmo_site?('https://naoeloja.com.br', 'loja.com.br')).to be(false)
      expect(described_class.mesmo_site?('https://loja.com.br', 'blog.loja.com.br')).to be(false)
      expect(described_class.mesmo_site?('https://loja.com.br.golpe.com', 'loja.com.br')).to be(false)
      expect(described_class.mesmo_site?('https://loja.com.br', 'Minha Loja')).to be(false)
      expect(described_class.mesmo_site?('https://loja.com.br', '')).to be(false)
    end
  end
end
