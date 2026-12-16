require 'rails_helper'

RSpec.describe Autonomia::CentralDeAjuda::Leitura do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:portal) { create(:portal, slug: 'plataforma', account: conta) }
  let(:video) do
    { 'arquivo' => '/central-de-ajuda/videos/02.04.mp4', 'legenda' => '/central-de-ajuda/videos/02.04.vtt',
      'poster' => '/central-de-ajuda/videos/02.04.jpg', 'duracao' => 12 }
  end
  let(:leitura) { described_class.new(account: conta, account_user: conta.account_users.find_by(user: admin)) }

  def artigo(id, titulo, central = {})
    create(:article, account: conta, portal: portal, slug: "plataforma-#{id.tr('.', '-')}", title: titulo,
                     description: "Sobre #{titulo}", content: 'Passo 1. Passo 2.', status: :published,
                     meta: { 'central' => { 'id' => id, 'me_leve_ate_la' => { 'rota' => 'inbox_view' } }.merge(central) })
  end

  describe '#resumo' do
    # O Guia lê `capitulos[].artigos[]` e usa `rota`: as chaves de antes ficam, as novas só se somam.
    it 'mantém as chaves de antes e soma video, poster e duracao' do
      resumo = leitura.resumo(artigo('02.04', 'Conectar o WhatsApp', 'video' => video))

      expect(resumo).to eq(id: '02.04', ref: '02-04', titulo: 'Conectar o WhatsApp', descricao: 'Sobre Conectar o WhatsApp',
                           capitulo: nil, rota: 'inbox_view', video: true,
                           poster: '/central-de-ajuda/videos/02.04.jpg', duracao: 12)
    end

    it 'diz que não tem vídeo, pôster nem duração quando o artigo não publicou vídeo' do
      resumo = leitura.resumo(artigo('02.05', 'Seus avisos'))

      expect(resumo.values_at(:video, :poster, :duracao)).to eq([false, nil, nil])
    end
  end

  # #3960: o artigo da tela que a instalação desligou some, e volta com a chave.
  describe 'artigo que depende de uma chave da instalação' do
    it 'segue a chave da Cotação' do
      artigo('09.29', 'Cotação da renovação', 'depende_de' => 'cotacao')

      vistos = %w[true false].map do |ligada|
        with_modified_env(INSURANCE_QUOTING_ENABLED: ligada) do
          described_class.new(account: conta, account_user: conta.account_users.first).artigos.size
        end
      end
      expect(vistos).to eq([1, 0])
    end

    it 'só usa chaves que existem nos artigos do repositório' do
      nomes = Autonomia::CentralDeAjuda::Publicador::FONTE.glob('*/*.md').filter_map do |caminho|
        YAML.safe_load(caminho.read.split("\n---\n").first)['depende_de']
      end

      expect(nomes.uniq).to match_array(Autonomia::ChavesDaInstalacao::RECURSOS.keys)
    end

    it 'segue o conector do Agger' do
      artigo('09.28', 'Trazer seguros do Agger', 'depende_de' => 'agger')
      allow(Carteira::Conector).to receive(:conector_de_verdade?).and_return(false)

      expect(leitura.artigos).to be_empty
    end
  end

  # #2897: o artigo da carteira de seguros segue o mesmo portão da tela (Carteira::Acesso): toda conta de seguros, sem
  # chave desde a E9 (#2902), de qualquer perfil desde o #3053.
  describe 'artigo que pede a carteira de seguros' do
    before { artigo('09.20', 'Ver os seguros', 'requer' => 'carteira_de_seguros') }

    it 'aparece para a corretora de seguros' do
      Autonomia::Agents::Nicho.atribuir(conta, nicho: 'seguros', perfil: 'corretora')
      conta.save!

      expect(leitura.artigos.size).to eq(1)
    end

    it 'aparece para os outros perfis de seguros, como a seguradora (#3053)' do
      Autonomia::Agents::Nicho.atribuir(conta, nicho: 'seguros', perfil: 'seguradora')
      conta.save!

      expect(leitura.artigos.size).to eq(1)
    end

    it 'não aparece para a conta que não é de seguros, mesmo com a flag antiga ligada' do
      conta.enable_features!('carteira_seguros')

      expect(leitura.artigos).to be_empty
    end
  end

  # A ferramenta ler_da_central monta o texto do modelo com campos escolhidos do resumo: as chaves novas
  # não chegam ao modelo, e o que ele recebe fica igual ao de antes.
  describe 'o que a ferramenta ler_da_central entrega ao modelo' do
    let(:agente) do
      Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                       instruction: 'Guia.', config: { 'with_knowledge' => false })
    end
    let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }

    def ler_central(params)
      Autonomia::Agents::Tools::Native::GuiaCentral.new(agent: agente, params: params, operador: operador).call
    end

    before { artigo('02.04', 'Conectar o WhatsApp', 'video' => video) }

    it 'pela referência, devolve só título, ref e corpo' do
      expect(ler_central({ 'ref' => '02-04' })).to eq("Artigo 02-04 — Conectar o WhatsApp\n\nPasso 1. Passo 2.")
    end

    it 'pela busca, devolve a lista com ref, título e descrição e o corpo do primeiro' do
      expect(ler_central({ 'termo' => 'conectar whatsapp' })).to eq(
        "Resultados na Central de Ajuda:\n- 02-04 Conectar o WhatsApp — Sobre Conectar o WhatsApp\n\n" \
        "Artigo 02-04 — Conectar o WhatsApp\n\nPasso 1. Passo 2."
      )
    end
  end
end
