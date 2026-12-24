require 'rails_helper'

# #4143: a passada dos lembretes de uma conta e o job de cada cliente. Tudo fictício.
RSpec.describe Carteira::Renovacao::AvisosDaContaJob do
  let(:hoje) { Date.new(2026, 11, 12) }
  let(:meio_dia) { Time.utc(2026, 11, 12, 15) }
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo') }
  let(:caixa) { caixa_do_celular(account) }
  let(:config) { ligar_lembrete(account, caixa: caixa) }
  let(:do_cliente) { Carteira::Renovacao::AvisarClienteJob }

  before do
    travel_to(meio_dia)
    config
  end

  def cliente_com_seguro(numero)
    contato = create(:contact, account: account, phone_number: "+55119000001#{numero}")
    criar_apolice(contato, fim_vigencia: hoje + 30, created_at: 90.days.ago)
    contato
  end

  it 'enfileira um cliente por minuto' do
    clientes = [cliente_com_seguro(10), cliente_com_seguro(11)]

    described_class.perform_now(account.id)

    expect(do_cliente).to have_been_enqueued.with(account.id, clientes.first.id).at(meio_dia)
    expect(do_cliente).to have_been_enqueued.with(account.id, clientes.last.id).at(meio_dia + 1.minute)
  end

  it 'limita quantos saem por passada: o resto fica para a próxima' do
    stub_const("#{described_class}::POR_PASSADA", 1)
    [10, 11].each { |numero| cliente_com_seguro(numero) }

    expect { described_class.perform_now(account.id) }.to have_enqueued_job(do_cliente).once
  end

  it 'quem espera a Meta não toma a vaga de quem já pode receber' do
    stub_const("#{described_class}::POR_PASSADA", 1)
    config.update!(aviso_inbox: caixa_oficial(account))
    autorizar_custo(account)
    modelos_do_lembrete(config.aviso_inbox, { 30 => 'PENDING', 15 => 'PENDING', 7 => 'PENDING' })
    cliente_com_seguro(10)
    conversando = cliente_com_seguro(11)
    conversa_com(conversando, config.aviso_inbox, quando: 5.hours.ago)

    expect { described_class.perform_now(account.id) }.to have_enqueued_job(do_cliente).with(account.id, conversando.id).once
  end

  it 'a ficha que perde o telefone no meio da passada não para os outros, no celular e no oficial' do
    destinatarios = Carteira::Renovacao::AvisoAoCliente::Destinatarios
    oficial = caixa_oficial(account)
    autorizar_custo(account)
    modelos_do_lembrete(oficial, { 30 => 'APPROVED' })
    sem_telefone, outro = [10, 11].map { |numero| cliente_com_seguro(numero) }
    vezes = destinatarios.new(config).call
    sem_telefone.update!(phone_number: nil)
    allow(destinatarios).to receive(:new).and_return(instance_double(destinatarios, call: vezes))

    [caixa, oficial].each do |inbox|
      config.update!(aviso_inbox: inbox)
      expect { described_class.perform_now(account.id) }.to have_enqueued_job(do_cliente).with(account.id, outro.id).once
    end
  end

  it 'não fala com ninguém de madrugada, à noite nem no domingo, no fuso da conta' do
    cliente_com_seguro(10)
    # 08h59 e 19h de quinta, e meio-dia de domingo, em São Paulo.
    horas = [Time.utc(2026, 11, 12, 11, 59), Time.utc(2026, 11, 12, 22), Time.utc(2026, 11, 15, 15)]

    horas.each do |hora|
      travel_to(hora)
      expect { described_class.perform_now(account.id) }.not_to have_enqueued_job(do_cliente)
    end
  end

  # Um pedido que falhou não deixa a conta parada, e a Meta não é chamada a cada hora.
  it 'na primeira passada do dia, pede de novo à Meta o modelo que falta' do
    config.update!(aviso_inbox: caixa_oficial(account))
    autorizar_custo(account)
    pedido = Carteira::Renovacao::ModelosDoAvisoJob

    expect { described_class.perform_now(account.id) }.not_to have_enqueued_job(pedido)
    # 9h em São Paulo.
    travel_to(Time.utc(2026, 11, 12, 12, 30))
    expect { described_class.perform_now(account.id) }.to have_enqueued_job(pedido).with(account.id)
    modelos_do_lembrete(config.aviso_inbox, { 30 => 'PENDING', 15 => 'PENDING', 7 => 'APPROVED' })
    expect { described_class.perform_now(account.id) }.not_to have_enqueued_job(pedido)
  end

  it 'desligado, sem a carteira ou com a conta suspensa, nada sai' do
    cliente_com_seguro(10)
    mudancas = [-> { config.update!(aviso_ligado_em: nil) }, -> { sem_a_carteira!(account) }, -> { account.update!(status: :suspended) }]

    mudancas.each do |mudar|
      ActiveRecord::Base.transaction(requires_new: true) do
        mudar.call
        expect { described_class.perform_now(account.id) }.not_to have_enqueued_job(do_cliente)
        raise ActiveRecord::Rollback
      end
    end
  end

  it 'o job do cliente confere de novo: a conta que desligou nesse meio-tempo não manda' do
    contato = cliente_com_seguro(10)
    conversa_com(contato, caixa, quando: 40.days.ago)
    config.update!(aviso_ligado_em: nil)

    expect { do_cliente.perform_now(account.id, contato.id) }.not_to change(Message.outgoing, :count)

    config.update!(aviso_ligado_em: 60.days.ago)
    expect { do_cliente.perform_now(account.id, contato.id) }.to change(Message.outgoing, :count).by(1)
  end
end
