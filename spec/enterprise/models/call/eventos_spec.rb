require 'rails_helper'

# #3637, item 2: a ligação vira evento de domínio (recebida, perdida, encerrada com resumo), uma vez por ligação e por
# tipo, para a Automação e o CRM.
RSpec.describe Call::Eventos do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:dispatcher) { Rails.configuration.dispatcher }

  before { allow(dispatcher).to receive(:dispatch).and_call_original }

  def ligacao(**atributos)
    create(:call, conversation: conversation, provider: :waha, **atributos)
  end

  def despachos(evento, call)
    have_received(:dispatch).with(evento, anything, call: call)
  end

  describe 'ligação recebida' do
    it 'sai quando a ligação do cliente nasce, e só uma vez' do
      call = ligacao

      call.update!(status: 'in_progress', started_at: Time.current)

      expect(dispatcher).to despachos(Events::Types::LIGACAO_RECEBIDA, call).once
      expect(call.reload.meta.dig('eventos', Events::Types::LIGACAO_RECEBIDA)).to be_present
    end

    it 'a marca fica também no objeto: salvar a mesma ligação com o meta dela não a apaga' do
      call = ligacao

      call.update!(meta: call.meta.to_h.merge('reserva' => 1))

      expect(call.reload.meta.dig('eventos', Events::Types::LIGACAO_RECEBIDA)).to be_present
    end

    it 'não sai na ligação feita pela equipe' do
      call = ligacao(direction: :outgoing)

      expect(dispatcher).not_to despachos(Events::Types::LIGACAO_RECEBIDA, call)
    end
  end

  describe 'ligação perdida' do
    it 'sai quando a ligação do cliente acaba sem ninguém atender' do
      call = ligacao

      call.update!(status: 'no_answer')

      expect(dispatcher).to despachos(Events::Types::LIGACAO_PERDIDA, call).once
    end

    it 'conta a recusada no painel e a que acabou tocando (completed sem início)', :aggregate_failures do
      recusada = ligacao
      recusada.update!(status: 'rejected', accepted_by_agent: create(:user, account: account))
      desligou_tocando = ligacao
      desligou_tocando.update!(status: 'completed')

      expect(dispatcher).to despachos(Events::Types::LIGACAO_PERDIDA, recusada).once
      expect(dispatcher).to despachos(Events::Types::LIGACAO_PERDIDA, desligou_tocando).once
    end

    it 'não sai quando alguém falou com o cliente: pessoa, agente de IA ou o celular da empresa', :aggregate_failures do
      pessoa = ligacao
      pessoa.update!(status: 'in_progress', started_at: 1.minute.ago, accepted_by_agent: create(:user, account: account))
      pessoa.update!(status: 'completed', duration_seconds: 60)
      agente = ligacao(meta: { 'agente_ia' => 7 })
      agente.update!(status: 'completed', duration_seconds: 30)
      celular = ligacao
      celular.update!(status: 'completed', end_reason: 'accepted_elsewhere')

      [pessoa, agente, celular].each { |call| expect(dispatcher).not_to despachos(Events::Types::LIGACAO_PERDIDA, call) }
    end

    it 'não sai na ligação feita pela equipe que o cliente não atendeu' do
      call = ligacao(direction: :outgoing)

      call.update!(status: 'no_answer')

      expect(dispatcher).not_to despachos(Events::Types::LIGACAO_PERDIDA, call)
    end

    it 'sai no fim fora de ordem, que cria e fecha o registro de uma vez' do
      call = ligacao(status: 'no_answer')

      expect(dispatcher).to despachos(Events::Types::LIGACAO_PERDIDA, call).once
    end

    it 'não sai de novo quando o registro já fechado muda outra vez' do
      call = ligacao
      call.update!(status: 'no_answer')

      call.update!(status: 'failed')

      expect(dispatcher).to despachos(Events::Types::LIGACAO_PERDIDA, call).once
    end
  end

  describe 'ligação encerrada com resumo' do
    let(:call) { ligacao(status: 'completed', started_at: 2.minutes.ago, duration_seconds: 90) }

    it 'sai quando o resumo fica pronto, uma vez só, também com o resumo refeito' do
      resumo = Waha::Ligacoes::Resumo.new(call)

      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro')
      resumo.marcar!(estado: 'fazendo')
      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro auto')

      expect(dispatcher).to despachos(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO, call).once
    end

    it 'sai quando o resumo fica pronto depois de um "não deu"' do
      resumo = Waha::Ligacoes::Resumo.new(call)

      resumo.marcar!(estado: 'nao_deu')
      expect(dispatcher).not_to despachos(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO, call)

      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro')
      expect(dispatcher).to despachos(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO, call).once
    end

    it 'não sai no resumo de uma ligação velha (colar a chave refaz 7 dias), e não sai depois', :aggregate_failures do
      velha = ligacao(status: 'completed', started_at: 3.days.ago, duration_seconds: 90, meta: { 'ended_at' => 3.days.ago.to_i })
      resumo = Waha::Ligacoes::Resumo.new(velha)

      resumo.marcar!(estado: 'pronto', quis: 'Cotação do seguro')

      expect(dispatcher).not_to despachos(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO, velha)
      expect(velha.reload.meta.dig('eventos', Events::Types::LIGACAO_ENCERRADA_COM_RESUMO)).to be_present
    end

    it 'não sai enquanto o resumo está sendo feito nem quando falta a chave', :aggregate_failures do
      resumo = Waha::Ligacoes::Resumo.new(call)

      %w[fazendo sem_chave chave_invalida sem_credito].each { |estado| resumo.marcar!(estado: estado) }

      expect(dispatcher).not_to despachos(Events::Types::LIGACAO_ENCERRADA_COM_RESUMO, call)
    end
  end

  it 'o erro do despacho não derruba quem fechou a ligação' do
    call = ligacao
    allow(dispatcher).to receive(:dispatch).with(Events::Types::LIGACAO_PERDIDA, anything, anything).and_raise(StandardError)

    expect { call.update!(status: 'no_answer') }.not_to raise_error
    expect(call.reload.status).to eq('no_answer')
    expect(call.meta.dig('eventos', Events::Types::LIGACAO_PERDIDA)).to be_nil
  end

  it 'o resumo cujo aviso falhou avisa quando fica pronto de novo' do
    call = ligacao(direction: :outgoing, status: 'completed', started_at: 2.minutes.ago, duration_seconds: 90)
    resumo = Waha::Ligacoes::Resumo.new(call)
    evento = Events::Types::LIGACAO_ENCERRADA_COM_RESUMO
    chamadas = 0
    allow(dispatcher).to receive(:dispatch).with(evento, anything, anything) do
      chamadas += 1
      raise StandardError if chamadas == 1
    end

    resumo.marcar!(estado: 'pronto', quis: 'Cotação')
    resumo.marcar!(estado: 'pronto', quis: 'Cotação')

    expect(chamadas).to eq(2)
    expect(call.reload.meta.dig('eventos', evento)).to be_present
  end
end
