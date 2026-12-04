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
end
