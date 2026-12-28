require 'rails_helper'

RSpec.describe Autonomia::Guide::Execucao do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }
  let(:execucao) { described_class.abrir(account: account, user: user) }

  def enviar(texto, **atributos)
    mensagem = create(:message, account: account, conversation: conversation, message_type: :outgoing, content: texto, **atributos)
    execucao.registrar_passo(acao: 'POST conversations/:conversation_id/messages', frase: 'Enviei a mensagem.', feito: true, registro: mensagem.id)
    mensagem
  end

  describe '#resumo' do
    it 'traz o texto da mensagem enviada, e só nesse passo' do
      enviar('Oi, Viviane!')
      execucao.registrar_passo(acao: 'POST labels', frase: 'Criei a etiqueta.', feito: true, registro: 1)

      expect(execucao.resumo['passos'].pluck('texto')).to eq(['Oi, Viviane!', nil])
    end

    it 'não mostra o texto da mensagem que foi apagada na conversa' do
      enviar('Oi, Viviane!').update!(content: 'apagada', content_attributes: { deleted: true })

      expect(execucao.resumo['passos'].first).not_to have_key('texto')
    end

    it 'não mostra a mensagem de outra conta' do
      de_fora = create(:message, content: 'de fora')
      execucao.registrar_passo(acao: 'POST conversations/:conversation_id/messages', frase: 'Enviei.', feito: true, registro: de_fora.id)

      expect(execucao.resumo['passos'].first).not_to have_key('texto')
    end
  end
end
