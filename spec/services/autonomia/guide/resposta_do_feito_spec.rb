require 'rails_helper'

# #4082 — o Guia fez as mudanças, e o modelo não devolveu o texto. A pessoa lia "não consegui escrever a resposta", pedia de
# novo, e o trabalho podia sair duas vezes.
RSpec.describe Autonomia::Guide::RespostaDoFeito do
  def execucao(*frases, recusadas: [])
    { 'passos' => frases.map { |frase| { 'frase' => frase, 'ok' => true } } + recusadas.map { |frase| { 'frase' => frase, 'ok' => false } } }
  end

  around { |exemplo| I18n.with_locale(:pt_BR) { exemplo.run } }

  it 'conta o que foi feito e diz como seguir' do
    expect(described_class.new(execucao('Criei a etiqueta vip.')).texto)
      .to eq("Já fiz isto:\n\n- Criei a etiqueta vip.\n\nSe faltou alguma coisa, me diga o quê e eu continuo daqui.")
  end

  it 'nada feito: não há o que contar', :aggregate_failures do
    expect(described_class.new(nil).texto).to be_nil
    expect(described_class.new(execucao(recusadas: ['Criei a etiqueta vip.'])).texto).to be_nil
  end

  it 'muitas mudanças: as primeiras, e quantas mais estão na lista', :aggregate_failures do
    texto = described_class.new(execucao(*(1..17).map { |numero| "Passo #{numero}." })).texto

    expect(texto).to include('- Passo 6.', '- e mais 11, na lista abaixo')
    expect(texto).not_to include('Passo 7.')
  end

  it 'diz que nem tudo deu certo, mesmo quando os passos têm a mesma frase', :aggregate_failures do
    texto = described_class.new(execucao('Apliquei a função.', 'Apliquei a função.', recusadas: ['Apliquei a função.'])).texto

    expect(texto.scan('- Apliquei a função.').size).to eq(2)
    expect(texto).to include('Nem tudo deu certo')
  end

  it 'lembra do botão que espera a pessoa' do
    expect(described_class.new(execucao('Criei a automação.'), acao: { nome: 'x' }).texto).to include('Falta você confirmar')
  end

  # #4085: a campanha a que falta algo não tem o botão de confirmar.
  it 'com a campanha incompleta, diz o que falta', :aggregate_failures do
    acao = { nome: 'POST campaigns', descricao: { conserto: { falta: 'Falta escolher quem vai receber.' } } }
    texto = described_class.new(execucao('Criei a etiqueta vip.'), acao: acao).texto

    expect(texto).to include('Falta escolher quem vai receber.')
    expect(texto).not_to include('Falta você confirmar')
  end

  describe 'no turno' do
    let(:conta_e_admin) { create_account_and_user }
    let(:conta) { conta_e_admin.first }
    let(:admin) { conta_e_admin.last }
    let(:registro) { Autonomia::Guide::Registro.new }

    before do
      allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_return(instance_double(Autonomia::Agents::Agent))
      allow(Autonomia::Agents::Retriever).to receive(:new).and_return(instance_double(Autonomia::Agents::Retriever, retrieve: []))
    end

    def responder(texto, erro: nil, fez: true)
      allow(Autonomia::Agents::Answerer).to receive(:new) do |**kwargs|
        kwargs[:operador].executar('POST labels', { corpo: { title: 'vip' }, caminho: {}, descricao: 'Criei a etiqueta vip.' }) if fez
        instance_double(Autonomia::Agents::Answerer,
                        answer: Autonomia::Agents::AnswerResult.new(reply: texto, confidence: 1.0, error: erro,
                                                                    handoff: { should: false, reason: nil }))
      end
      Autonomia::Guide::Chat.new(account: conta, user: admin, message: 'cria a etiqueta vip', registro: registro).perform
    end

    it 'o texto veio vazio: a resposta conta a mudança, e o motivo fica no diagnóstico', :aggregate_failures do
      resultado = responder('', erro: 'resposta_fora_do_formato')

      expect(resultado).to have_attributes(available: true, retido: nil, do_servidor: true)
      expect(resultado.text).to include('- Criei a etiqueta vip.')
      expect(resultado.execucao['passos'].size).to eq(1)
      expect(registro.diagnostico).to include('falha' => 'resposta_fora_do_formato', 'retido' => true)
    end

    it 'o texto do modelo segue sendo a resposta quando ele veio' do
      expect(responder('Criei.')).to have_attributes(text: 'Criei.', do_servidor: nil)
    end

    it 'sem mudança nenhuma, continua pedindo para perguntar de novo', :aggregate_failures do
      expect(responder('', fez: false)).to have_attributes(text: nil, retido: true)
      expect(registro.diagnostico).to include('falha' => Autonomia::Guide::Chat::SEM_TEXTO)
    end
  end
end
