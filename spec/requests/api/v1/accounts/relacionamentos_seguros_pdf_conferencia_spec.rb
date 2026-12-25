require 'rails_helper'

# #4066 — o PDF diferente do cadastro nas rotas da carteira: o que a lista, as contagens, o topo e a gaveta recebem, e o toque que
# resolve. As regras de cada toque estão em spec/services/carteira/pdf/conferencia_spec.rb; quem só pode ver, em
# spec/enterprise/requests/relacionamentos/seguros_spec.rb. Tudo fictício.
RSpec.describe 'Carteira de seguros: PDF para conferir', type: :request do
  # Meio-dia em São Paulo: para a conta, hoje é 12/11/2026.
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR') }
  let(:agente) { create(:user, account: account, role: :agent) }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo') }
  let(:base) { "/api/v1/accounts/#{account.id}/relacionamentos/seguros" }
  let(:seguro) { com_aviso('EX-000111', { 'caso' => 'igual', 'numero' => 'EX-000999', 'segurado' => 'Marina Exemplo' }) }

  before do
    travel_to(Time.utc(2026, 11, 12, 15))
    allow(Carteira::Coberturas).to receive_messages(liberada?: true, confere?: true)
    seguro
  end

  def com_aviso(numero, aviso, **campos)
    apolice = guardar_pdf_na(criar_apolice(marina, numero: numero, fim_vigencia: Date.new(2026, 12, 2), **campos))
    Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.a_conferir(apolice.pdf.blob_id, aviso))
    apolice
  end

  def ler(caminho = '', **params)
    get "#{base}#{caminho}", params: params, headers: agente.create_new_auth_token
    response.parsed_body
  end

  def versao_de(onde = seguro)
    ler("/#{onde.id}").dig('pdfParaConferir', 'versao')
  end

  def tocar(usar, versao, onde: seguro)
    post "#{base}/#{onde.id}/pdf/conferencia", params: { usar: usar, versao: versao }.compact, headers: agente.create_new_auth_token, as: :json
    [response.status, response.parsed_body]
  end

  def desfazer(versao)
    delete "#{base}/#{seguro.id}/pdf/conferencia", params: { versao: versao }.compact, headers: agente.create_new_auth_token, as: :json
    [response.status, response.parsed_body]
  end

  it 'a gaveta e a lista trazem o caso e o que muda, com o cadastro e o PDF' do
    versao = Carteira::Pdf::Conferencia.versao(seguro, Carteira::Pdf::Conferencia.aviso(seguro))
    esperado = { 'versao' => versao, 'caso' => 'igual', 'segurado' => 'Marina Exemplo', 'soODocumento' => false,
                 'mudancas' => [{ 'campo' => 'numero', 'antes' => 'EX-000111', 'noPdf' => 'EX-000999' }] }

    expect(ler("/#{seguro.id}")['pdfParaConferir']).to eq(esperado)
    expect(ler['itens'].sole['pdfParaConferir']).to eq(esperado)
  end

  it 'o grupo e as contagens trazem os que esperam, na ordem da lista: nem o cancelado, nem o que não tem aviso' do
    com_aviso('EX-VENCIDO', { 'caso' => 'nao_e_apolice' }, fim_vigencia: Date.new(2026, 11, 1))
    com_aviso('EX-CANCELADO', { 'caso' => 'igual' }, cancelado_em: Time.current)
    criar_apolice(marina, numero: 'EX-SEM-AVISO')

    expect(ler('', grupo: 'pdf_para_conferir')['itens'].pluck('numero')).to eq(%w[EX-000111 EX-VENCIDO])
    expect(ler('/contagens')).to include('todos' => 4, 'pdf_para_conferir' => 2)
    expect(ler('/resumo')).to include('pdfParaConferir' => 2)
  end

  it 'o toque devolve o seguro como ficou, o segundo é recusado, e o desfazer devolve o aviso' do
    versao = versao_de
    expect(tocar('pdf', versao)).to match([200, a_hash_including('id' => seguro.id, 'numero' => 'EX-000999', 'pdfParaConferir' => nil)])
    expect(tocar('pdf', versao)).to eq([422, { 'error' => 'pdf_ja_conferido' }])

    2.times do
      status, corpo = desfazer(versao)
      expect([status, corpo['numero'], corpo['pdfParaConferir'].slice('caso', 'versao')])
        .to eq([200, 'EX-000111', { 'caso' => 'igual', 'versao' => versao }])
    end
  end

  # #4222
  it 'a pessoa diz que o PDF é a apólice: o aviso sai, e o desfazer o devolve' do
    em_duvida = com_aviso('EX-DUVIDA', { 'caso' => 'nao_e_apolice' })
    versao = versao_de(em_duvida)

    expect(tocar('e_apolice', versao, onde: em_duvida)).to match([200, a_hash_including('numero' => 'EX-DUVIDA', 'pdfParaConferir' => nil)])
    delete "#{base}/#{em_duvida.id}/pdf/conferencia", params: { versao: versao }, headers: agente.create_new_auth_token, as: :json
    expect(response.parsed_body['pdfParaConferir']).to include('caso' => 'nao_e_apolice', 'versao' => versao)
  end

  it 'sem a versão do aviso, ou com a de outro, nada muda' do
    expect([tocar('pdf', nil), desfazer(nil)]).to all(eq([422, { 'error' => 'pedido_invalido' }]))
    expect(tocar('pdf', 'outra')).to eq([422, { 'error' => 'pdf_ja_conferido' }])
    expect(desfazer('outra')).to eq([422, { 'error' => 'nada_para_desfazer' }])
    expect(seguro.reload.numero).to eq('EX-000111')
  end

  it 'guardar a apólice nova devolve o seguro novo, com o PDF' do
    renovado = com_aviso('EX-ANTIGO', { 'caso' => 'renovacao', 'numero' => 'EX-000222', 'inicio_vigencia' => '2026-12-02',
                                        'fim_vigencia' => '2027-12-02' })
    status, corpo = tocar('apolice_nova', versao_de(renovado), onde: renovado)

    expect(status).to eq(200)
    expect(corpo).to include('numero' => 'EX-000222', 'termina' => '2027-12-02', 'valor' => nil, 'temPdf' => true, 'pdfParaConferir' => nil)
    expect(ler("/#{renovado.id}")).to include('selo' => 'renovado', 'apoliceNova' => true, 'temPdf' => false, 'pdfParaConferir' => nil)
  end

  it 'recusa valor mandado pela tela, o que não conhece, e o seguro de outra conta' do
    com_valor = { usar: 'pdf', versao: versao_de, numero: 'EX-7' }
    post "#{base}/#{seguro.id}/pdf/conferencia", params: com_valor, headers: agente.create_new_auth_token, as: :json
    expect([response.status, response.parsed_body]).to eq([422, { 'error' => 'pedido_invalido' }])
    expect(tocar('tudo', versao_de)).to eq([422, { 'error' => 'pedido_invalido' }])

    de_fora = criar_apolice(create(:contact, account: conta_com_carteira))
    expect(tocar('pdf', 'qualquer', onde: de_fora).first).to eq(404)
    expect(seguro.reload.numero).to eq('EX-000111')
  end
end
