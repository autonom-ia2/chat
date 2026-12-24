require 'rails_helper'

# #4143: o lembrete saiu mesmo? O passo sem a mensagem é acertado, e a mensagem que o WhatsApp recusou muda a história.
RSpec.describe Carteira::Renovacao::AvisoAoCliente::Conferir do
  let(:account) { conta_com_carteira }
  let(:caixa) { caixa_do_celular(account) }
  let(:marina) { create(:contact, account: account, phone_number: '+5511900000023') }
  let(:seguro) { criar_apolice(marina, fim_vigencia: 30.days.from_now.to_date) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa, contact: marina) }

  def passo(quando:, **valores)
    seguro.eventos.create!(tipo: 'aviso_renovacao_enviado', quando: quando, valores: { marco: 30, vigencia: seguro.fim_vigencia.iso8601, **valores })
  end

  def mensagem(**campos)
    create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :outgoing, sender: nil, **campos)
  end

  def conferir
    described_class.new(account).call
  end

  it 'o passo que ficou sem mensagem sai, e o lembrete volta a poder sair' do
    passo(quando: 11.minutes.ago)

    conferir

    expect(lembretes_de(seguro)).to be_empty
  end

  it 'se a mensagem chegou a sair, o passo ganha o id dela e fica' do
    pendente = passo(quando: 11.minutes.ago)
    saiu = mensagem(content_attributes: { 'carteira_aviso_renovacao' => { 'passos' => [pendente.id] } })

    conferir

    expect(lembretes_de(seguro).sole.valores['mensagem_id']).to eq(saiu.id)
  end

  it 'não mexe no passo de agora há pouco: a mensagem ainda pode estar saindo' do
    passo(quando: 2.minutes.ago)

    conferir

    expect(lembretes_de(seguro).count).to eq(1)
  end

  it 'a mensagem recusada pelo WhatsApp passa a contar como não chegou, sem mexer nas outras' do
    passo(quando: 1.day.ago, mensagem_id: mensagem(status: :delivered).id)
    passo(quando: 1.hour.ago, mensagem_id: mensagem(status: :failed).id)

    conferir

    expect(lembretes_de(seguro).pluck(:tipo)).to eq(%w[aviso_renovacao_enviado aviso_nao_saiu])
  end
end
