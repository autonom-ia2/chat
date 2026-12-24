require 'rails_helper'

# "Anota o CPF do Pedro" (#4082): o Guia gravava numa chave que nenhuma tela lê, dizia "salvei" e a ficha ficava vazia.
# Contra a aplicação de verdade: o que importa é onde o valor foi parar.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'O Guia grava onde a ficha lê' do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:acoes) { Autonomia::Guide::Acoes.new(account: conta, user: admin) }
  let(:pedro) { create(:contact, account: conta, name: 'Pedro Lima', custom_attributes: { 'cor' => 'azul' }) }

  def campo(chave, nome, **outros)
    conta.custom_attribute_definitions.create!(attribute_key: chave, attribute_display_name: nome, attribute_model: :contact_attribute, **outros)
  end

  def altera(corpo)
    acoes.executar('PATCH contacts/:id', { caminho: { id: pedro.id }, corpo: corpo })
  end

  describe 'o CPF' do
    [
      { custom_attributes: { cpf: '123.456.789-09' } },
      { custom_attributes: { 'CPF' => '123.456.789-09' } },
      { additional_attributes: { cpf: '123.456.789-09' } }
    ].each do |corpo|
      it "vai para a linha do CPF com #{corpo.to_json}, e o que já havia fica", :aggregate_failures do
        resultado = altera(corpo)

        expect(resultado.ok).to be(true)
        expect(pedro.reload.custom_attributes).to eq('cor' => 'azul', 'cpf' => '12345678909')
        expect(pedro.additional_attributes).not_to have_key('cpf')
        expect(resultado.aviso).to include('Reli o registro e está gravado: custom_attributes.cpf = "12345678909"')
      end
    end

    it 'vai para a linha dele mesmo quando a conta tem um campo de nome parecido', :aggregate_failures do
      campo('c.p.f', 'C.P.F. antigo')
      pedro.update!(custom_attributes: { 'c.p.f' => 'conferir' })
      altera({ custom_attributes: { 'Cpf' => '123.456.789-09' } })

      expect(pedro.reload.custom_attributes).to eq('c.p.f' => 'conferir', 'cpf' => '12345678909')
    end

    it 'o que não é número de documento fica como a pessoa escreveu' do
      altera({ custom_attributes: { cpf: 'não informou' } })

      expect(pedro.reload.custom_attributes['cpf']).to eq('não informou')
    end

    it 'vale também para quem é criado agora, e relê o contato novo', :aggregate_failures do
      resultado = acoes.executar('POST contacts', { corpo: { name: 'Rita', custom_attributes: { 'CPF' => '123.456.789-09' } } })

      expect(conta.contacts.find_by(name: 'Rita').custom_attributes['cpf']).to eq('12345678909')
      expect(resultado.aviso).to include('está gravado: custom_attributes.cpf')
    end
  end

  describe 'os campos da conta' do
    before { campo('plano_atual', 'Plano', attribute_display_type: :list, attribute_values: %w[Ouro Prata]) }

    it 'aceita o nome que a pessoa vê no lugar da chave' do
      altera({ custom_attributes: { 'Plano' => 'Ouro' } })

      expect(pedro.reload.custom_attributes).to include('plano_atual' => 'Ouro')
    end

    it 'a cidade vai para a linha da cidade' do
      altera({ custom_attributes: { cidade: 'Santos' } })

      expect(pedro.reload.additional_attributes['city']).to eq('Santos')
    end

    it 'não passa por cima da chave certa que veio no mesmo pedido' do
      altera({ custom_attributes: { 'Plano' => 'Prata', 'plano_atual' => 'Ouro' } })

      expect(pedro.reload.custom_attributes).to include('plano_atual' => 'Ouro', 'Plano' => 'Prata')
    end

    it 'não põe num campo escondido o que veio pelo nome' do
      campo('plano_velho', 'Convênio', oculto_na_tela: true)
      altera({ custom_attributes: { 'Convênio' => 'Ouro' } })

      expect(pedro.reload.custom_attributes).to include('Convênio' => 'Ouro')
    end

    it 'duas grafias da mesma chave no pedido: nenhum valor se perde' do
      altera({ custom_attributes: { 'CPF' => '123.456.789-09', 'Cpf' => 'conferir' } })

      expect(pedro.reload.custom_attributes).to include('cpf' => '12345678909', 'Cpf' => 'conferir')
    end

    it 'diz ao modelo quando nenhuma tela mostra o que ele gravou', :aggregate_failures do
      resultado = altera({ additional_attributes: { profissao: 'médica' } })

      expect(resultado.ok).to be(true)
      expect(resultado.aviso).to include('Nenhuma tela mostra additional_attributes.profissao')
    end

    it 'o retorno automático desligado vale, e o modelo não ouve que nenhuma tela mostra', :aggregate_failures do
      resultado = altera({ additional_attributes: { crm_ai_followup_disabled: true } })

      expect(pedro.reload.additional_attributes['crm_ai_followup_disabled']).to be(true)
      expect(resultado.aviso).to include('está gravado: additional_attributes.crm_ai_followup_disabled')
      expect(resultado.aviso).not_to include('Nenhuma tela')
    end

    it 'na empresa essa chave não desliga nada, e continua fora da tela' do
      ficha = Autonomia::Guide::Formatos::ChavesDaFicha.new('PATCH companies/:id', conta)

      expect(ficha.fora_da_tela?('additional_attributes', 'crm_ai_followup_disabled')).to be(true)
    end

    it 'não comenta nada quando a ação não mexe nesses campos' do
      expect(altera({ name: 'Pedro Souza' }).aviso).to be_nil
    end
  end

  describe 'o formato que o modelo lê antes' do
    def formato(acao, campo: nil)
      Autonomia::Guide::Formatos.resumo_para_o_modelo(acao, campo: campo, conta: conta)
    end

    it 'traz as chaves da ficha e os campos desta conta, sem os escondidos nem os de outra conta', :aggregate_failures do
      campo('plano_atual', 'Plano', attribute_display_type: :list, attribute_values: %w[Ouro Prata])
      campo('interno', 'Uso interno', oculto_na_tela: true)
      create(:custom_attribute_definition, account: create(:account), attribute_key: 'de_fora', attribute_model: :contact_attribute)

      texto = formato('PATCH contacts/:id')

      expect(texto).to include('- cpf: CPF, só os 11 dígitos', '- city: Cidade', '- plano_atual: Plano, um de: Ouro, Prata',
                               'POST custom_attribute_definitions (attribute_model "contact_attribute")')
      expect(texto).not_to include('interno')
      expect(texto).not_to include('de_fora')
      expect(formato('PATCH contacts/:id', campo: 'custom_attributes')).to include('- cpf: CPF')
    end

    it 'não muda nada nas ações sem esses campos' do
      expect(formato('POST labels')).to eq(Autonomia::Guide::Formatos.resumo_para_o_modelo('POST labels'))
    end

    it 'na conversa, lembra do merge, que sem ele apaga os outros campos' do
      expect(formato('POST conversations/:id/custom_attributes')).to include('merge: true')
    end
  end

  it 'a releitura que falha não vira "não foi feito"', :aggregate_failures do
    allow(Contact).to receive(:where).and_wrap_original do |original, *args|
      args.first == { account_id: conta.id } ? raise(ActiveRecord::StatementInvalid, 'fora') : original.call(*args)
    end

    resultado = altera({ custom_attributes: { cpf: '123.456.789-09' } })

    expect(resultado.ok).to be(true)
    expect(resultado.aviso).to be_nil
  end
end
# rubocop:enable RSpec/DescribeClass
