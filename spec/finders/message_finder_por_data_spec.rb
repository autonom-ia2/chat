require 'rails_helper'

# #3352: a paginação por data que o painel pede (`by_date`) e a busca por número de quem manda só o número.
RSpec.describe MessageFinder do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:contato) { conversation.contact }
  let(:inicio) { Time.zone.parse('2026-01-10 12:00:00') }

  # `history_import` só desliga os efeitos de mensagem nova; a data e o número são os de verdade.
  def gravar(segundos, **atributos)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contato, created_at: inicio + segundos,
                     content_attributes: { history_import: true }, **atributos).id
  end

  def buscar(**params)
    described_class.new(conversation, params).perform.map(&:id)
  end

  # Como o painel: a última mensagem, depois as anteriores à primeira de cada página, até vir uma página incompleta.
  def rolar_ate_o_fim(**params)
    paginas = [[conversation.messages.reorder(created_at: :desc, id: :desc).first.id]]
    loop do
      pagina = buscar(before: paginas.first.first, **params)
      paginas.unshift(pagina) if pagina.any?
      break if pagina.size < 20
      raise 'a rolagem não avança' if paginas.size > 20
    end
    paginas.flatten
  end

  def ids_na_ordem
    conversation.messages.reorder(created_at: :asc, id: :asc).pluck(:id)
  end

  describe 'anteriores a uma mensagem, por data' do
    it 'traz a campanha gravada depois da resposta, com a hora do envio' do
      resposta = gravar(60)
      campanha = gravar(0)

      expect(buscar(before: resposta, by_date: true)).to eq([campanha])
      expect(buscar(before: resposta.to_s, by_date: 'true')).to eq([campanha])
    end

    it 'mostra uma vez cada mensagem, no lugar dela, com histórico importado no meio das normais' do
      25.times { |i| gravar(i * 100) }
      30.times { |i| gravar((i * 100) + 50) } # importadas: número novo, data entre as normais
      25.times { |i| gravar(10_000 + (i * 100)) }
      30.times { |i| gravar(-5_000 + (i * 100)) } # importadas: anteriores a tudo

      expect(rolar_ate_o_fim(by_date: true)).to eq(ids_na_ordem)
      expect(ids_na_ordem.size).to eq(110)
    end

    it 'não pula nem repete mensagens com a mesma data' do
      45.times { gravar(0) }

      expect(rolar_ate_o_fim(by_date: true)).to eq(ids_na_ordem)
    end

    it 'desempata pelo número já na primeira página (card do CRM)' do
      45.times { gravar(0) }
      ultimas = buscar(by_date: true)

      expect(ultimas).to eq(ids_na_ordem.last(20))
      expect(buscar(before: ultimas.first, by_date: true)).to eq(ids_na_ordem[5...25])
    end

    it 'respeita a fração de segundo quando o número vem trocado' do
      depois = gravar(0.002)
      antes = gravar(0.001)

      expect(buscar(before: depois, by_date: true)).to eq([antes])
      expect(buscar(before: antes, by_date: true)).to eq([])
    end

    it 'continua sem mostrar a nota privada a quem não vê as internas' do
      publica = gravar(0)
      gravar(10, private: true, message_type: :outgoing, sender: create(:user, account: account))
      ultima = gravar(20)

      expect(buscar(before: ultima, by_date: true, filter_internal_messages: true)).to eq([publica])
    end
  end

  describe 'de uma mensagem até outra, por data (link da busca)' do
    it 'abre a mensagem com data retroativa e as que vieram depois dela' do
      antiga = gravar(0)
      resposta = gravar(60)
      ultima = gravar(120)
      campanha = gravar(30)

      expect(buscar(after: campanha, before: ultima, by_date: true)).to eq([campanha, resposta])
      expect(buscar(before: campanha, by_date: true)).to eq([antiga])
    end

    it 'não traz a importada que é anterior à mensagem procurada' do
      procurada = gravar(100)
      gravar(0)
      ultima = gravar(200)

      expect(buscar(after: procurada, before: ultima, by_date: true)).to eq([procurada])
    end

    it 'com o intervalo invertido, usa a busca por número' do
      nova = gravar(100)
      antiga = gravar(0)

      expect(buscar(after: nova, before: antiga, by_date: true)).to eq([nova])
    end
  end

  describe 'sem mensagem de referência na conversa' do
    it 'usa a busca por número' do
      primeira = gravar(0)
      ultima = gravar(10)
      de_outra_conversa = create(:message, account: account, inbox: inbox, created_at: inicio - 1.day).id

      expect(buscar(before: de_outra_conversa, by_date: true)).to eq([primeira, ultima])
      expect(buscar(before: de_outra_conversa + 1, by_date: true)).to eq([primeira, ultima])
      expect(buscar(after: primeira, before: de_outra_conversa, by_date: true)).to eq([primeira, ultima])
      expect(buscar(before: described_class::MESSAGE_ID_MAX + 1, by_date: true)).to eq([primeira, ultima])
    end

    it 'só com `after`, nada muda' do
      primeira = gravar(0)
      ultima = gravar(10)

      expect(buscar(after: primeira, by_date: true)).to eq([ultima])
    end
  end

  describe 'conversa sem data retroativa' do
    it 'dá as mesmas páginas pela data e pelo número' do
      ids = Array.new(45) { |i| gravar(i) }

      expect(rolar_ate_o_fim(by_date: true)).to eq(ids)
      expect(rolar_ate_o_fim).to eq(ids)
      expect(buscar(after: ids[3], before: ids[30], by_date: true)).to eq(ids[3...30])
      expect(buscar(after: ids[3], before: ids[30])).to eq(ids[3...30])
    end
  end

  # O aplicativo, o site e a API pública. Estes passavam antes do #3352 e têm de continuar iguais.
  describe 'quem manda só o número' do
    it 'recebe as de número menor, na ordem da data' do
      primeira = gravar(0)
      resposta = gravar(60)
      gravar(30)

      expect(buscar(before: resposta)).to eq([primeira])
      expect(buscar(before: resposta, by_date: false)).to eq([primeira])
    end

    it 'inclui a própria mensagem com "número + 1", mesmo quando a seguinte tem data antiga' do
      resposta = gravar(60)
      campanha = gravar(0)

      expect(buscar(before: resposta + 1)).to eq([resposta])
      expect(campanha).to eq(resposta + 1)
    end

    it 'recebe o intervalo de números e as de número maior, como antes' do
      ids = [gravar(60), gravar(0), gravar(90)]

      expect(buscar(after: ids[0], before: ids[2])).to eq([ids[1], ids[0]])
      expect(buscar(after: ids[0])).to eq([ids[1], ids[2]])
    end
  end
end
