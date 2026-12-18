require 'rails_helper'

# Arquivo do privado (#4001): a página que o botão "Baixar o arquivo" do Cuidar dos comentários abre, para baixar fora do
# navegador de dentro do Instagram.
RSpec.describe 'Public arquivo do privado', type: :request do
  def blob(nome, tipo)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new('conteúdo'), filename: nome, content_type: tipo, identify: false)
  end

  def endereco(arquivo, lang: 'pt_BR')
    signed = arquivo.signed_id(purpose: Public::ArquivosDoPrivadoController::PROPOSITO)
    Rails.application.routes.url_helpers.public_arquivo_do_privado_path(signed, lang: lang)
  end

  it 'mostra o nome, baixa como anexo, deixa ver e ensina a abrir no navegador, sem indexar', :aggregate_failures do
    get endereco(blob('guia-time.pdf', 'application/pdf'))

    expect(response).to have_http_status(:ok)
    expect(response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
    expect(response.body).to include('guia-time.pdf', 'Baixar o arquivo', 'disposition=attachment', 'Só ver, sem baixar',
                                     'Tocou e não baixou?', 'Toque nos três pontinhos')
  end

  it 'arquivo que o navegador não mostra: só o botão de baixar' do
    get endereco(blob('tabela.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'))

    expect(response.body).to include('Baixar o arquivo', 'XLSX')
    expect(response.body).not_to include('Só ver, sem baixar')
  end

  it 'no idioma da conta; idioma que não existe cai no padrão' do
    arquivo = blob('guide.pdf', 'application/pdf')

    get endereco(arquivo, lang: 'en')
    expect(response.body).to include('Download the file')

    get endereco(arquivo, lang: 'xx')
    expect(response).to have_http_status(:ok)
  end

  it 'não abre arquivo pelo id assinado de outro uso: diz o que fazer em vez de dar erro', :aggregate_failures do
    get Rails.application.routes.url_helpers.public_arquivo_do_privado_path(blob('outro.pdf', 'application/pdf').signed_id, lang: 'pt_BR')

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include('Este arquivo não está mais aqui', 'Volte para a conversa e peça de novo')
    expect(response.body).not_to include('outro.pdf')
  end
end
