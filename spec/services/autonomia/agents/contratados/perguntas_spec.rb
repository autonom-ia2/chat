require 'rails_helper'

# #3505 — o que o agente contratado pergunta para cotar: o mínimo fixo e as perguntas que a corretora liga.
RSpec.describe Autonomia::Agents::Contratados::Perguntas do
  def agente(modelo, perguntas = nil)
    marca = { 'modelo' => modelo, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    marca['perguntas'] = perguntas unless perguntas.nil?
    Autonomia::Agents::Agent.new(config: { 'contratado' => marca })
  end

  it 'cada pergunta ligável diz ao agente o campo da cotação; as fixas são o mínimo de hoje' do
    described_class::CATALOGO.each_value do |itens|
      itens.each do |item|
        expect(item['instrucao'].present?).to be(item['fixa'] != true)
      end
    end
    expect(described_class.ligaveis('seguro_auto_justos'))
      .to eq(%w[cep_residencia menor_de_24 condutor_principal leilao modificado uso carro_reserva_maior franquia_menor
                mais_terceiros morte_e_invalidez vidros lataria buracos residencial])
    expect(described_class.ligaveis('seguro_viagem_universal')).to eq(%w[motivo anuais])
  end

  describe '.conferir' do
    it 'devolve os ids na ordem do catálogo' do
      expect(described_class.conferir('seguro_auto_justos', %w[uso menor_de_24])).to eq(%w[menor_de_24 uso])
      expect(described_class.conferir('seguro_auto_justos', [])).to eq([])
    end

    it 'recusa: fixa, de outro modelo, inventada ou fora de uma lista' do
      [%w[placa], %w[motivo], %w[garagem], 'uso', false, nil].each do |pedido|
        expect(described_class.conferir('seguro_auto_justos', pedido)).to be_nil
      end
    end
  end

  describe '.ligadas' do
    it 'o contratado de antes, sem a chave, não tem nenhuma; id que saiu do catálogo fica de fora' do
      expect(described_class.ligadas(agente('seguro_viagem_universal'))).to eq([])
      expect(described_class.ligadas(agente('seguro_viagem_universal', %w[anuais velha motivo]))).to eq(%w[motivo anuais])
    end
  end

  describe '.para_tela' do
    it 'traz o mínimo fixo e as ligáveis, com o texto e o bloco do i18n' do
      lista = I18n.with_locale(:pt_BR) { described_class.para_tela(agente('seguro_viagem_universal', %w[anuais])) }

      expect(lista.pluck('id')).to eq(%w[destinos datas idades motivo anuais])
      expect(lista.first).to eq('id' => 'destinos', 'texto' => 'Para onde vai a viagem?', 'bloco' => 'A viagem',
                                'fixa' => true, 'tirada' => false)
      expect(lista.find { |item| item['id'] == 'motivo' }).to include('fixa' => false, 'tirada' => true)
      expect(lista.find { |item| item['id'] == 'anuais' }).to include('fixa' => false, 'tirada' => false)
    end

    # #3569: as ofertas depois do preço vêm no bloco próprio, marcadas `depois`, com a condição de quando o agente oferece.
    it 'marca as ofertas depois do preço com o bloco e a condição' do
      lista = I18n.with_locale(:pt_BR) { described_class.para_tela(agente('seguro_auto_justos', %w[vidros])) }

      vidros = lista.find { |item| item['id'] == 'vidros' }
      expect(vidros).to include('texto' => 'Quer incluir a assistência de vidros?', 'bloco' => 'Depois do preço',
                                'fixa' => false, 'tirada' => false, 'depois' => true)
      expect(vidros['se']).to start_with('o plano que o cliente olha ainda não tiver isso')
      expect(lista.find { |item| item['id'] == 'leilao' }.keys).not_to include('depois', 'se')
    end

    it 'nil para quem não é contratado' do
      expect(described_class.para_tela(Autonomia::Agents::Agent.new(config: {}))).to be_nil
    end
  end

  describe '.texto_do_agente' do
    it '"nenhuma" sem pergunta ligada' do
      expect(described_class.texto_do_agente(agente('seguro_auto_justos'))).to eq('nenhuma')
    end

    it 'uma linha numerada por pergunta ligada, na ordem do catálogo' do
      texto = described_class.texto_do_agente(agente('seguro_auto_justos', %w[uso menor_de_24]))

      linhas = texto.lines.map(&:chomp)
      expect(linhas.size).to eq(2)
      expect(linhas[0]).to start_with('1. Se alguém com menos de 24 anos dirige o carro.')
      expect(linhas[0]).to include('`alguem_menor_de_24_dirige: true`')
      expect(linhas[1]).to start_with('2. Se o carro é usado em aplicativo ou táxi').and include('`fora_do_perfil`')
    end

    it 'deixa de fora as ofertas depois do preço' do
      expect(described_class.texto_do_agente(agente('seguro_auto_justos', %w[vidros carro_reserva_maior]))).to eq('nenhuma')
    end
  end

  # #3569: o que a corretora pediu para o agente oferecer depois de mostrar o preço.
  describe '.ofertas_do_agente' do
    it '"nenhuma" sem oferta ligada, mesmo com pergunta ligada, e no contratado sem catálogo de ofertas' do
      expect(described_class.ofertas_do_agente(agente('seguro_auto_justos', %w[leilao]))).to eq('nenhuma')
      expect(described_class.ofertas_do_agente(agente('seguro_viagem_universal', %w[anuais]))).to eq('nenhuma')
    end

    it 'uma linha numerada por oferta ligada, na ordem do catálogo, com o campo da simulação' do
      texto = described_class.ofertas_do_agente(agente('seguro_auto_justos', %w[vidros leilao carro_reserva_maior]))

      linhas = texto.lines.map(&:chomp)
      expect(linhas.size).to eq(2)
      expect(linhas[0]).to start_with('1. Carro reserva por mais dias').and include('`carro_reserva: "maximo"`')
      expect(linhas[1]).to start_with('2. Assistência de vidros').and include('`vidros: true`')
    end
  end
end
