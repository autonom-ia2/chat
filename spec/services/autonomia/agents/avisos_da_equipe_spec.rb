require 'rails_helper'

# #4010: de qual aviso a pessoa da equipe fala, e o link que o código põe na resposta.
RSpec.describe Autonomia::Agents::AvisosDaEquipe do
  subject(:avisos) { described_class.new(account, guardados) }

  let(:account) { create(:account, locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo') }
  let(:contact) { create(:contact, account: account, name: 'Mari', phone_number: '+5511911112222') }
  let(:conversas) { create_list(:conversation, 4, account: account, contact: contact) }
  let(:guardados) { conversas.each_with_index.map { |conversa, i| guardado('wants', i * 10, 'conversation_id' => conversa.id) } }

  around do |example|
    with_modified_env(FRONTEND_URL: 'https://painel.example') { travel_to(Time.utc(2026, 12, 24, 17, 20)) { example.run } }
  end

  def guardado(caso, minutos, **ids)
    { 'caso' => caso, 'em' => minutos.minutes.ago.to_f, **ids }
  end

  def link(numero)
    "https://painel.example/app/accounts/#{account.id}/conversations/#{conversas[numero].display_id}"
  end

  def resposta(declarado, texto = 'Por aqui não chega a ela.')
    avisos.ler({ 'aviso_da_equipe' => declarado })
    avisos.com_o_link(texto)
  end

  describe 'a regra' do
    it 'leva a lista com o que aconteceu e a hora, no idioma da conta, sem endereço e sem dizer quem é o cliente', :aggregate_failures do
      create(:message, account: account, conversation: conversas.first, message_type: :incoming, content: 'quero sim!')
      regra = I18n.with_locale(:en) { avisos.regra }

      expect(regra).to include('{"id":"aviso_1","aviso":"Alguém quer comprar no seu Instagram","quando":"às 14:20"}',
                               '{"id":"aviso_2","aviso":"Alguém quer comprar no seu Instagram","quando":"às 14:10"}')
      ['http', 'Mari', '911112222', 'quero sim'].each { |dado| expect(regra).not_to include(dado) }
    end

    it 'só fala de alguém esperando, ou dos anúncios, quando há um aviso desses', :aggregate_failures do
      expect(avisos.regra).to include(described_class::ALGUEM_ESPERA)
      expect(avisos.regra).not_to include(described_class::NOS_ANUNCIOS)

      dos_anuncios = described_class.new(account, [guardado('alert', 0), guardado('summary', 5)]).regra
      expect(dos_anuncios).to include(described_class::NOS_ANUNCIOS)
      expect(dos_anuncios).not_to include(described_class::ALGUEM_ESPERA)

      os_dois = described_class.new(account, [guardado('direct_stopped', 0, 'inbox_id' => 9), guardado('alert', 5)]).regra
      expect(os_dois).to include(described_class::NOS_ANUNCIOS, described_class::ALGUEM_ESPERA)
    end
  end

  it 'o campo é fechado, vem primeiro e é obrigatório, e o resto do formato fica igual', :aggregate_failures do
    base = Autonomia::Agents::PromptBuilder::ANSWER_SCHEMA
    com_campo = avisos.schema(base)

    expect(com_campo.dig(:schema, :properties, :aviso_da_equipe, :enum)).to eq(%w[aviso_1 aviso_2 aviso_3 aviso_4 nao_sei_qual nenhum])
    expect(com_campo[:schema][:properties].keys).to eq([:aviso_da_equipe, *base[:schema][:properties].keys])
    expect(com_campo[:schema][:required]).to eq(['aviso_da_equipe', *base[:schema][:required]])
    expect(com_campo[:schema].except(:properties, :required)).to eq(base[:schema].except(:properties, :required))
  end

  describe 'o link' do
    it 'é o do aviso escolhido, no fim', :aggregate_failures do
      expect(resposta('aviso_1')).to eq("Por aqui não chega a ela.\n#{link(0)}")
      expect(resposta('aviso_2')).to eq("Por aqui não chega a ela.\n#{link(1)}")
    end

    it 'não se repete quando o modelo já o escreveu, e vai para o fim quando ele o pôs antes', :aggregate_failures do
      no_fim = "Por aqui não chega a ela. Responda por aqui: #{link(1)}."
      expect(resposta('aviso_2', no_fim)).to eq(no_fim)
      entre_parenteses = "Por aqui não chega a ela, responda na conversa (#{link(1)})."
      expect(resposta('aviso_2', entre_parenteses)).to eq(entre_parenteses)
      expect(resposta('aviso_2', "Abra #{link(1)}. Por aqui não chega a ela.")).to eq("Por aqui não chega a ela.\n#{link(1)}")
    end

    it 'sem saber qual, saem os três mais novos, cada um com o tipo e a hora, sem nome', :aggregate_failures do
      saiu = resposta('nao_sei_qual')

      expect(saiu).to eq("Por aqui não chega a ela.\nQuis comprar, às 14:20: #{link(0)}\nQuis comprar, às 14:10: #{link(1)}\n" \
                         "Quis comprar, às 14:00: #{link(2)}")
      expect(saiu).not_to include('Mari')
    end

    it 'sem saber qual, com um aviso só, é o link dele' do
      um = described_class.new(account, guardados.first(1))
      um.ler({ 'aviso_da_equipe' => 'nao_sei_qual' })
      expect(um.com_o_link('Por aqui não chega a ela.')).to eq("Por aqui não chega a ela.\n#{link(0)}")
    end

    it 'de outro aviso, que o modelo copiou, sai com a frase dele, também quando um endereço começa como o outro', :aggregate_failures do
      expect(resposta('aviso_2', "Por aqui não chega a ela. Veja #{link(1)}8 e #{link(0)}.")).to eq("Por aqui não chega a ela.\n#{link(1)}")
      expect(resposta('aviso_2', "Por aqui não chega a ela, veja em #{link(0)}.")).to eq("Por aqui não chega a ela.\n#{link(1)}")
    end

    it 'com "nenhum", nenhum link do painel desta conta sai, sem deixar frase pendurada', :aggregate_failures do
      { "Fica R$ 205. Abra aqui: #{link(0)}" => 'Fica R$ 205.',
        "Confirmado! Abra aqui: #{link(0)}" => 'Confirmado!',
        "Sim, fica R$ 205 e você pede aqui: #{link(0)}" => 'Sim, fica R$ 205 e você pede aqui.',
        "Confirmado! Fica R$ 205, e você pede aqui: #{link(0)}." => 'Confirmado! Fica R$ 205, e você pede aqui.',
        "Temos sim.\nQuis comprar, às 14:20: #{link(0)}" => 'Temos sim.',
        "Fica R$ 205. Abra aqui: #{link(0)} Depois me conte!" => 'Fica R$ 205. Depois me conte!',
        "Fica R$ 205.\n\nAbra aqui:\n\n#{link(0)}\n\nAté já!" => "Fica R$ 205.\n\n\nAté já!",
        "Fica R$ 205. Os links:\n1. #{link(0)}\n2. #{link(1)}" => 'Fica R$ 205.' }.each do |escreveu, sai|
        expect(resposta('nenhum', escreveu)).to eq(sai)
      end
    end

    it 'com "nenhum", o endereço do site e o do painel de outra conta ficam' do
      texto = "Peça em https://loja.example/pedido.\n\nOu:  https://painel.example/app/accounts/#{account.id}9/dashboard\n" \
              "Ou https://loja.example/?volta=#{link(0)}"
      expect(resposta('nenhum', texto)).to eq(texto)
    end

    it 'nunca deixa a resposta vazia: se ela era só o link, saem os avisos' do
      expect(resposta('nenhum', "Abra aqui: #{link(3)}")).to eq("Quis comprar, às 14:20: #{link(0)}\nQuis comprar, às 14:10: #{link(1)}\n" \
                                                                "Quis comprar, às 14:00: #{link(2)}")
    end

    it 'sem declaração, ou com uma que não existe, é como "nenhum"', :aggregate_failures do
      expect(avisos.com_o_link('Oi!')).to eq('Oi!')
      expect(resposta('aviso_9', 'Oi!')).to eq('Oi!')
      avisos.ler(nil)
      expect(avisos.com_o_link('Oi!')).to eq('Oi!')
    end

    it 'sai sozinho quando o modelo marca o aviso e não escreve nada', :aggregate_failures do
      expect(resposta('aviso_1', nil)).to eq(link(0))
      expect(resposta('nenhum', nil)).to eq('')
    end

    it 'na entrega em pedaços, vai na mesma mensagem da frase' do
      pedacos = Autonomia::Agents::Operate::ReplyChunker.call(resposta('aviso_1')).pluck('text')
      expect(pedacos).to eq(["Por aqui não chega a ela.\n#{link(0)}"])
    end

    it 'sem saber qual, não repete o endereço de duas conversas apagadas' do
      conversas.first(2).each(&:destroy!)
      expect(resposta('nao_sei_qual').scan('/dashboard').size).to eq(1)
    end

    it 'da conversa apagada, abre o painel' do
      conversas.first.destroy!
      expect(resposta('aviso_1')).to end_with("/app/accounts/#{account.id}/dashboard")
    end
  end

  describe 'a pergunta com opções' do
    def opcoes(pergunta)
      { 'tipo' => 'opcoes', 'header' => nil, 'pergunta' => pergunta, 'botao' => nil,
        'opcoes' => [{ 'id' => 'a', 'title' => 'Hoje', 'description' => nil }] }
    end

    it 'fica como veio, com ou sem pergunta própria' do
      ['Entrego quando?', ''].each { |pergunta| expect(avisos.na_interacao(opcoes(pergunta))).to eq(opcoes(pergunta)) }
      expect(avisos.na_interacao(nil)).to be_nil
    end

    it 'perde o link do painel, e não sai quando era só ele', :aggregate_failures do
      expect(avisos.na_interacao(opcoes("Entrego quando? #{link(0)}"))).to eq(opcoes('Entrego quando?'))
      expect(avisos.na_interacao(opcoes("Escolha o horário: #{link(0)}"))).to eq(opcoes('Escolha o horário:'))
      expect(avisos.na_interacao(opcoes(link(0)))).to be_nil
    end
  end
end
