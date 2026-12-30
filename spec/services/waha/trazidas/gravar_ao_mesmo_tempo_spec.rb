require 'rails_helper'
require 'timeout'

# #3326 — o conector desistiu de esperar e mandou de novo, e as duas entregas chegaram juntas: a mensagem entra uma vez só.
RSpec.describe Waha::Trazidas::Gravar do
  include ActiveJob::TestHelper

  # Cada entrega tem a própria conexão, e só enxerga o que está gravado de verdade.
  self.use_transactional_tests = false

  # O que este arquivo cria não sai sozinho do banco, e outro arquivo conta as auditorias da tabela inteira.
  let!(:ultima_auditoria) { Audited::Audit.maximum(:id).to_i }

  include_context 'with caixa que voltou'

  after do
    pessoas = account.users.to_a
    canal.update_columns(additional_attributes: {}) # rubocop:disable Rails/SkipsModelValidations -- apagar caixa do WAHA chama o motor
    perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
      account.conversations.destroy_all
      account.contacts.destroy_all
      account.inboxes.destroy_all
      account.destroy!
      pessoas.each(&:destroy!)
    end
    Audited::Audit.where('id > ?', ultima_auditoria).delete_all
  end

  def esperando_a_trava
    Message.connection.select_value("SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted")
  end

  it 'duas entregas da mesma mensagem, cada uma numa conexão: uma cria e a outra acha a que entrou' do
    trazida = trazida_em_andamento
    mensagem = do_historico('A1', hora: agora - 1.day)
    largada = Queue.new
    entregas = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          largada.pop
          gravar(Waha::Trazida.find(trazida.id), mensagem).nome
        end
      end
    end

    # Com a linha presa aqui, as duas chegam à trava antes de qualquer uma gravar.
    trazida.with_lock do
      2.times { largada << true }
      sleep 0.5
    end

    expect(Timeout.timeout(20) { entregas.map(&:value) }).to contain_exactly('criada', 'ja_existia')
    expect(Message.where(inbox_id: caixa.id).count).to eq(1)
    expect(trazida.reload).to have_attributes(trazidas: 1, ja_existiam: 1)
  end

  it 'a entrega ao vivo, a repetida e a do histórico, juntas: entra uma, e as três respondem por ela' do
    trazida = trazida_em_andamento
    conversa = conversa_da_caixa
    mensagem = do_historico('A1', hora: agora - 1.day, texto: 'Oi')
    ao_vivo = lambda do
      dados = ActionController::Parameters.new(content: 'Oi', message_type: 'incoming', source_id: 'A1')
      Messages::MessageBuilder.new(User.find(dono.id), Conversation.find(conversa.id), dados).perform.id
    end
    historico = -> { gravar(Waha::Trazida.find(trazida.id), mensagem).mensagem.id }
    largada = Queue.new
    entregas = [ao_vivo, ao_vivo, historico].map do |entregar|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          largada.pop
          entregar.call
        end
      end
    end

    # Com a trava do id presa aqui, as três chegam a ela antes de qualquer uma gravar.
    Message.transaction do
      Waha::UmaVezSo.travar!(caixa.id, 'A1')
      3.times { largada << true }
      Timeout.timeout(20) { sleep 0.1 until esperando_a_trava == 3 }
    end

    expect(Timeout.timeout(20) { entregas.map(&:value) }.uniq).to eq(Message.where(inbox_id: caixa.id, message_type: :incoming).ids)
    expect(Message.where(inbox_id: caixa.id, message_type: :incoming).count).to eq(1)
  end
end
