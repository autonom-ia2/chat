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

      expect(regra).to include('{"id":"aviso_1","aviso":"Alguém quer comprar no seu Instagram","quando":"às 14:20","o_link_abre":',
                               '{"id":"aviso_2","aviso":"Alguém quer comprar no seu Instagram","quando":"às 14:10","o_link_abre":')
      ['http', 'Mari', '911112222', 'quero sim'].each { |dado| expect(regra).not_to include(dado) }
    end

    it 'diz o que o link de cada aviso abre: só o de compra e o de preço levam a uma conversa', :aggregate_failures do
      conversas.last.destroy!
      guardados = [guardado('wants', 0, 'conversation_id' => conversas.first.id), guardado('price', 1, 'conversation_id' => conversas.second.id),
                   guardado('direct_stopped', 2, 'inbox_id' => 9), guardado('summary', 3), guardado('alert', 4),
                   guardado('wants', 5, 'conversation_id' => conversas.last.id)]
      regra = described_class.new(account, guardados).regra
      abre = JSON.parse(regra[regra.index('[{')..]).pluck('o_link_abre')

      expect(abre).to eq(['a conversa de quem escreveu, para responder ali', 'a conversa de quem escreveu, para responder ali',
                          'a tela de escolher quem responde o Direct, e não uma conversa',
                          'os números dos anúncios', 'os números dos anúncios', 'o painel'])
      expect(regra).to include('siga `o_link_abre`')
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

    it 'sai uma vez, no fim, quando o modelo também o escreveu' do
      expect(resposta('aviso_2', "Não chega a ela. Responda aqui: #{link(1)}.")).to eq("Não chega a ela. Responda aqui:\n#{link(1)}")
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

    it 'última defesa: do que o modelo escreveu sai só a palavra que é link do painel, e a resposta nunca fica vazia', :aggregate_failures do
      expect(resposta('nenhum', "Fica R$ 205.\nVeja #{link(0)} e me diga.")).to eq("Fica R$ 205.\nVeja e me diga.")
      expect(resposta('nenhum', link(3))).to eq("Quis comprar, às 14:20: #{link(0)}\nQuis comprar, às 14:10: #{link(1)}\n" \
                                                "Quis comprar, às 14:00: #{link(2)}")
    end

    it 'o endereço do site e o do painel de outra conta ficam' do
      texto = "Peça em https://loja.example/pedido.\n\nOu:  https://painel.example/app/accounts/#{account.id}9/dashboard\n" \
              "Ou https://loja.example/?volta=#{link(0)}"
      expect(resposta('nenhum', texto)).to eq(texto)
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
end
