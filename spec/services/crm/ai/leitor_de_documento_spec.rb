require 'rails_helper'

# #3707: a foto do documento vira campos, com a certeza de cada um. Sem chamar IA de verdade: a visão é um dublê. Os
# dados daqui são fictícios (o CPF é o de exemplo da Receita; o cartão, o de teste da bandeira).
RSpec.describe Crm::Ai::LeitorDeDocumento do
  let(:account) { create(:account) }
  let(:mensagem) { create(:message, account: account) }
  let(:leitor) { described_class.new(account: account) }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:cnh) do
    { 'tipo' => 'cnh', 'legivel' => true, 'problema' => 'nenhum',
      'campos' => [{ 'nome' => 'nome', 'valor' => 'Maria Exemplo', 'certeza' => 'alta' },
                   { 'nome' => 'cpf', 'valor' => '111.444.777-35', 'certeza' => 'alta' }] }
  end

  def foto
    mensagem.attachments.create!(account: account, file_type: :image,
                                 file: fixture_file_upload(Rails.root.join('spec/assets/sample.png'), 'image/png'))
  end

  before do
    limpar_redis_do_leitor
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: 'teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create).and_return(text: cnh.to_json)
  end

  describe '#ler' do
    it 'lê os campos pela saída estruturada, guarda no anexo e não paga de novo', :aggregate_failures do
      anexo = foto

      lido = leitor.ler(anexo)
      leitor.ler(anexo.reload)

      expect(lido['campos']).to eq([{ 'nome' => 'nome', 'valor' => 'Maria Exemplo', 'certeza' => 'alta' },
                                    { 'nome' => 'cpf', 'valor' => '11144477735', 'certeza' => 'alta' }])
      expect(anexo.reload.meta[described_class::CHAVE]).to eq(lido)
      expect(cliente).to have_received(:create).once.with(hash_including(schema: described_class::SCHEMA))
    end

    it 'sem chave, sem arquivo ou com PDF de texto não lê nem paga', :aggregate_failures do
      sem_arquivo = mensagem.attachments.create!(account: account, file_type: :image, external_url: 'https://exemplo.invalid/foto.jpg')
      expect(leitor.ler(sem_arquivo)).to be_nil

      expect(leitor.ler(anexar_pdf(mensagem, 'Apólice anterior, classe de bônus 5'))).to be_nil

      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))
      expect(described_class.new(account: account).ler(foto)).to be_nil
      expect(cliente).not_to have_received(:create)
    end

    it 'a falha da leitura não derruba quem chamou e não grava nada', :aggregate_failures do
      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('lento', status: 503))
      anexo = foto

      expect(leitor.ler(anexo)).to be_nil
      expect(anexo.reload.meta).not_to have_key(described_class::CHAVE)
    end
  end

  describe '#conferir' do
    def campo(nome, valor, certeza = 'alta') = { 'nome' => nome, 'valor' => valor, 'certeza' => certeza }

    def conferido(*campos, tipo: 'cnh')
      leitor.conferir('tipo' => tipo, 'legivel' => true, 'problema' => 'nenhum', 'campos' => campos)['campos']
    end

    it 'derruba para certeza baixa o CPF, o CEP e a placa que não conferem', :aggregate_failures do
      expect(conferido(campo('cpf', '111.444.777-36')).sole).to include('valor' => '11144477736', 'certeza' => 'baixa')
      expect(conferido(campo('cep', '01310-10')).sole).to include('valor' => '0131010', 'certeza' => 'baixa')
      expect(conferido(campo('placa', 'AB-1234')).sole).to include('certeza' => 'baixa')
      expect(conferido(campo('placa', 'abc-1d23')).sole).to include('valor' => 'ABC1D23', 'certeza' => 'alta')
      expect(conferido(campo('placa', 'ABC 1234')).sole).to include('valor' => 'ABC1234', 'certeza' => 'alta')
      expect(conferido(campo('cep', '01310-100'), tipo: 'comprovante_de_endereco').sole).to include('valor' => '01310100', 'certeza' => 'alta')
    end

    it 'cartão nunca tem campo, e nenhum valor que pareça número de cartão é guardado', :aggregate_failures do
      expect(conferido(campo('nome', 'MARIA EXEMPLO'), tipo: 'cartao_ou_dado_bancario')).to eq([])
      expect(conferido(campo('renavam', '4111 1111 1111 1111'), campo('nome', 'Maria Exemplo')).map { |item| item['nome'] }).to eq(['nome'])
    end

    it 'fica só com os campos da lista, sem repetir, e com tipo e problema conhecidos', :aggregate_failures do
      lido = leitor.conferir('tipo' => 'passaporte', 'legivel' => 'sim', 'problema' => 'mancha',
                             'campos' => [campo('nome', 'Maria Exemplo'), campo('nome', 'Outra'), campo('senha', '1234'),
                                          campo('uf', 'SP', 'talvez')])

      expect(lido).to include('tipo' => 'outro_documento', 'legivel' => false, 'problema' => 'outro')
      expect(lido['campos']).to eq([campo('nome', 'Maria Exemplo'), campo('uf', 'SP', 'baixa')])
    end

    it 'a descrição curta passa pela trava de números; a do cartão não diz nada além do que ele é', :aggregate_failures do
      foto = leitor.conferir('tipo' => 'nao_e_documento', 'descricao' => 'print com o cartão 4111 1111 1111 1111', 'campos' => [])
      cartao = leitor.conferir('tipo' => 'cartao_ou_dado_bancario', 'descricao' => 'cartão Visa da Maria', 'campos' => [])

      expect(foto['descricao']).to eq('print com o cartão [número de cartão omitido]')
      expect(cartao['descricao']).to eq('foto de um cartão ou de um dado bancário')
    end
  end
end
