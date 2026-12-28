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

    it 'não mostra o texto da conversa que a pessoa deixou de ver' do
      agente = create(:user, account: account, role: :agent)
      create(:inbox_member, user: agente, inbox: conversation.inbox)
      execucao.update!(user: agente)
      enviar('Oi, Viviane!')
      expect(execucao.resumo['passos'].first['texto']).to eq('Oi, Viviane!')

      InboxMember.find_by!(user: agente).destroy!
      expect(described_class.find(execucao.id).resumo['passos'].first).not_to have_key('texto')
    end

    def tentar(feito, id:, marca:, sem_volta: false)
      indice = execucao.comecar_passo(acao: 'PATCH labels/:id', frase: 'Mudei uma etiqueta.', marca: marca, caminho: { 'id' => id },
                                      sem_volta: sem_volta)
      execucao.terminar_passo(indice, feito: feito)
    end

    it 'a falha que o Guia refez no mesmo registro não aparece' do
      tentar(false, id: '7', marca: 'a')
      tentar(true, id: '7', marca: 'b')

      expect(execucao.resumo['passos'].pluck('ok')).to eq([true])
    end

    it 'a falha em outro registro aparece, mesmo com a mesma frase' do
      tentar(false, id: '7', marca: 'a')
      tentar(true, id: '8', marca: 'b')

      expect(execucao.resumo['passos'].pluck('ok')).to eq([false, true])
    end

    it 'no que não tem volta, só os mesmos dados contam como a mesma tentativa' do
      tentar(false, id: '7', marca: 'a', sem_volta: true)
      tentar(true, id: '7', marca: 'b', sem_volta: true)

      expect(execucao.resumo['passos'].pluck('ok')).to eq([false, true])
    end
  end
end
