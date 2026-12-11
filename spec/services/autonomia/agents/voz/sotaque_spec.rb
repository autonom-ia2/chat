require 'rails_helper'

# #3662 — os três modos de sotaque da agente de voz no GPT-Live: o padrão, o que a conta escolhe e o do DDD de quem liga.
RSpec.describe Autonomia::Agents::Voz::Sotaque do
  def agente(sotaque = nil, voz: nil)
    Struct.new(:name, :config).new('Bia', { 'voice' => voz, 'calls' => { 'sotaque' => sotaque }.compact }.compact)
  end

  def conversa(telefone)
    Struct.new(:contact).new(Struct.new(:phone_number).new(telefone))
  end

  def secao_do_ddd(telefone, voz: nil)
    described_class.para(agente({ 'modo' => 'ddd' }, voz: voz), conversa(telefone))
  end

  let(:padrao) { described_class.para(agente) }

  describe 'o mapa do DDD para o sotaque' do
    def do_telefone(telefone)
      Autonomia::Agents::Voz::SotaquePorDdd.do_contato(conversa(telefone).contact)
    end

    it 'cada região fala o sotaque decidido para ela' do
      {
        'porto_alegre' => %w[51 53 54 55], 'florianopolis' => %w[48], 'curitiba' => %w[41 42 43 44 45 46 47 49],
        'sao_paulo' => %w[11 12 13], 'piracicaba' => %w[14 15 16 17 18 19], 'rio_de_janeiro' => %w[21 22 24],
        'belo_horizonte' => %w[31 32 33 34 35 37 38 27 28 62 64], 'salvador' => %w[71 73 74 75 77 79],
        'recife' => %w[81 87 82 83 84], 'fortaleza' => %w[85 88 86 89 98 99]
      }.each do |sotaque, ddds|
        ddds.each { |ddd| expect(do_telefone("+55#{ddd}987654321")).to eq(sotaque), "DDD #{ddd}" }
      end
    end

    it 'Distrito Federal, Mato Grosso, Mato Grosso do Sul, Tocantins e o Norte não têm sotaque no mapa' do
      %w[61 65 66 67 63 68 69 91 93 94 92 97 95 96].each { |ddd| expect(do_telefone("+55#{ddd}987654321")).to be_nil, "DDD #{ddd}" }
    end

    it 'todo sotaque do mapa tem bloco' do
      expect(Autonomia::Agents::Voz::SotaquePorDdd::DDDS.values.uniq).to match_array(described_class::BLOCOS.keys)
    end

    it 'telefone fixo, número de fora do Brasil e contato sem telefone' do
      expect(do_telefone('+555133334444')).to eq('porto_alegre')
      # O 5 do começo é do código do país (+1), não do Brasil.
      expect(do_telefone('+15551234567')).to be_nil
      expect(do_telefone('+351912345678')).to be_nil
      expect(do_telefone(nil)).to be_nil
      expect(do_telefone('')).to be_nil
    end
  end

  describe 'no padrão' do
    it 'é o paulistano da capital, sem cena de região' do
      expect(padrao).to include('Você fala como uma atendente da capital paulista fala.', 'sotaque paulistano da capital',
                                'o jeito de falar de São Paulo')
      expect(padrao).not_to include('os clientes de')
    end

    it 'o modo que não existe e a regra sem sotaque caem no padrão' do
      expect(described_class.para(agente({ 'modo' => 'outro', 'escolhido' => 'recife' }))).to eq(padrao)
      expect(described_class.para(Struct.new(:name, :config).new('Bia', {}))).to eq(padrao)
    end
  end

  describe 'quando a conta escolhe o sotaque' do
    let(:escolhido) { described_class.para(agente({ 'modo' => 'escolher', 'escolhido' => 'belo_horizonte' }), conversa('+5551987654321')) }

    it 'a agente atende os clientes da região escolhida, com o bloco e o lembrete do sotaque' do
      expect(escolhido).to include('Você atende por telefone os clientes de Belo Horizonte e região.',
                                   'Você fala como uma atendente de Belo Horizonte fala, do jeito de quem é de lá.',
                                   'sotaque mineiro urbano de Belo Horizonte', 'o jeito de falar de Belo Horizonte')
    end

    it 'não afirma de onde é quem liga, e o DDD de quem liga não muda o sotaque' do
      expect(escolhido).not_to include('quem está ligando agora é de lá', 'Porto Alegre')
    end

    it 'a cidade só orienta o jeito de falar: a agente não a cita nem põe a empresa lá' do
      expect(escolhido).to include('não diga que a empresa fica lá', 'não diga onde nasceu ou mora')
    end

    it 'sem sotaque escolhido, ou com um que não existe, fica o padrão' do
      expect(described_class.para(agente({ 'modo' => 'escolher' }))).to eq(padrao)
      expect(described_class.para(agente({ 'modo' => 'escolher', 'escolhido' => 'não existe' }))).to eq(padrao)
    end
  end

  describe 'pelo DDD de quem liga' do
    it 'quem liga do Rio Grande do Sul ouve o gaúcho, com a cena em quem liga' do
      gaucho = secao_do_ddd('+5551987654321')

      expect(gaucho).to include('Você atende por telefone os clientes de Porto Alegre e região: quem está ligando agora é de lá.',
                                'Você fala como uma atendente de Porto Alegre fala, do jeito de quem é de lá.',
                                'sotaque gaúcho urbano de Porto Alegre', 'o jeito de falar de Porto Alegre',
                                'não diga que a empresa fica lá')
      expect(gaucho).not_to include('São Paulo')
    end

    it 'o sotaque guardado da última escolha não vale no modo do DDD' do
      agent = agente({ 'modo' => 'ddd', 'escolhido' => 'recife' })

      expect(described_class.para(agent, conversa('+5571987654321'))).to include('Salvador')
      expect(described_class.para(agent, conversa('+5571987654321'))).not_to include('Recife')
    end

    it 'quem liga de São Paulo capital ouve o padrão' do
      expect(secao_do_ddd('+5511987654321')).to eq(padrao)
    end

    it 'contato sem telefone visível, número de fora do Brasil, DDD sem sotaque e ligação sem conversa: o padrão' do
      [nil, '', '+15551234567', '+5561987654321', '+5592987654321'].each do |telefone|
        expect(secao_do_ddd(telefone)).to eq(padrao), telefone.inspect
      end
      expect(described_class.para(agente({ 'modo' => 'ddd' }))).to eq(padrao)
    end
  end

  describe 'na voz masculina' do
    let(:masculino) { described_class.para(agente(voz: 'masculina')) }

    it 'é sempre o padrão, em qualquer modo' do
      expect(masculino).to include("Você fala como #{described_class::JEITO_MASCULINO} fala.", 'sotaque paulistano da capital')
      expect(described_class.para(agente({ 'modo' => 'escolher', 'escolhido' => 'recife' }, voz: 'masculina'))).to eq(masculino)
      expect(secao_do_ddd('+5551987654321', voz: 'masculina')).to eq(masculino)
    end
  end

  it 'os sotaques que a conta escolhe são todos, menos o padrão' do
    expect(described_class::ESCOLHIVEIS).to eq(described_class::BLOCOS.keys - ['sao_paulo'])
    expect(described_class::ESCOLHIVEIS.size).to eq(9)
  end
end
