require 'rails_helper'
require 'timeout'

# #4165: dois Desfazer no mesmo instante, em duas conexões reais, sobre as mesmas linhas em ordem trocada. O banco derruba
# um deles; ele recomeça sozinho, e os dois terminam certos.
RSpec.describe Autonomia::Guide::Desfazer, :relationships_committed_fixtures do
  self.use_transactional_tests = false

  let!(:conta) { create(:account) }
  let!(:pessoa) { create(:user, account: conta, role: :administrator) }
  let!(:vendas) { Team.create!(account: conta, name: 'vendas', description: 'quem vende') }
  let!(:suporte) { Team.create!(account: conta, name: 'suporte', description: 'quem ajuda') }
  let(:tentativas) { Queue.new }
  let(:encontro) { [Queue.new, Queue.new] }
  let(:em_curso) { [] }

  after do
    encontro.each { |fila| fila << true }
    em_curso.each { |linha| linha.join(1) || linha.kill.join }
  ensure
    Autonomia::Guide::Execucao.where(account_id: conta.id).destroy_all
    Team.where(account_id: conta.id).delete_all
    conta.account_users.destroy_all
    conta.destroy!
    NotificationSetting.where(user_id: pessoa.id).delete_all
    AccessToken.where(owner: pessoa).delete_all
    pessoa.destroy!
    Audited::Audit.where(associated: conta).or(Audited::Audit.where(auditable: conta)).delete_all
  end

  def pedido(&)
    execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: pessoa)
    Autonomia::Guide::Diario.gravando(execucao, 0, &)
    execucao
  end

  def desfazer_junto(execucao, meu, do_outro)
    desfazer = described_class.new(execucao: execucao.reload, user: pessoa)
    contar_tentativas(desfazer)
    parar_na_primeira_linha(desfazer, meu, do_outro)
    em_curso << Thread.new do
      ActiveRecord::Base.connection_pool.with_connection { desfazer.perform }
    rescue StandardError => e
      e # vira o resultado, e a limpeza espera as duas linhas antes de apagar
    end
    em_curso.last
  end

  def contar_tentativas(desfazer)
    contagem = tentativas
    allow(desfazer).to receive(:voltar_de_uma_vez).and_wrap_original do |original|
      contagem << true
      original.call
    end
  end

  # Depois da primeira linha que devolve, espera o outro também ter devolvido a dele. Ao recomeçar, não espera mais.
  def parar_na_primeira_linha(desfazer, meu, do_outro)
    esperou = false
    allow(desfazer).to receive(:escrever).and_wrap_original do |original, *args|
      original.call(*args)
      next if esperou

      esperou = true
      do_outro << true
      meu.pop
    end
  end

  it 'os dois terminam certos, sem a pessoa tocar de novo', :aggregate_failures do
    dos_nomes = pedido do
      vendas.update!(name: 'comercial')
      suporte.update!(name: 'ajuda')
    end
    das_descricoes = pedido do
      suporte.update!(description: 'outra')
      vendas.update!(description: 'outra')
    end

    juntos = [desfazer_junto(dos_nomes, *encontro), desfazer_junto(das_descricoes, *encontro.reverse)]
    relatorios = Timeout.timeout(20) { juntos.map(&:value) }

    expect(relatorios).to all(include('desfeitas' => 2, 'conflitos' => []))
    expect(tentativas.size).to eq(3)
    expect(vendas.reload).to have_attributes(name: 'vendas', description: 'quem vende')
    expect(suporte.reload).to have_attributes(name: 'suporte', description: 'quem ajuda')
    expect([dos_nomes, das_descricoes].map { |execucao| execucao.reload.desfeita? }).to all(be(true))
  end
end
