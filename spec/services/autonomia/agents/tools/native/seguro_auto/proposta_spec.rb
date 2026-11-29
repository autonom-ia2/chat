require 'rails_helper'

# #3273 (T14): a proposta antes do convert, sem IO. Os dados resolvidos (o vazio vale como ausente; e-mail e telefone
# guardados), a forma deles, a chave pela `Chaves` (normalização única) e o corpo só anual. Dados fictícios.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Proposta do
  let(:hoje) { Date.new(2026, 11, 29) }
  let(:faixas) do
    [{ 'de' => 1, 'ate' => 1, 'total' => '3118.92', 'parcela' => '3118.92' },
     { 'de' => 2, 'ate' => 4, 'total' => '3286.92', 'parcela' => '821.73' },
     { 'de' => 5, 'ate' => 10, 'total' => '3454.08', 'parcela' => '345.41' }]
  end
  let(:plano) do
    { 'chave' => 'completo', 'nome' => 'Completo', 'selecao' => { 'roubo-e-furto' => 'theft-total-loss' },
      'precos' => { 'total' => '3454.08', 'a_vista' => '3118.92', 'faixas' => faixas, 'max_parcelas' => 10 } }
  end
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeAuto.new(id: 7, quote_id: 'q-1', planos: [plano], condicoes: { 'renovacao' => false },
                                         dados_pessoais: { 'email' => 'guardado@exemplo.test', 'telefone' => '31977776666' })
  end

  before { enable_test_encryption! }

  def proposta(telefone_do_contato: '+5531988887777', **params)
    base = { 'plano' => 'completo', 'parcelas' => 1, 'email' => nil, 'telefone' => nil, 'inicio_vigencia' => nil }
    described_class.new(cotacao: cotacao, params: base.merge(params.transform_keys(&:to_s)),
                        telefone_do_contato: telefone_do_contato, hoje: hoje)
  end

  it 'corpo só anual, com installments inteiro e sem ci_code fora da renovação (R1, C18)' do
    expect(proposta(parcelas: '10').corpo).to eq('quote_uuid' => 'q-1', 'email' => 'guardado@exemplo.test',
                                                 'given_phone_number' => '31977776666', 'policy_type' => 'annual',
                                                 'installments' => 10, 'scheduling_date' => nil)
  end

  it 'renovação: ci_code guardado no corpo; sem ele, sem_codigo_ci?' do
    cotacao.condicoes = { 'renovacao' => true, 'codigo_ci' => ' CI-0001 ' }
    expect(proposta.corpo).to include('ci_code' => 'CI-0001')
    expect(proposta.sem_codigo_ci?).to be(false)

    cotacao.condicoes = { 'renovacao' => true, 'codigo_ci' => '' }
    expect(proposta.sem_codigo_ci?).to be(true)
  end

  it 'telefone: DDI 55 e zero de operadora saem; ausente ou vazio usa o guardado e depois o do contato' do
    expect(proposta(telefone: '+55 (31) 99999-0000').corpo['given_phone_number']).to eq('31999990000')
    expect(proposta(telefone: '031 99999-0000').corpo['given_phone_number']).to eq('31999990000')
    expect(proposta(telefone: '').corpo['given_phone_number']).to eq('31977776666')

    cotacao.dados_pessoais = {}
    expect(proposta(telefone: nil).corpo['given_phone_number']).to eq('31988887777')
    expect(proposta(telefone_do_contato: nil).faltando).to eq(%w[email telefone])
  end

  it 'faltando: e-mail sem @ ou com espaço, telefone fora de 10 ou 11 dígitos, início no passado ou ilegível' do
    expect(proposta.faltando).to be_empty
    expect(proposta(email: 'joana.exemplo.test').faltando).to eq(['email'])
    expect(proposta(email: 'joana @exemplo.test').faltando).to eq(['email'])
    expect(proposta(telefone: '99990000').faltando).to eq(['telefone'])
    expect(proposta(inicio_vigencia: '2026-11-28').faltando).to eq(['inicio_vigencia'])
    expect(proposta(inicio_vigencia: '28/12/2026').faltando).to eq(['inicio_vigencia'])
    expect(proposta(inicio_vigencia: '2026-11-29').corpo['scheduling_date']).to eq('2026-11-29')
  end

  it 'inicio_vigencia vazio vale assim que pagar, na forma e na chave' do
    expect(proposta(inicio_vigencia: '').faltando).to be_empty
    expect(proposta(inicio_vigencia: '').corpo['scheduling_date']).to be_nil
    expect(proposta(inicio_vigencia: '').chave).to eq(proposta(inicio_vigencia: nil).chave)
  end

  it 'parcelas: de 1 ao max_parcelas do plano' do
    expect(proposta(parcelas: 10).parcelas_validas?).to be(true)
    expect(proposta(parcelas: 0).parcelas_validas?).to be(false)
    expect(proposta(parcelas: 11).parcelas_validas?).to be(false)
    expect(proposta(parcelas: 'dez').parcelas_validas?).to be(false)
    expect(proposta(plano: 'ajuste_9').parcelas_validas?).to be(false)
  end

  it 'chave: o guardado omitido ou repetido é a mesma; outro dado é outra (R6)' do
    omitido = proposta.chave

    expect(proposta(email: ' Guardado@Exemplo.test ', telefone: '+55 31 97777-6666').chave).to eq(omitido)
    expect(proposta(email: 'outro@exemplo.test').chave).not_to eq(omitido)
    expect(proposta(parcelas: 2).chave).not_to eq(omitido)
    expect(proposta(inicio_vigencia: '2026-12-10').chave).not_to eq(omitido)
  end

  it 'total da faixa das parcelas, guardado no plano (R2)' do
    expect(described_class.total_da_faixa(plano, 1)).to eq('3118.92')
    expect(described_class.total_da_faixa(plano, 3)).to eq('3286.92')
    expect(described_class.total_da_faixa(plano, 10)).to eq('3454.08')
  end

  it 'o marcador e a proposta gerada não levam dado pessoal (R4)' do
    guardados = [proposta.marcador, proposta.gerada].map(&:to_json).join

    expect(guardados).not_to include('guardado@exemplo.test', '31977776666', '31988887777')
    expect(proposta.marcador).to include('estado' => 'enviando', 'chave' => proposta.chave)
    expect(proposta.gerada).to include('estado' => 'gerada', 'plano' => 'completo', 'parcelas' => 1, 'link' => nil)
  end

  it 'a reserva leva a chave, o estado e a hora, sem dado pessoal; o contato vai à ficha na forma canônica (T14 correção 1)' do
    travel_to Time.utc(2026, 11, 29, 15, 0, 0) do
      expect(proposta.reserva).to eq('chave' => proposta.chave, 'estado' => 'reservada', 'tentada_em' => Time.current.iso8601)
    end
    expect(proposta.reserva.to_json).not_to include('guardado@exemplo.test', '31977776666')

    cotacao.dados_pessoais = {}
    expect(proposta(email: ' joana@exemplo.test ', telefone: '+55 (31) 99999-0000').contato)
      .to eq('email' => 'joana@exemplo.test', 'telefone' => '31999990000')
  end
end
