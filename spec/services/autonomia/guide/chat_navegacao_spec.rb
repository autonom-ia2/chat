require 'rails_helper'

# As telas dos botões do Guia. Quem escolhe é o modelo; a busca não põe botão por ele (#4082).
RSpec.describe Autonomia::Guide::Chat do
  let(:chat) { described_class.new(account: nil, user: nil, message: 'Como crio um funil no CRM?') }

  # #590 — a tela que o modelo escolheu é a única que sabe QUAL registro.
  describe 'a tela do botão' do
    def resultado(handoff: {})
      instance_double(Autonomia::Agents::AnswerResult, confidence: 0.9, handoff: handoff,
                                                       used_knowledge: [{ content: "### Criar funis\n- nav_target: `crm_kanban_index`" }])
    end

    let(:escolhida) { { route_name: 'settings_inbox_show', params: { 'inboxId' => '7' }, highlight: nil } }

    it 'é a que o modelo escolheu, quando ele escolheu' do
      chat.send(:contexto).mostrar(escolhida)

      expect(chat.send(:navegacoes, resultado).first).to eq(escolhida)
    end

    it 'não existe quando ele não escolheu nenhuma, mesmo com um fluxo do manual na resposta' do
      expect(chat.send(:navegacoes, resultado)).to eq([])
    end

    it 'não existe quando a conversa vai para um humano' do
      chat.send(:contexto).mostrar(escolhida)

      expect(chat.send(:navegacoes, resultado(handoff: { should: true })).first).to be_nil
    end

    # #636 — pergunta com várias partes: cada `mostrar_tela` do modelo vira um
    # item de `navegacoes`, na ordem em que ele chamou.
    it 'traz todas as telas que o modelo escolheu, na ordem' do
      segunda = { route_name: 'labels_list', params: {}, highlight: nil }
      chat.send(:contexto).mostrar(escolhida)
      chat.send(:contexto).mostrar(segunda)

      expect(chat.send(:navegacoes, resultado)).to eq([escolhida, segunda])
    end
  end

  # Entrega 2 — a resposta retida não perde a ação que o Guia preparou nem as telas que ele escolheu.
  describe 'resposta retida' do
    it 'leva a ação proposta e as telas', :aggregate_failures do
      acao = { nome: 'criar_funil', dados: { nome: 'Vendas' } }
      tela = { route_name: 'crm_kanban_index' }

      resultado = chat.send(:retido, nil, acao: acao, navs: [tela])

      expect(resultado).to have_attributes(retido: true, text: nil, acao: acao, navigation: tela, navigations: [tela])
    end
  end
end
