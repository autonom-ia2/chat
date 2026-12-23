require 'rails_helper'

# #4066 — o telefone da assistência só com a placa. Os dados são fictícios.
RSpec.describe Carteira::AssistenciaPelaPlaca, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:hoje) { Carteira::Selo.hoje(account) }
  let(:numero) { create(:contact_inbox, contact: create(:contact, account: account), inbox: create(:inbox, account: account)) }

  def seguro(**campos)
    create(:carteira_apolice, account: account, seguradora: 'Seguradora Exemplo', **campos)
  end

  def com_telefone(apolice)
    guardar_pdf_na(apolice)
    linhas = [{ 'nome' => 'Guincho', 'contratada' => true, 'telefone' => '0800 000 0004' },
              { 'nome' => 'Vidros', 'contratada' => true, 'franquia' => 'R$ 350,00' },
              { 'nome' => 'Chaveiro', 'contratada' => false, 'telefone' => '0800 000 0005' }]
    apolice.update!(coberturas: { 'linhas' => linhas }, coberturas_do_pdf: apolice.pdf.blob_id)
  end

  def da_placa(placa, quem = numero) = described_class.new(account, placa, quem).call

  it 'traz a seguradora e o telefone do que foi contratado, pela placa guardada ou pela escrita no carro' do
    com_telefone(seguro(placa: 'ABC1D23'))
    com_telefone(seguro(bem: 'Carro Exemplo 2022 Placa: DEF–4G56'))
    com_telefone(seguro(bem: "Carro Exemplo 2022 Placa: GHI\u00A07J89"))
    esperado = { seguradora: 'Seguradora Exemplo', telefones: ['Guincho: 0800 000 0004'] }

    expect(da_placa('abc-1d23')).to eq(esperado)
    expect(da_placa('DEF4G56')).to eq(esperado)
    expect(da_placa('GHI7J89')).to eq(esperado)
  end

  it 'a apólice com muitos telefones não estoura a resposta' do
    apolice = com_telefone(seguro(placa: 'ABC1D23')) && Carteira::Apolice.find_by!(placa: 'ABC1D23')
    muitas = Array.new(60) { |n| { 'nome' => "#{n} #{'x' * 190}", 'contratada' => true, 'telefone' => '0800 000 0004' } }
    apolice.update!(coberturas: { 'linhas' => muitas })

    expect(da_placa('ABC1D23')[:telefones].join.length).to be < 400
  end

  it 'a apólice ainda não lida traz só a seguradora e entra na fila agora' do
    allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
    guardar_pdf_na(seguro(placa: 'ABC1D23'))

    expect { expect(da_placa('ABC1D23')).to eq(seguradora: 'Seguradora Exemplo', telefones: []) }
      .to have_enqueued_job(Carteira::LerCoberturasJob).on_queue('leituras_agora')
  end

  it 'cada número consulta cinco placas por dia; a que ele já consultou não conta de novo, e o outro número tem as dele' do
    seguro(placa: 'ABC1D23')
    seguro(placa: 'DEF4G56')
    expect(da_placa('ABC1D23')).to be_present
    4.times { |n| da_placa("AAA1B2#{n}") }

    expect(da_placa('DEF4G56')).to be_nil
    expect(da_placa('ABC1D23')).to be_present
    expect(da_placa('DEF4G56', create(:contact_inbox, contact: numero.contact, inbox: create(:inbox, account: account)))).to be_present
  end

  it 'o dia conta da primeira placa: outra placa não renova o prazo' do
    da_placa('AAA1B20')
    chave = "carteira:placas_consultadas:#{numero.id}"
    expect(Redis::Alfred.ttl(chave)).to be_between(1, 1.day.to_i)
    Redis::Alfred.expire(chave, 100)
    da_placa('AAA1B21')

    expect(Redis::Alfred.ttl(chave)).to be_between(1, 100)
  end

  it 'nada para o seguro que não vale hoje, o de outra conta e a placa fora da forma' do
    seguro(placa: 'ABC1D23', cancelado_em: Time.current)
    seguro(placa: 'ABC1D23', inicio_vigencia: hoje - 400, fim_vigencia: hoje - 1)
    seguro(placa: 'ABC1D23', inicio_vigencia: hoje + 1, fim_vigencia: hoje + 300)
    create(:carteira_apolice, placa: 'ABC1D23')

    expect(da_placa('ABC1D23')).to be_nil
    expect(da_placa('12')).to be_nil
    expect(da_placa(nil)).to be_nil
  end
end
