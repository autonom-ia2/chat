require 'rails_helper'

# #3326 — uma importação por vez na instalação inteira, e nenhuma presa para sempre.
RSpec.describe Waha::Trazidas::Fila, :aggregate_failures do
  include ActiveJob::TestHelper
  include_context 'with caixa que voltou'

  let(:outra_conta) { create(:account) }
  let(:outra_caixa) do
    caixa_do_motor(outra_conta, create(:user, account: outra_conta, role: :administrator), sessao: '5511900000002').inbox.tap do |inbox|
      queda(inbox, desde: caiu, ate: voltou)
    end
  end

  def na_fila(inbox, **atributos)
    trazida_em_andamento(inbox, situacao: :fila, comecou_em: nil, ultimo_sinal_em: nil, **atributos)
  end

  def rodar = described_class.new.perform

  it 'manda o conector ler o período, e a segunda espera a primeira terminar' do
    primeira = na_fila(caixa)
    segunda = na_fila(outra_caixa)

    2.times { rodar }
    expect([primeira, segunda].map { |trazida| trazida.reload.situacao }).to eq(%w[trazendo fila])
    expect(pedidos).to eq([{ event: 'c2y_history_pull', import_id: primeira.id, account: { id: account.id }, inbox: { id: caixa.id },
                             run: agora.to_i, from: caiu.to_i, to: voltou.to_i, groups: false, after: nil }])

    terminar(primeira)
    rodar
    expect(segunda.reload.situacao).to eq('trazendo')
    expect(pedidos.last).to include(import_id: segunda.id)
  end

  it 'o banco não deixa duas juntas: quem chega depois continua na fila, sem falar com o conector' do
    trazida_em_andamento(outra_caixa)
    atrasada = na_fila(caixa)
    allow(Waha::Trazida).to receive(:trazendo).and_return(Waha::Trazida.none)

    rodar

    expect(atrasada.reload.situacao).to eq('fila')
    expect(pedidos).to be_empty
  end

  it 'a fila lida duas vezes ao mesmo tempo começa a importação uma vez só' do
    trazida = na_fila(caixa)
    lida_antes = Waha::Trazida.find(trazida.id)
    rodar
    allow(Waha::Trazida).to receive(:trazendo).and_return(Waha::Trazida.none)
    allow(Waha::Trazida).to receive(:fila).and_return(class_double(Waha::Trazida, where: class_double(Waha::Trazida, order: [lida_antes])))

    rodar

    expect(pedidos.size).to eq(1)
    expect(trazida.reload).to have_attributes(situacao: 'trazendo', comecou_em: agora)
  end

  it 'espera a hora de começar, e a caixa que caiu de novo não segura as outras' do
    cedo = na_fila(caixa, comecar_em: agora + 5.minutes)
    rodar
    expect(cedo.reload.situacao).to eq('fila')

    cedo.update!(comecar_em: agora - 1.hour)
    Waha::Conexao.abertas.find_by!(inbox_id: caixa.id).update!(caiu_em: agora)
    segunda = na_fila(outra_caixa)
    rodar
    expect([cedo, segunda].map { |trazida| trazida.reload.situacao }).to eq(%w[fila trazendo])
  end

  it 'o pedido não chegou ao conector: a pessoa vê que falhou, e o erro vai ao log sem endereço' do
    trazida = na_fila(caixa)
    allow(Waha::RichNative::MessageActionTrigger).to receive(:new)
      .and_return(instance_double(Waha::RichNative::MessageActionTrigger).tap { |t| allow(t).to receive(:execute).and_raise(SafeFetch::Error, 'x') })

    perform_enqueued_jobs(only: Waha::Trazidas::ArrumarJob) { rodar }

    expect(trazida.reload).to have_attributes(situacao: 'falhou', erro: 'pedido_nao_entregue')
  end

  it 'sem sinal do conector por meia hora, para, arruma o que já chegou e dá para continuar' do
    trazida = trazida_em_andamento
    gravar(trazida, do_historico('S1', hora: agora - 1.day))
    travel_to(agora + 29.minutes)
    rodar
    expect(trazida.reload.situacao).to eq('trazendo')

    mais_tarde(agora + 31.minutes)
    perform_enqueued_jobs(only: Waha::Trazidas::ArrumarJob) { rodar }

    expect(trazida.reload).to have_attributes(situacao: 'parou', erro: 'sem_sinal', sem_resposta: 1)
    expect(Waha::Trazidas::Pedir.new(caixa, dono).continuar!).to have_attributes(id: trazida.id, situacao: 'fila')
  end

  it 'o processo caiu enquanto arrumava: depois de 15 minutos, arruma de novo' do
    trazida = trazida_em_andamento
    trazida.encerrar!('pronta')

    travel_to(agora + 14.minutes)
    expect { rodar }.not_to have_enqueued_job(Waha::Trazidas::ArrumarJob)
    travel_to(agora + 16.minutes)
    perform_enqueued_jobs(only: Waha::Trazidas::ArrumarJob) { rodar }

    expect(trazida.reload.situacao).to eq('pronta')
  end

  it 'enquanto arrumar anda, não manda de novo; se em 2 horas não deu certo, solta a fila e a pessoa pode tentar' do
    trazida = trazida_em_andamento
    trazida.encerrar!('pronta')
    travel_to(agora + 20.minutes)
    trazida.update!(ultimo_sinal_em: agora + 19.minutes)
    expect { rodar }.not_to have_enqueued_job(Waha::Trazidas::ArrumarJob)

    seguinte = na_fila(outra_caixa)
    mais_tarde(agora + 121.minutes)
    rodar

    expect(trazida.reload).to have_attributes(situacao: 'falhou', erro: 'nao_arrumou')
    expect(seguinte.reload.situacao).to eq('trazendo')
    expect(Waha::Trazidas::Pedir.new(caixa, dono).continuar!).to have_attributes(id: trazida.id, situacao: 'fila', desfecho: nil)
  end

  it 'o trabalho de cada minuto só roda a fila' do
    trazida = na_fila(caixa)
    Waha::Trazidas::FilaJob.perform_now
    expect(trazida.reload.situacao).to eq('trazendo')
  end
end
