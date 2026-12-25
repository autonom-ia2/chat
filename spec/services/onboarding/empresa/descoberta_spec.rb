require 'rails_helper'

# #4087 (5.1 a 5.3): quem é a empresa que acabou de criar a conta. A rede é toda dublada: os sites, o cadastro do CNPJ
# (BrasilAPI) e o registro do domínio (Registro.br).
RSpec.describe Onboarding::Empresa::Descoberta do
  let(:site) { Onboarding::Empresa::Site }
  let(:pneus) { '81403412000174' }
  let(:agencia) { '45987005000198' }
  let(:sobre) { 'Pneus novos, alinhamento e balanceamento para carro e caminhonete, com troca na hora. ' * 5 }

  before do
    resolver_hosts_das_prontas
    allow(Resolv).to receive(:getaddresses).with('rdap.registro.br').and_return(['93.184.216.70'])
    allow(site).to receive(:baixar).and_raise(Autonomia::Prospecting::SafePageFetcher::FetchFailed, 'http_404')
    %w[https://rdap.registro.br/domain/{dominio} https://brasilapi.com.br/api/cnpj/v1/{cnpj} https://minhareceita.org/{cnpj}
       https://api.opencnpj.org/{cnpj}].each do |endereco|
      stub_request(:get, Addressable::Template.new(endereco))
        .to_return(status: 404, body: '{}', headers: { 'Content-Type' => 'application/json' })
    end
  end

  def abre(endereco, corpo, titulo: 'Pneus Sul', descricao: 'Pneus e alinhamento em Curitiba')
    pagina = Autonomia::Prospecting::SafePageFetcher::Page.new(
      body: "<html><head><title>#{titulo}</title><meta name=\"description\" content=\"#{descricao}\"></head><body>#{corpo}</body></html>",
      uri: URI.parse(endereco), charset: 'UTF-8', truncated: false
    )
    allow(site).to receive(:baixar).with(endereco).and_return(pagina)
  end

  def cadastro(cnpj, razao, **outros)
    fonte_responde("https://brasilapi.com.br/api/cnpj/v1/#{cnpj}",
                   { razao_social: razao, descricao_situacao_cadastral: 'ATIVA', natureza_juridica: 'Sociedade Empresária Limitada',
                     cnae_fiscal: 4_530_705, cnae_fiscal_descricao: 'Comércio a varejo de pneumáticos',
                     municipio: 'CURITIBA', uf: 'PR' }.merge(outros))
  end

  def dono(dominio, cnpj, tipo: 'cnpj')
    fonte_responde("https://rdap.registro.br/domain/#{dominio}",
                   { entities: [{ roles: ['registrant'], publicIds: [{ type: tipo, identifier: cnpj }], legalRepresentative: 'FULANO DE TAL' }] },
                   tipo: 'application/rdap+json')
  end

  def quadro(cnpj, *nomes)
    socios = nomes.map { |nome| instance_double(Autonomia::Prospecting::Research::Registry::Partner, natural_person?: true, name: nome) }
    allow(Autonomia::Prospecting::Research::Registry).to receive(:fetch).with(cnpj).and_return(double(failed?: false, qsa: socios)) # rubocop:disable RSpec/VerifiedDoubles
  end

  def descobrir(nome: 'Pneus Sul', email: 'carla@pneussul.com.br', **outros)
    described_class.new(nome: nome, email: email, **outros).perform
  end

  describe 'com o domínio da empresa no e-mail' do
    it 'chega sabendo o ramo e a cidade, sem perguntar' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      resultado = descobrir

      expect(resultado.situacao).to eq(:clara)
      expect(resultado.achadas.sole).to have_attributes(nome: 'Pneus Sul', atividade: 'Comércio a varejo de pneumáticos', cidade: 'Curitiba',
                                                        uf: 'PR', cnpj: pneus, site: 'pneussul.com.br',
                                                        descricao: 'Pneus e alinhamento em Curitiba')
      expect(resultado.fontes).to eq(%w[site cnpj])
    end

    it 'o site que não abre não impede: o dono do domínio diz qual é a empresa' do
      dono('pneussul.com.br', '81.403.412/0001-74')
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      expect(descobrir).to have_attributes(situacao: :clara, fontes: ['cnpj'])
    end

    it 'razão social diferente do nome da loja vale quando o rodapé e o registro do domínio concordam' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
      dono('pneussul.com.br', '81.403.412/0001-74')
      cadastro(pneus, 'C E R COMERCIO DE AUTOPECAS LTDA')

      expect(descobrir.achadas.sole).to have_attributes(nome: 'Pneus Sul', cnpj: pneus)
    end

    it 'o CNPJ da agência que fez o site não vira a empresa' do
      abre('https://pneussul.com.br', "#{sobre} Feito por Agência Web, CNPJ 45.987.005/0001-98")
      cadastro(agencia, 'AGENCIA WEB LTDA', cnae_fiscal_descricao: 'Marketing direto')

      resultado = descobrir

      expect(resultado.situacao).to eq(:clara)
      expect(resultado.achadas.sole).to have_attributes(nome: 'Pneus Sul', cnpj: nil, atividade: nil)
    end

    it 'nem quando a agência está no rodapé e no registro do domínio' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 45.987.005/0001-98")
      dono('pneussul.com.br', '45.987.005/0001-98')
      cadastro(agencia, 'AW SERVICOS LTDA', nome_fantasia: 'AGENCIA WEB')

      expect(descobrir.achadas.sole).to have_attributes(nome: 'Pneus Sul', cnpj: nil, atividade: nil)
    end

    it 'nem quando a agência não tem nome fantasia: o ramo dela diz que faz site' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 45.987.005/0001-98")
      dono('pneussul.com.br', '45.987.005/0001-98')
      cadastro(agencia, 'AW SERVICOS LTDA', cnae_fiscal: 6_201_501, cnae_fiscal_descricao: 'Desenvolvimento de programas')

      expect(descobrir.achadas.sole).to have_attributes(nome: 'Pneus Sul', cnpj: nil, atividade: nil)
    end

    it 'o site fora do ar e o domínio em nome de uma pessoa não mostram os dados dela com o nome da loja' do
      dono('pneussul.com.br', '45.987.005/0001-98')
      cadastro(agencia, 'JOSE PEREIRA 12345678909', natureza_juridica: 'Empresário (Individual)')

      expect(descobrir).to have_attributes(situacao: :nada, achadas: [])
    end

    it 'o site fora do ar e o domínio em nome de outra empresa viram uma pergunta, com o nome do cadastro' do
      dono('pneussul.com.br', '45.987.005/0001-98')
      cadastro(agencia, 'AGENCIA WEB LTDA', cnae_fiscal_descricao: 'Marketing direto')

      resultado = descobrir

      expect(resultado.situacao).to eq(:duvida)
      expect(resultado.achadas.sole).to have_attributes(nome: 'Agencia Web', cnpj: agencia, atividade: 'Marketing direto')
    end

    it 'quem escreveu um nome que o site não tem recebe a pergunta, com o que foi achado' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      resultado = descobrir(nome: 'Oficina do João')

      expect(resultado.situacao).to eq(:duvida)
      expect(resultado.achadas.sole).to have_attributes(nome: 'Pneus Sul', trecho: nil, descricao: nil)
    end

    it 'sem nome de empresa, o domínio que leva a uma página de outro não vale' do
      pagina = Autonomia::Prospecting::SafePageFetcher::Page.new(
        body: "<title>Facebook</title><body>#{sobre}</body>", uri: URI.parse('https://www.facebook.com/'), charset: 'UTF-8', truncated: false
      )
      allow(site).to receive(:baixar).with('https://pneussul.com.br').and_return(pagina)

      expect(descobrir(nome: nil).situacao).not_to eq(:clara)
    end

    it 'a empresa baixada não vale' do
      dono('pneussul.com.br', '81.403.412/0001-74')
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA', descricao_situacao_cadastral: 'BAIXADA')

      expect(descobrir.situacao).to eq(:nada)
    end

    it 'o site .com que não abre: o dono do mesmo endereço em .com.br vira a pergunta, com o nome dele' do
      dono('pneussul.com.br', '81.403.412/0001-74')
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      resultado = descobrir(email: 'carla@pneussul.com')

      expect(resultado).to have_attributes(situacao: :duvida, fontes: ['cnpj'])
      expect(resultado.achadas.sole).to have_attributes(cnpj: pneus, nome: 'Pneus Sul Comercio')
    end

    it 'o dono do endereço .com.br com outro nome não aparece' do
      dono('pneussul.com.br', '81.403.412/0001-74')
      cadastro(pneus, 'AGENCIA CRIATIVA LTDA')

      expect(descobrir(email: 'carla@pneussul.com').situacao).to eq(:nada)
    end
  end

  it 'subdomínio de provedor também é de todo mundo' do
    abre('https://uol.com.br', sobre, titulo: 'UOL')

    expect(descobrir(nome: nil, email: 'carla@vip.uol.com.br')).to have_attributes(situacao: :nada, fontes: [])
  end

  describe 'com e-mail de provedor' do
    let(:de_provedor) { { email: 'carla@gmail.com' } }

    before do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')
    end

    it 'nome igual não decide: vira a pergunta' do
      quadro(pneus, 'JOSE PEREIRA')

      expect(descobrir(**de_provedor, pessoa: 'Carla Souza')).to have_attributes(situacao: :duvida, fontes: %w[site cnpj])
    end

    it 'a pessoa no quadro da empresa decide, e nenhum sócio sai no resultado' do
      quadro(pneus, 'CARLA MARIA DE SOUZA')

      resultado = descobrir(**de_provedor, pessoa: 'Carla Souza')

      expect(resultado.situacao).to eq(:clara)
      expect(resultado.to_json.upcase).not_to include('MARIA')
    end

    it 'o nome da conta que é o nome da pessoa não é empresa: nem procura' do
      expect(descobrir(**de_provedor, nome: 'Carla Souza', pessoa: 'Carla Souza')).to have_attributes(situacao: :nada, fontes: [])
      expect(site).not_to have_received(:baixar)
    end
  end

  describe 'a busca paga' do
    let(:busca) { Onboarding::Empresa::BuscaPaga }

    before { allow(busca).to receive_messages(disponivel?: true, cnpjs: [pneus]) }

    it 'só roda quando pedida e quando o grátis não achou nada' do
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      expect(descobrir(email: 'carla@gmail.com').situacao).to eq(:nada)
      expect(busca).not_to have_received(:cnpjs)
      expect(descobrir(email: 'carla@gmail.com', paga: true)).to have_attributes(situacao: :duvida, fontes: ['busca_paga'])
    end

    it 'com o site da empresa lido, ninguém paga' do
      abre('https://pneussul.com.br', sobre)

      descobrir(paga: true)

      expect(busca).not_to have_received(:cnpjs)
    end
  end

  describe 'com a resposta da pessoa' do
    it 'o site que ela mandou vale, mesmo com outro nome' do
      abre('https://pneussul.com.br', sobre)

      resultado = descobrir(nome: 'Loja da Carla', email: 'carla@gmail.com', resposta: { site: 'https://www.pneussul.com.br/contato' })

      expect(resultado).to have_attributes(situacao: :clara)
      expect(resultado.achadas.sole.site).to eq('pneussul.com.br')
    end

    it 'o Instagram que ela mandou não vira a empresa Instagram' do
      abre('https://instagram.com', sobre, titulo: 'Instagram')

      expect(descobrir(nome: nil, email: 'carla@gmail.com', resposta: { site: 'instagram.com/pneussul' }).situacao).to eq(:nada)
      expect(site).not_to have_received(:baixar)
    end

    it 'o CNPJ que ela mandou e não abriu não leva à empresa do e-mail' do
      abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      expect(descobrir(nome: nil, resposta: { cnpj: '45.987.005/0001-98' }).situacao).to eq(:nada)
    end

    [{ cnpj: '45.987.005/0001-98' }, { site: 'docelar.com.br' }].each do |resposta|
      it "o #{resposta.keys.first} que ela mandou e não abriu não leva à empresa dela que tem o nome da conta" do
        abre('https://pneussul.com.br', "#{sobre} CNPJ 81.403.412/0001-74")
        cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')
        quadro(pneus, 'CARLA MARIA DE SOUZA')
        dela = { email: 'carla@gmail.com', pessoa: 'Carla Souza' }

        expect(descobrir(**dela).situacao).to eq(:clara)
        expect(descobrir(**dela, resposta: resposta)).to have_attributes(situacao: :nada, achadas: [])
      end
    end

    it 'com o CNPJ de outra empresa, o nome é o do cadastro, não o da conta' do
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      expect(descobrir(nome: 'Teste da Carla', email: 'carla@gmail.com', resposta: { cnpj: pneus }).achadas.sole.nome).to eq('Pneus Sul Comercio')
    end

    it 'o CNPJ que ela mandou vale' do
      cadastro(pneus, 'PNEUS SUL COMERCIO LTDA')

      expect(descobrir(nome: nil, email: 'carla@gmail.com', resposta: { cnpj: '81.403.412/0001-74' }).achadas.sole.nome).to eq('Pneus Sul Comercio')
    end
  end

  ['Empresário (Individual)', nil].each do |natureza|
    it "a razão social que é o nome da pessoa nunca sai (natureza jurídica: #{natureza || 'ausente'})" do
      cadastro(pneus, 'JOSE PEREIRA 12345678909', natureza_juridica: natureza)

      achada = descobrir(nome: nil, email: 'jose@gmail.com', resposta: { cnpj: '81.403.412/0001-74' }).achadas.sole

      expect(achada).to have_attributes(cnpj: pneus, atividade: 'Comércio a varejo de pneumáticos', nome: nil)
      expect(achada.to_h.values.join(' ')).not_to include('12345678909')
    end
  end

  it 'o CPF de quem registrou o domínio não é usado' do
    dono('pneussul.com.br', '123.456.789-09', tipo: 'cpf')

    expect(descobrir.situacao).to eq(:nada)
  end

  it 'defeito inesperado vira a pergunta, e fica registrado' do
    allow(site).to receive(:ler).and_raise(TypeError)
    rastreador = instance_double(ChatwootExceptionTracker, capture_exception: nil)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)

    expect(descobrir.situacao).to eq(:nada)
    expect(rastreador).to have_received(:capture_exception)
  end
end
