require 'rails_helper'

# #3273 (T12): o pedido da cotação de auto, conferido sem IO. Dados fictícios (o CPF tem dígito verificador válido).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::PedidoDoAuto do
  let(:completo) do
    { 'placa' => 'abc-1d23', 'chassi' => nil, 'cpf' => '123.456.789-09', 'cep_pernoite' => '30110-000', 'cep_residencia' => nil,
      'ja_tem_seguro' => false }
  end

  def pedido(**troca)
    described_class.new(completo.merge(troca.transform_keys(&:to_s)))
  end

  describe '#perfil' do
    it 'sem fora_do_perfil nem modificação: nil' do
      expect(pedido.perfil).to be_nil
    end

    it 'aplicativo: fora_do_perfil com o motivo para a nota (R-P24)' do
      falta = pedido(fora_do_perfil: 'aplicativo').perfil

      expect(falta.codigo).to eq('fora_do_perfil')
      expect(falta.extra).to eq('motivo' => 'aplicativo')
    end

    it 'carro modificado: fora_do_perfil com o motivo modificado' do
      expect(pedido(modificado: true).perfil.extra).to eq('motivo' => 'modificado')
    end

    it 'fora_do_perfil fora do enum: dados_da_cotacao_auto com faltando fora_do_perfil (T10 correção 2)' do
      falta = pedido(fora_do_perfil: 'caminhao').perfil

      expect(falta.codigo).to eq('dados_da_cotacao_auto')
      expect(falta.faltando).to eq(%w[fora_do_perfil])
    end

    it 'fora_do_perfil vazio vale como ausente' do
      expect(pedido(fora_do_perfil: '').perfil).to be_nil
    end
  end

  describe '#faltando' do
    it 'pedido completo: nada falta' do
      expect(pedido.faltando).to eq([])
    end

    it 'só a placa, o resto null: cpf, cep_pernoite e ja_tem_seguro (T16 correção 1)' do
      expect(described_class.new('placa' => 'ABC1D23', 'cpf' => nil, 'cep_pernoite' => nil, 'ja_tem_seguro' => nil).faltando)
        .to eq(%w[cpf cep_pernoite ja_tem_seguro])
    end

    it 'sem placa nem chassi: placa' do
      expect(pedido(placa: '', chassi: nil).faltando).to eq(%w[placa])
    end

    # T12 correção 2: a forma da placa e do chassi, sem chamar a Justos.
    it 'placa antiga e Mercosul, com ou sem hífen, e chassi de 17: nada falta e dá para consultar o carro' do
      ['ABC1234', 'abc-1d23', 'ABC 1D23'].each do |placa|
        expect(pedido(placa: placa).faltando).to eq([])
      end
      expect(pedido(placa: nil, chassi: '9bwzzz377vt004251')).to have_attributes(faltando: [], veiculo?: true)
    end

    it 'placa fora da forma (tamanho ou posição): placa em faltando e nada para consultar' do
      %w[ABC12 ABC12345 AB12345 ABCD123 ABC1DD3].each do |placa|
        expect(pedido(placa: placa)).to have_attributes(faltando: %w[placa], veiculo?: false)
      end
    end

    it 'chassi fora da forma (16 caracteres ou com O): chassi em faltando' do
      %w[9BWZZZ377VT00425 9BWZZZ377VT0O4251].each do |chassi|
        expect(pedido(placa: nil, chassi: chassi)).to have_attributes(faltando: %w[chassi], veiculo?: false)
      end
    end

    # Requisito do T12 aprovado (aplicado no T13): o fora da forma só falta quando o outro também não serve.
    it 'placa fora da forma e chassi válido: consulta pelo chassi, com a placa vazia, e nada falta' do
      dados = pedido(placa: 'ABC12', chassi: '9bwzzz377vt004251')

      expect(dados).to have_attributes(faltando: [], veiculo?: true, placa: '', chassi: '9BWZZZ377VT004251')
    end

    it 'placa válida e chassi fora da forma: consulta pela placa, com o chassi vazio' do
      expect(pedido(chassi: '9BWZZZ377VT00425')).to have_attributes(faltando: [], veiculo?: true, placa: 'ABC1D23', chassi: '')
    end

    it 'placa e chassi fora da forma: os dois em faltando, e o texto pede para conferir a placa ou mandar o chassi' do
      dados = pedido(placa: 'ABC12', chassi: '9BWZZZ377VT00425')

      expect(dados).to have_attributes(faltando: %w[placa chassi], veiculo?: false)
      expect(dados.falta_dos_dados.texto).to include(described_class::TEXTO_DA_PLACA.strip)
    end

    it 'sem placa nem chassi: o texto não fala de placa fora do formato' do
      expect(pedido(placa: nil).falta_dos_dados.texto).not_to include(described_class::TEXTO_DA_PLACA.strip)
    end

    it 'CPF com dígito a menos e CEP de residência curto' do
      expect(pedido(cpf: '1234567890', cep_residencia: '3011').faltando).to eq(%w[cpf cep_residencia])
    end

    it 'renovação com a seguradora e sem a classe: pede a classe' do
      expect(pedido(ja_tem_seguro: true, seguradora_anterior_codigo: 5312).faltando).to eq(%w[classe_de_bonus])
    end

    it 'classe de bônus fora de 0 a 10' do
      expect(pedido(ja_tem_seguro: true, classe_de_bonus: 11).faltando).to eq(%w[classe_de_bonus])
    end

    it 'condutor principal sem parentesco e com CPF curto' do
      condutor = { 'cpf' => '123', 'parentesco' => 'vizinho' }

      expect(pedido(condutor_principal: condutor).faltando).to eq(%w[condutor_principal.cpf condutor_principal.parentesco])
    end
  end

  it 'falta_dos_dados: o código e os nomes, sem valor do cliente' do
    falta = pedido(cpf: nil).falta_dos_dados

    expect(falta.codigo).to eq('dados_da_cotacao_auto')
    expect(falta.faltando).to eq(%w[cpf])
    expect(falta.texto).to include('`cpf`')
    expect(falta.texto).not_to include('30110000')
  end

  it 'normaliza placa, CPF e CEPs; sem CEP de residência vale o do pernoite' do
    expect([pedido.placa, pedido.cpf, pedido.cep_pernoite, pedido.cep_residencia]).to eq(%w[ABC1D23 12345678909 30110000 30110000])
  end

  it 'renovação só com dado da apólice; sem ele, seguro novo com aviso' do
    expect(pedido(ja_tem_seguro: true, classe_de_bonus: 3).renovacao?).to be(true)
    expect(pedido(ja_tem_seguro: true).renovacao?).to be(false)
    expect(pedido(ja_tem_seguro: true).sem_apolice?).to be(true)
  end

  describe '#canonico' do
    it 'o mesmo dado escrito de outro jeito dá o mesmo pedido' do
      expect(pedido.canonico).to eq(pedido(placa: 'ABC1D23', cpf: '12345678909', cep_pernoite: '30110000').canonico)
    end

    it 'o contato não muda o pedido; a cobertura e o plano pronto pedidos mudam' do
      expect(pedido(email: 'a@exemplo.test').canonico).to eq(pedido.canonico)
      expect(pedido(coberturas: { 'carro_reserva' => '30' }).canonico).not_to eq(pedido.canonico)
      expect(pedido(plano: 'roubo_e_furto').canonico).not_to eq(pedido.canonico)
    end
  end

  it 'condutor: os campos digitados DELE, separados dos do segurado' do
    condutor = { 'cpf' => '111.444.777-35', 'parentesco' => 'child', 'data_nascimento' => '2006-05-01' }

    expect(pedido(condutor_principal: condutor, data_nascimento: '1985-03-15').condutor)
      .to eq('cpf' => '11144477735', 'parentesco' => 'child',
             'digitados' => { 'nome' => nil, 'data_nascimento' => '2006-05-01', 'sexo' => nil })
  end
end
